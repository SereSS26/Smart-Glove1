#include <Arduino.h>
#include <NimBLEDevice.h>
#include <Preferences.h>
#include <Wire.h>
#include <math.h>

// Firmware-ul mănușii: citește IMU-ul și senzorii flex și trimite pachetul Live din contractul v1
// (14 octeți, 10 pe secundă) pe două căi:
//   - Bluetooth Low Energy: caracteristica Live (notify), numai către un telefon asociat și criptat;
//   - USB: linii „P <28 cifre hex>”, pentru depanare (monitorul serial sau tools/usb_bridge.py).
// Comenzile vin pe aceleași căi: caracteristica Control [cod, valoare] și, pe USB, „C <cod> <valoare>”.
// Pentru monitorul serial merg și tastele o / c / z (mână deschisă / pumn / giroscop).
//
// Montaj (ca în combo2.cpp): IMU SDA=GPIO23, SCL=GPIO22; F1 deget mare = GPIO32, F2 arătător = GPIO33.
// Flexurile rămân pe ADC1 (32/33); GPIO18/19 nu au intrare analogică.
// Doar acești doi senzori sunt montați. Sloturile F3–F5 rămân 255 în protocolul v1.
// MPU6050 este fixat la baza palmei. Mănușa nu are motor de vibrații.
#define SDA_PIN 23
#define SCL_PIN 22

// ---- Contractul (identic cu Aplicatie_Mobile/lib/core/contract.dart) ----
#define SERVICE_UUID "4d414e55-0001-4a5f-9c1d-0a1b2c3d4e5f"
#define LIVE_UUID "4d414e55-0002-4a5f-9c1d-0a1b2c3d4e5f"
#define CONTROL_UUID "4d414e55-0003-4a5f-9c1d-0a1b2c3d4e5f"
const uint8_t CONTRACT_VERSION = 1;
const uint8_t FINGER_NOT_CALIBRATED = 255;
const uint8_t BATTERY_USB = 255;
enum Command : uint8_t { CAL_OPEN = 1, CAL_FIST = 2, CAL_GYRO = 3, SESSION_START = 4, SESSION_STOP = 5, THRESHOLD = 6 };
const uint8_t FLAG_FLEX_CAL = 1 << 0, FLAG_GYRO_CAL = 1 << 1, FLAG_SESSION = 1 << 2, FLAG_IMPACT = 1 << 3;

const int N_FLEX = 2;
const int WIRE_FLEX_SLOTS = 5;  // dimensiunea protocolului v1 rămâne neschimbată
const uint8_t FLEX_PINS[N_FLEX] = {32, 33};

const float VCC = 3.3;
const float R_FIXED = 40000.0;     // 4 x 10k in serie; puneti valoarea masurata cu multimetrul
const float V_MIN = 0.16;          // sub ~0.15 V ADC-ul ESP32 (11 dB) nu mai masoara corect
const float MIN_SPAN = 2000.0;     // sub 2 kOhm intre "deschis" si "strans" calibrarea nu are sens
const float R_PLAUSIBLE_MIN = 5000.0;    // un flex real are zeci de kOhm; un pin nelegat dă valori aberante
const float R_PLAUSIBLE_MAX = 250000.0;
const uint32_t PERIOD_US = 10000;  // 100 Hz
const float ACCEL_SENS = 8192.0;   // ±4g (registrul 0x1C = 0x08) — permite detecția șocurilor bruște fără saturare
const float GYRO_SENS = 65.5;      // ±500 °/s
const float IMPACT_G_THRESHOLD = 2.6;  // prag accelerație rezultantă pentru șoc brusc / posibilă cădere

// Indicele de tremor 0–100: RMS-ul giroscopului raportat la 30 °/s (același ca în simulatorul aplicației).
const float INDEX_FULL_SCALE_DPS = 30.0;

uint8_t mpuAddr = 0x68;
float gOff[3] = {0, 0, 0};
Preferences prefs;

// ---- IMU ----
bool findMPU(int sda, int scl) {
  Wire.end();
  Wire.begin(sda, scl);
  Wire.setClock(400000);
  delay(20);
  const uint8_t addrs[2] = {0x68, 0x69};
  for (uint8_t a : addrs) {
    Wire.beginTransmission(a);
    if (Wire.endTransmission() == 0) {
      mpuAddr = a;
      Serial.printf("# MPU6050 gasit la 0x%02X (SDA=%d, SCL=%d)\n", a, sda, scl);
      return true;
    }
  }
  return false;
}

