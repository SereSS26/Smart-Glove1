# Ghid de prezentare & Demo Live — SCMUPT

Acest ghid descrie pregătirea rapidă a mănușii inteligente **Smart Glove** și scenariul de prezentare live (3 minute) în fața juriului SCMUPT, folosind exclusiv hardware-ul existent (**ESP32 + MPU6050 + 2 senzori flex + baterie**).

---

## 1. Pregătirea înainte de prezentare (5 minute)

### A. Firmware ESP32 (o singură dată)
```bash
cd /Users/admin/Desktop/Manusa
~/.platformio/penv/bin/pio run -e glove -t upload
```
- După pornire, ține mănușa nemișcată **2 secunde** (auto-calibrare giroscop).
- Dacă nu găsește Wi-Fi-ul salvat în 12 secunde, mănușa pornește automat propria rețea Wi-Fi directă:
  - **Rețea (SSID):** `Manusa-XXXX` (ultimii 4 octeți MAC ai plăcii)
  - **Parolă unică:** `manusa-xxxx` (cu litere mici, afișată și în Serial Monitor la 115200 baud)
  - **IP direct:** `192.168.4.1`, port TCP `8765`

### B. Server AI Vocal (opțional — local sau cloud HTTPS)
- **Local (pe laptop în același Wi-Fi):**
  ```bash
  cd /Users/admin/Desktop/Manusa/voice_server
  ./start_mac.sh
  ```
- **Cloud HTTPS (recomandat pentru prezentare fără laptop):**
  Rulează aplicația mobilă cu `--dart-define=VOICE_SERVER_URL=https://<serverul-tau>` (și opțional `--dart-define=VOICE_API_KEY=<cheia>`).

### C. Pornirea aplicației pe telefon (Android Studio / iPhone)
- **Mod Demo + Conturi rapide pe ecranul de login:**
  ```bash
  flutter run --dart-define=DEMO_MODE=true
  ```
- **Cu server vocal HTTPS + cheie API:**
  ```bash
  flutter run --dart-define=DEMO_MODE=true \
    --dart-define=VOICE_SERVER_URL=https://<serverul-tau> \
    --dart-define=VOICE_API_KEY=<cheia>
  ```
  *(În Android Studio: `Run → Edit Configurations → Additional run args`.)*

---

## 2. Scenariu Demo Live — 3 minute în fața juriului

1. **Conectare wireless fără cablu și fără laptop (20 s):**
   - Pornește mănușa pe baterie.
   - În aplicație → **Mănușă → Caută mănușa** (sau **Conectare directă** pe `Manusa-XXXX`).
   - Arată ecranul **Live**: inelul de tremor 0–100, **banda de frecvență 4–6 Hz** specifică tremorului Parkinsonian și poziția în timp real a celor 2 degete (flex).

2. **Testare multimodală completă (60 s):**
   - **Test 1 — Tremor / Tapping** cu mănușa (MPU6050 + flex) + ghidaj vocal natural.
   - **Test 2 — Spirala lui Arhimede** pe ecran (analiză deviație radială + spectru tremor 4–6 Hz).
   - **Test 3 — Voce AI** („aaaa” 5 secunde → analiză acustică jitter / shimmer / HNR / F0 + ML).
   - Arată **Raportul AI automat** la finalul sesiunii (limbaj empatic, non-diagnostic, cu buton *Vezi detalii*).

3. **Monitorizare zilnică & Siguranță pacient (40 s):**
   - Apasă pe un tile **Stare ON/OFF** (`Bine ON` / `Rigid OFF` / `Mișcări`) direct din ecranul principal.
   - Arată în **Istoric → Profil motor multimodal**:
     - **Graficul Radar cu 4 axe** (Tremor · Degete · Spirală · Voce).
     - **Timeline-ul zilnic (06:00–22:00)** care corelează dozele de medicație luate cu tremorul și stările ON/OFF.
   - Menționează detecția automată de **șoc / cădere** (±4g din MPU6050) cu fereastră de verificare SOS și apel rapid contact de urgență.

4. **Portalul Medicului & Export Clinic (60 s):**
   - Comută pe contul de **Medic** (din *Setări → Ieși din cont* sau pe al doilea telefon/tabletă).
   - Deschide un pacient → arată **Profilul motor multimodal (4 axe)**, **Corelația zilnică Medicație ↔ Tremor ↔ ON/OFF**, **Stările ON/OFF raportate** și **Exportul PDF / CSV**.
   - Subliniază securitatea: Supabase RLS per pacient/medic, biometrie Face ID / amprentă, parolă SoftAP unică per mănușă și ștergere automată a fișierelor temporare la deconectare.

---

## 3. Plan de rezervă (dacă Wi-Fi-ul sălii pică)

| Situație | Soluție instantă (0 secunde pierdute) |
|---|---|
| Nu există router / Wi-Fi în sală | Conectează telefonul direct la rețeaua `Manusa-XXXX` (parolă `manusa-xxxx`) și apasă **Conectare directă**. |
| Internetul lipsește complet | Pornește aplicația cu `--dart-define=SUPABASE_OFF=true` — toate funcțiile pacient + medic + 4 pacienți demo merg 100% offline. |
| Mănușa rămâne fără baterie | Activează **Mod Demo (simulator)** din Setări — simulatorul generează pachete live identice pe același protocol v1. |