void writeReg(uint8_t reg, uint8_t val) {
  Wire.beginTransmission(mpuAddr);
  Wire.write(reg);
  Wire.write(val);
  Wire.endTransmission();
}

bool readRegs(uint8_t reg, uint8_t *buf, uint8_t len) {
  Wire.beginTransmission(mpuAddr);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom(mpuAddr, len) != len) return false;
  for (uint8_t i = 0; i < len; i++) buf[i] = Wire.read();
  return true;
}

// a in g, g in grade/secunda (fara offset)
bool readMPU(float a[3], float g[3]) {
  uint8_t d[14];
  if (!readRegs(0x3B, d, 14)) return false;
  a[0] = (int16_t)((d[0] << 8) | d[1]) / ACCEL_SENS;
  a[1] = (int16_t)((d[2] << 8) | d[3]) / ACCEL_SENS;
  a[2] = (int16_t)((d[4] << 8) | d[5]) / ACCEL_SENS;
  g[0] = (int16_t)((d[8] << 8) | d[9]) / GYRO_SENS;
  g[1] = (int16_t)((d[10] << 8) | d[11]) / GYRO_SENS;
  g[2] = (int16_t)((d[12] << 8) | d[13]) / GYRO_SENS;
  return true;
}

// ---- Detecție șoc brusc / posibilă cădere din accelerometrul MPU6050 ----
uint32_t impactCandidateMs = 0;
uint16_t postImpactStillTicks = 0;
uint32_t impactAlertUntilMs = 0;

// ---- Tremor (estimatorul din combo2.cpp) ----
const uint32_t WIN_US = 2000000;
const uint32_t STALE_US = 700000;
const float HP_ALPHA = 0.05;
const float THR_DPS = 3.0;
const float MIN_RMS_DPS = 2.0;
const float MSQ_ALPHA = 0.02;
const int MAX_X = 12;

float hp[3] = {0, 0, 0};
bool upState[3] = {false, false, false};
float msq[3] = {0, 0, 0};
uint32_t xTime[3][MAX_X];
int xCount[3] = {0, 0, 0};
float freqEst = 0, rmsEst = 0;

void resetTremor() {
  for (int k = 0; k < 3; k++) {
    hp[k] = 0;
    upState[k] = false;
    msq[k] = 0;
    xCount[k] = 0;
  }
  freqEst = 0;
  rmsEst = 0;
}

float estimateFreq(int k, uint32_t now) {
  int first = -1, n = 0;
  for (int i = 0; i < xCount[k]; i++) {
    if ((uint32_t)(now - xTime[k][i]) <= WIN_US) {
      if (first < 0) first = i;
      n++;
    }
  }
  if (n < 3) return 0;
  uint32_t last = xTime[k][xCount[k] - 1];
  if ((uint32_t)(now - last) > STALE_US) return 0;
  return (n - 1) * 1e6f / (float)(last - xTime[k][first]);
}

bool gyroCalibrated = false;
uint16_t stillTicks = 0;

void saveGyroCalibration() {
  prefs.begin("manusa", false);
  prefs.putBytes("gOff", gOff, sizeof(gOff));
  prefs.end();
}

// Un MPU6050 are eroarea de zero sub 20 °/s. O medie mai mare înseamnă că mâna se rotea, nu că senzorul e decalat.
// Tremorul nu încurcă: oscilează în jurul lui zero, deci media lui pe 1,5 s rămâne mică.
const float MAX_GYRO_OFFSET_DPS = 25.0;

/// Calibrează offsetul giroscopului. La pornire (waitForStillness=true) așteaptă până la 6 s
/// o fereastră liniștită (mână nemișcată), ca mișcarea din timpul punerii mănușii să nu strice calibrarea.
/// Întoarce false dacă măsurătoarea nu e bună; atunci rămâne offsetul dinainte.
bool calibrateGyro(bool waitForStillness = false) {
  Serial.println("# Calibrare giroscop: tine mana NEMISCATA ~2 secunde...");
  const int targetSamples = 300;  // ~1.5 s la 200 Hz
  const uint32_t deadline = millis() + (waitForStillness ? 6000 : 2500);
  const float maxStillSpan = 5.5f;

  while (true) {
    float s[3] = {0, 0, 0};
    float mn[3] = {1e6f, 1e6f, 1e6f}, mx[3] = {-1e6f, -1e6f, -1e6f};
    int ok = 0;
    for (int i = 0; i < targetSamples; i++) {
      float a[3], g[3];
      if (readMPU(a, g)) {
        for (int k = 0; k < 3; k++) {
          s[k] += g[k];
          if (g[k] < mn[k]) mn[k] = g[k];
          if (g[k] > mx[k]) mx[k] = g[k];
        }
        ok++;
      }
      delay(5);
    }
    if (ok == 0) {
      Serial.println("# Calibrare esuata: IMU-ul nu raspunde");
      return false;
    }
    bool calm = true;
    bool rotating = false;
    for (int k = 0; k < 3; k++) {
      if ((mx[k] - mn[k]) > maxStillSpan) calm = false;
      if (fabsf(s[k] / ok) > MAX_GYRO_OFFSET_DPS) rotating = true;
    }
    if (rotating && !waitForStillness) {
      Serial.println("# Calibrare respinsa: mana se rotea. Pastrez offsetul dinainte.");
      return false;
    }
    if (calm || !waitForStillness) {
      for (int k = 0; k < 3; k++) gOff[k] = s[k] / ok;
      gyroCalibrated = true;
      saveGyroCalibration();
      Serial.printf("# Offset gyro [dps]: %.2f %.2f %.2f\n", gOff[0], gOff[1], gOff[2]);
      resetTremor();
      return true;
    }
    if ((int32_t)(millis() - deadline) >= 0) {
      if (gyroCalibrated) {
        Serial.println("# Mana a fost in miscare la pornire; pastrez ultimul offset gyro salvat.");
      } else {
        for (int k = 0; k < 3; k++) gOff[k] = s[k] / ok;
        gyroCalibrated = true;
        Serial.printf("# Offset gyro provizoriu [dps]: %.2f %.2f %.2f\n", gOff[0], gOff[1], gOff[2]);
      }
      resetTremor();
      return true;
    }
    Serial.println("# Astept ca mana sa stea nemiscata pentru calibrare...");
  }
}

// ---- Flex ----
float readFlexVolts(uint8_t pin) {
  uint32_t s = 0;
  for (int i = 0; i < 8; i++) s += analogReadMilliVolts(pin);
  return s / 8000.0;
}

float rFilt[N_FLEX], rOpen[N_FLEX], rClosed[N_FLEX];

bool plausible(float r) { return !isnan(r) && r >= R_PLAUSIBLE_MIN && r <= R_PLAUSIBLE_MAX; }

/// Un deget e calibrat dacă are ambele capete plauzibile și suficient de departe unul de altul.
bool fingerCalibrated(int i) { return plausible(rOpen[i]) && plausible(rClosed[i]) && fabsf(rClosed[i] - rOpen[i]) >= MIN_SPAN; }

bool allFingersCalibrated() {
  for (int i = 0; i < N_FLEX; i++)
    if (!fingerCalibrated(i)) return false;
  return true;
}

void saveCalibration() {
  prefs.begin("manusa", false);
  prefs.putBytes("rOpen", rOpen, sizeof(rOpen));
  prefs.putBytes("rClosed", rClosed, sizeof(rClosed));
  prefs.end();
}

void loadCalibration() {
  prefs.begin("manusa", true);
  // Păstrează calibrarea primilor doi senzori și după un firmware vechi cu 5 sloturi.
  const char *keys[] = {"rOpen", "rClosed"};
  float *targets[] = {rOpen, rClosed};
  for (int k = 0; k < 2; k++) {
    const size_t size = prefs.getBytesLength(keys[k]);
    if (size == sizeof(rOpen)) {
      prefs.getBytes(keys[k], targets[k], size);
    } else if (size == WIRE_FLEX_SLOTS * sizeof(float)) {
      float legacy[WIRE_FLEX_SLOTS];
      prefs.getBytes(keys[k], legacy, sizeof(legacy));
      memcpy(targets[k], legacy, sizeof(rOpen));
    }
  }
  if (prefs.getBytesLength("gOff") == sizeof(gOff)) {
    prefs.getBytes("gOff", gOff, sizeof(gOff));
    gyroCalibrated = true;
  }
  prefs.end();
}

void printCal(const char *label, const float r[N_FLEX]) {
  Serial.printf("# %s [kOhm]:", label);
  for (int i = 0; i < N_FLEX; i++) {
    if (isnan(r[i])) Serial.printf(" F%d=-", i + 1);
    else Serial.printf(" F%d=%.1f", i + 1, r[i] / 1000.0);
  }
  Serial.println();
}

// ---- Comenzi (de pe USB sau Bluetooth) ----
bool sessionActive = false;
uint8_t alertThreshold = 60;

// După o calibrare respinsă, pachetele Live arată 3 s „giroscop necalibrat”, ca aplicația să afle și să ceară reluarea.
const uint32_t CALIBRATION_REJECTED_MS = 3000;
uint32_t gyroRejectedAtMs = 0;
bool gyroRejected = false;

void runCommand(uint8_t code, uint8_t value) {
  switch (code) {
    case CAL_OPEN:
      for (int i = 0; i < N_FLEX; i++) rOpen[i] = rFilt[i];
      printCal("Mana deschisa", rOpen);
      saveCalibration();
      break;
    case CAL_FIST:
      for (int i = 0; i < N_FLEX; i++) rClosed[i] = rFilt[i];
      printCal("Pumn strans", rClosed);
      saveCalibration();
      break;
    case CAL_GYRO:
      gyroRejected = !calibrateGyro();
      gyroRejectedAtMs = millis();
      break;
    case SESSION_START:
      sessionActive = true;
      break;
    case SESSION_STOP:
      sessionActive = false;
      break;
    case THRESHOLD:
      if (value >= 1 && value <= 100) alertThreshold = value;
      break;
    default:
      // Codul 7 din prototipul vechi nu mai are efect: nu există motor.
      Serial.printf("# Comanda %u nesuportata\n", code);
      return;
  }
  Serial.printf("# Comanda %u (%u) executata\n", code, value);
}

// Comenzile primite prin Bluetooth vin din firul NimBLE și se execută în bucla principală.
// Coada păstrează și comenzile sosite cât timp calibrarea giroscopului ține bucla ocupată.
struct ControlMsg {
  uint8_t code;
  uint8_t value;
};
QueueHandle_t controlQueue = nullptr;

char gloveName[16];

void handleLine(const char *line) {
  unsigned code = 0, value = 0;
  if (line[0] == 'C' && sscanf(line + 1, "%u %u", &code, &value) >= 1 && code <= 255 && value <= 255) runCommand(code, value);
}

char lineBuf[96];
int lineLen = 0;

void handleSerial() {
  while (Serial.available()) {
    char c = Serial.read();
    // Tastele simple din monitorul serial (fără Enter).
    if (lineLen == 0 && (c == 'o' || c == 'c' || c == 'z')) {
      runCommand(c == 'o' ? CAL_OPEN : (c == 'c' ? CAL_FIST : CAL_GYRO), 0);
      continue;
    }
    if (c == '\r') continue;
    if (c == '\n') {
      lineBuf[lineLen] = 0;
      handleLine(lineBuf);
      lineLen = 0;
      continue;
    }
    if (lineLen < (int)sizeof(lineBuf) - 1) lineBuf[lineLen++] = c;
  }
}

// ---- Bluetooth Low Energy ----
//
// Cine poate folosi mănușa: numai un telefon asociat („bonded”), pe o legătură criptată.
//   - Asocierea este „Just Works” (LE Secure Connections): telefonul arată o singură dată întrebarea
//     „Asociezi cu Manusa-XXXX?”. Fără cod de tastat, fiindcă mănușa nu are ecran sau butoane.
//   - Un telefon nou se poate asocia numai în primele 3 minute după pornirea mănușii sau dacă nu există
//     încă niciun telefon asociat. Pornirea mănușii ține loc de acord: o face cine o are în mână.
//   - Fără criptare nu se execută comenzi și nu se trimit măsurători; după 45 s legătura se închide,
//     ca un telefon străin să nu țină mănușa ocupată.
// Compromisul acceptat: „Just Works” oprește ascultarea, dar nu și un atac activ chiar în acele 3 minute.
//
// GLOVE_REQUIRE_PAIRING=0 există doar pentru diagnostic la banc, când un telefon refuză asocierea.
#ifndef GLOVE_REQUIRE_PAIRING
#define GLOVE_REQUIRE_PAIRING 1
#endif
#if !GLOVE_REQUIRE_PAIRING
#warning "GLOVE_REQUIRE_PAIRING=0: orice telefon din apropiere poate comanda manusa. Nu folosi aceasta varianta cu pacienti."
#endif

const uint32_t PAIRING_WINDOW_MS = 3UL * 60UL * 1000UL;
const uint32_t SECURE_TIMEOUT_MS = 45000;        // timp suficient ca pacientul să accepte asocierea
const uint32_t SECURITY_REQUEST_DELAY_MS = 800;  // întâi telefonul descoperă serviciile, apoi cerem criptarea
const uint32_t ADVERTISING_CHECK_MS = 2000;
const uint32_t ORPHAN_SESSION_MS = 10UL * 60UL * 1000UL;
const int MAX_PHONES = 3;

NimBLECharacteristic *liveChr = nullptr;
volatile bool bleConnected = false;
volatile bool bleSecure = false;
volatile uint16_t bleHandle = BLE_HS_CONN_HANDLE_NONE;
volatile uint32_t bleConnectedAt = 0;
volatile uint32_t bleDisconnectedAt = 0;
bool securityRequested = false;

// Telefoanele acceptate. Lista se citește la pornire din asocierile salvate de NimBLE în memoria ESP32.
NimBLEAddress knownPhones[MAX_PHONES];
int knownCount = 0;

bool isKnownPhone(const NimBLEAddress &id) {
  for (int i = 0; i < knownCount; i++)
    if (knownPhones[i] == id) return true;
  return false;
}

/// Reține un telefon nou. Când sunt deja [MAX_PHONES], cel mai vechi este uitat.
void rememberPhone(const NimBLEAddress &id) {
  if (isKnownPhone(id)) return;
  if (knownCount == MAX_PHONES) {
    NimBLEDevice::deleteBond(knownPhones[0]);
    for (int i = 1; i < MAX_PHONES; i++) knownPhones[i - 1] = knownPhones[i];
    knownCount--;
  }
  knownPhones[knownCount++] = id;
}

bool pairingAllowed() { return knownCount == 0 || millis() < PAIRING_WINDOW_MS; }

class ServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer *server, NimBLEConnInfo &info) override {
    bleHandle = info.getConnHandle();
    bleSecure = false;
    securityRequested = false;
    bleConnectedAt = millis();
    bleConnected = true;
    Serial.println("# Bluetooth: telefon conectat, astept legatura criptata");
  }

  void onAuthenticationComplete(NimBLEConnInfo &info) override {
    if (!info.isEncrypted()) {
      Serial.println("# Bluetooth: criptarea nu a reusit; telefonul poate incerca din nou");
      return;
    }
    const NimBLEAddress id = info.getIdAddress();
    if (!isKnownPhone(id)) {
      if (!pairingAllowed()) {
        // Un telefon nou, în afara ferestrei: îl uităm și îi închidem legătura.
        Serial.println("# Bluetooth: telefon nou refuzat. Reporneste manusa ca sa il asociezi.");
        NimBLEDevice::deleteBond(id);
        NimBLEDevice::getServer()->disconnect(info);
        return;
      }
      rememberPhone(id);
      Serial.println("# Bluetooth: telefon nou asociat");
    }
    bleSecure = true;
    // 30–60 ms între pachete și 4 s până la declararea întreruperii: limite acceptate și de iPhone.
    NimBLEDevice::getServer()->updateConnParams(info.getConnHandle(), 24, 48, 0, 400);
    Serial.println("# Bluetooth: legatura criptata");
  }

  void onDisconnect(NimBLEServer *server, NimBLEConnInfo &info, int reason) override {
    bleConnected = false;
    bleSecure = false;
    bleHandle = BLE_HS_CONN_HANDLE_NONE;
    bleDisconnectedAt = millis();
    Serial.printf("# Bluetooth: telefon deconectat (motiv %d)\n", reason);
    NimBLEDevice::startAdvertising();
  }
};

class ControlCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic *chr, NimBLEConnInfo &info) override {
#if GLOVE_REQUIRE_PAIRING
    // Stiva cere deja criptare (WRITE_ENC); verificăm și că telefonul a fost acceptat.
    if (!bleSecure || !info.isEncrypted()) return;
#endif
    const NimBLEAttValue v = chr->getValue();
    if (v.length() < 1 || v.length() > 2) return;  // contractul: [cod] sau [cod, valoare]
    const ControlMsg msg = {v.data()[0], v.length() > 1 ? v.data()[1] : (uint8_t)0};
    if (msg.code < CAL_OPEN || msg.code > THRESHOLD) return;
    xQueueSend(controlQueue, &msg, 0);
  }
};

void setupBle() {
  controlQueue = xQueueCreate(8, sizeof(ControlMsg));
  NimBLEDevice::init(gloveName);
  NimBLEDevice::setSecurityAuth(true, false, true);  // reține telefonul, fără cod, LE Secure Connections
  NimBLEDevice::setSecurityIOCap(BLE_HS_IO_NO_INPUT_OUTPUT);
  for (int i = 0; i < NimBLEDevice::getNumBonds() && knownCount < MAX_PHONES; i++) knownPhones[knownCount++] = NimBLEDevice::getBondedAddress(i);

  NimBLEServer *server = NimBLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());
  NimBLEService *service = server->createService(SERVICE_UUID);
#if GLOVE_REQUIRE_PAIRING
  const uint32_t liveProps = NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::READ_ENC | NIMBLE_PROPERTY::NOTIFY;
  const uint32_t controlProps = NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_ENC;
#else
  const uint32_t liveProps = NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::NOTIFY;
  const uint32_t controlProps = NIMBLE_PROPERTY::WRITE;
#endif
  liveChr = service->createCharacteristic(LIVE_UUID, liveProps);
  service->createCharacteristic(CONTROL_UUID, controlProps)->setCallbacks(new ControlCallbacks());

  NimBLEAdvertising *adv = NimBLEDevice::getAdvertising();
  adv->enableScanResponse(true);  // întâi, ca numele să intre în răspunsul la scanare și identificatorul în anunț
  adv->addServiceUUID(SERVICE_UUID);
  adv->setName(gloveName);
  adv->start();
  Serial.printf("# Bluetooth: se anunta ca %s; telefoane asociate: %d\n", gloveName, knownCount);
}

/// Din bucla principală: execută comenzile, cere criptarea și ține mănușa vizibilă când e liberă.
void loopBle() {
  ControlMsg msg;
  while (xQueueReceive(controlQueue, &msg, 0) == pdTRUE) runCommand(msg.code, msg.value);

  const uint32_t now = millis();
#if GLOVE_REQUIRE_PAIRING
  if (bleConnected && !bleSecure) {
    const uint32_t elapsed = now - bleConnectedAt;
    if (!securityRequested && elapsed >= SECURITY_REQUEST_DELAY_MS) {
      securityRequested = true;
      NimBLEDevice::startSecurity(bleHandle);
    } else if (elapsed >= SECURE_TIMEOUT_MS) {
      bleConnectedAt = now;  // o singură cerere de închidere la 45 s
      Serial.println("# Bluetooth: telefonul nu a acceptat asocierea; inchid legatura");
      NimBLEDevice::getServer()->disconnect(bleHandle);
    }
  }
#endif

  static uint32_t lastCheck = 0;
  if (now - lastCheck < ADVERTISING_CHECK_MS) return;
  lastCheck = now;
  if (!bleConnected && !NimBLEDevice::getAdvertising()->isAdvertising()) NimBLEDevice::startAdvertising();
  // Aplicația a fost închisă în timpul unei sesiuni: după 10 minute, mănușa revine singură la repaus.
  if (sessionActive && !bleConnected && bleDisconnectedAt != 0 && now - bleDisconnectedAt > ORPHAN_SESSION_MS) sessionActive = false;
}

bool liveLinkReady() {
#if GLOVE_REQUIRE_PAIRING
  return bleConnected && bleSecure;
#else
  return bleConnected;
#endif
}

// ---- Pachetul Live ----
void buildPacket(uint8_t out[14], const uint8_t fingers[N_FLEX], uint8_t index) {
  uint16_t freq = (uint16_t)lroundf(fminf(freqEst, 655.0f) * 100);
  uint16_t rms = (uint16_t)lroundf(fminf(rmsEst, 655.0f) * 100);
  out[0] = CONTRACT_VERSION;
  for (int i = 0; i < WIRE_FLEX_SLOTS; i++) out[1 + i] = i < N_FLEX ? fingers[i] : FINGER_NOT_CALIBRATED;
  out[6] = freq & 0xFF;
  out[7] = freq >> 8;
  out[8] = rms & 0xFF;
  out[9] = rms >> 8;
  out[10] = index;
  out[11] = 0;  // stare: repaus (detecția posturii/acțiunii vine mai târziu)
  out[12] = BATTERY_USB;
  bool impactFlag = impactAlertUntilMs != 0 && (int32_t)(impactAlertUntilMs - millis()) > 0;
  if (gyroRejected && millis() - gyroRejectedAtMs > CALIBRATION_REJECTED_MS) gyroRejected = false;
  out[13] = (allFingersCalibrated() ? FLAG_FLEX_CAL : 0) | (gyroCalibrated && !gyroRejected ? FLAG_GYRO_CAL : 0) |
            (sessionActive ? FLAG_SESSION : 0) | (impactFlag ? FLAG_IMPACT : 0);
}

bool startImu() {
  if (!findMPU(SDA_PIN, SCL_PIN) && !findMPU(21, 22)) return false;  // 21/22: montajul de dinainte de 7 dec 2026
  writeReg(0x6B, 0x01);  // trezire, ceas de la giroscopul X
  writeReg(0x1A, 0x03);  // filtru digital trece-jos ~44 Hz
  writeReg(0x1B, 0x08);  // gyro ±500 dps
  writeReg(0x1C, 0x08);  // accel ±4g (detecție șoc / cădere fără componente suplimentare)
  delay(100);
  return true;
}

/// Versiunile de dinainte de 0.5 păstrau în memoria mănușii numele și parola rețelei de acasă. Le ștergem o dată.
void eraseLegacyNetworkSecrets() {
  if (!prefs.begin("wifi", true)) return;
  const bool found = prefs.isKey("ssid") || prefs.isKey("pass");
  prefs.end();
  if (!found) return;
  prefs.begin("wifi", false);
  prefs.clear();
  prefs.end();
  Serial.println("# Am sters din manusa parola retelei salvate de versiunea veche");
}

void setup() {
  setCpuFrequencyMhz(160);  // suficient pentru IMU 100 Hz + Bluetooth, mai eficient pe baterie decât 240 MHz
  Serial.begin(115200);
  delay(1000);
  for (int i = 0; i < N_FLEX; i++) {
    analogSetPinAttenuation(FLEX_PINS[i], ADC_11db);
    rFilt[i] = rOpen[i] = rClosed[i] = NAN;
  }
  loadCalibration();
  printCal("Calibrare incarcata, deschis", rOpen);
  printCal("Calibrare incarcata, strans", rClosed);

  eraseLegacyNetworkSecrets();

  // Bluetooth pornește primul: telefonul vede mănușa imediat, chiar dacă un fir al IMU-ului face contact slab.
  const uint64_t mac = ESP.getEfuseMac();
  snprintf(gloveName, sizeof(gloveName), "Manusa-%02X%02X", (uint8_t)(mac >> 32), (uint8_t)(mac >> 40));
  setupBle();

  while (!startImu()) {
    Serial.println("# MPU6050 negasit! Verifica firele (SDA=23, SCL=22, VCC=3.3V, GND). Incerc din nou...");
    for (int i = 0; i < 100; i++) {  // cât așteptăm, telefonul se poate conecta și asocia
      loopBle();
      delay(10);
    }
  }
  calibrateGyro(true);
  Serial.println("# Gata. Pachetele Live: linii \"P <hex>\". Taste: o = mana deschisa, c = pumn, z = giroscop");
}

uint32_t nextUs = 0;
uint32_t tick = 0;

void loop() {
  if (nextUs == 0) nextUs = micros() + PERIOD_US;
  handleSerial();
  loopBle();

  uint32_t now = micros();
  if ((int32_t)(now - nextUs) < 0) return;
  nextUs += PERIOD_US;
  if ((int32_t)(now - nextUs) > (int32_t)(5 * PERIOD_US)) nextUs = now + PERIOD_US;

  // Flex
  uint8_t fingers[N_FLEX];
  for (int i = 0; i < N_FLEX; i++) {
    float v = readFlexVolts(FLEX_PINS[i]);
    if (v >= V_MIN && v <= VCC - 0.05) {
      float r = R_FIXED * (VCC - v) / v;
      rFilt[i] = isnan(rFilt[i]) ? r : 0.3 * r + 0.7 * rFilt[i];
    } else {
      rFilt[i] = NAN;
    }
    fingers[i] = FINGER_NOT_CALIBRATED;
    if (fingerCalibrated(i) && !isnan(rFilt[i])) {
      float pct = (rFilt[i] - rOpen[i]) / (rClosed[i] - rOpen[i]) * 100.0;
      fingers[i] = (uint8_t)lroundf(fmaxf(0, fminf(100, pct)));
    }
  }

  // IMU și tremor
  float a[3], g[3];
  static uint16_t imuFailures = 0;
  if (!readMPU(a, g)) {
    // Fără citiri nu trimitem pachete: aplicația arată „Fără date”, nu valori vechi. După 2 s repornim senzorul.
    if (++imuFailures >= 200) {
      imuFailures = 0;
      Serial.println("# MPU6050 nu mai raspunde; il pornesc din nou");
      startImu();
    }
    return;
  }
  imuFailures = 0;
  static float prevG[3] = {0, 0, 0};
  static bool hasPrevG = false;
  bool calmSample = true;
  for (int k = 0; k < 3; k++) {
    float gk = g[k] - gOff[k];
    hp[k] += HP_ALPHA * (gk - hp[k]);
    float dev = gk - hp[k];
    // Folosim variația giroscopului (nu valoarea absolută) ca să corectăm și un offset inițial > 3 °/s.
    if (fabsf(dev) > 0.8f || (hasPrevG && fabsf(g[k] - prevG[k]) > 1.2f)) calmSample = false;
    prevG[k] = g[k];
    msq[k] += MSQ_ALPHA * (dev * dev - msq[k]);
    if (!upState[k] && dev > THR_DPS) {
      upState[k] = true;
      if (xCount[k] == MAX_X) {
        memmove(&xTime[k][0], &xTime[k][1], (MAX_X - 1) * sizeof(uint32_t));
        xCount[k]--;
      }
      xTime[k][xCount[k]++] = now;
    } else if (upState[k] && dev < -THR_DPS) {
      upState[k] = false;
    }
  }
  hasPrevG = true;
  // Auto-rafinare lină a offsetului giroscopului când mâna stă complet liniștită >= 3 s (în afara unei sesiuni).
  if (calmSample && !sessionActive) {
    if (stillTicks < 300) {
      stillTicks++;
    } else {
      for (int k = 0; k < 3; k++) gOff[k] += 0.002f * (g[k] - gOff[k]);
      gyroCalibrated = true;
    }
  } else {
    stillTicks = 0;
  }
  // Economisire baterie: 80 MHz când niciun telefon nu e conectat, 160 MHz în utilizare activă.
  static bool activePower = true;
  const bool hasClient = bleConnected;
  if (hasClient != activePower) {
    activePower = hasClient;
    setCpuFrequencyMhz(activePower ? 160 : 80);
  }
  int best = 0;
  for (int k = 1; k < 3; k++)
    if (msq[k] > msq[best]) best = k;
  rmsEst = sqrtf(msq[best]);
  freqEst = (rmsEst >= MIN_RMS_DPS) ? estimateFreq(best, now) : 0;

  // Detecție impact brusc urmat de ~1,0 s de stabilitate a accelerației liniare (|aMag - 1g| < 0,25g).
  // Nu depinde de rmsEst al giroscopului, ca să funcționeze inclusiv pentru pacienții cu tremor de repaus.
  float aMag = sqrtf(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]);
  uint32_t nowMs = millis();
  if (aMag >= IMPACT_G_THRESHOLD) {
    impactCandidateMs = nowMs;
    postImpactStillTicks = 0;
  } else if (impactCandidateMs != 0) {
    uint32_t elapsed = nowMs - impactCandidateMs;
    if (elapsed > 4500) {
      impactCandidateMs = 0;
      postImpactStillTicks = 0;
    } else if (elapsed >= 350) {
      if (fabsf(aMag - 1.0f) < 0.25f) {
        if (++postImpactStillTicks >= 100) {
          impactAlertUntilMs = nowMs + 10000;
          impactCandidateMs = 0;
          postImpactStillTicks = 0;
          Serial.println("# Impact brusc detectat (SOS)!");
        }
      } else {
        postImpactStillTicks = 0;
      }
    }
  }

  // Pachetul Live, de 10 ori pe secundă.
  if (++tick % 10 != 0) return;
  uint8_t index = (uint8_t)lroundf(fminf(100, rmsEst * 100 / INDEX_FULL_SCALE_DPS));
  uint8_t packet[14];
  buildPacket(packet, fingers, index);
  char hex[2 * 14 + 1];
  for (int i = 0; i < 14; i++) sprintf(hex + 2 * i, "%02x", packet[i]);
  Serial.printf("P %s\n", hex);
  if (liveLinkReady()) {
    liveChr->setValue(packet, sizeof(packet));
    liveChr->notify();
  }
}
