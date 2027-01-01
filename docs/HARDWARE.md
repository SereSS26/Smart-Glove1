# Smart Glove: mănușa și protocolul

Mănușa are **doi senzori flex**, pentru degetul mare și arătător, și un **MPU6050 la baza palmei**. Nu are motor de vibrații: alertele și vibrațiile vin de la telefon. Se leagă de telefon **numai prin Bluetooth Low Energy**.

## Montaj

- ESP32 Dev Module, alimentat conform montajului fizic existent.
- Flex deget mare: GPIO32; flex arătător: GPIO33. Ambii pini sunt pe ADC1; GPIO18/19 nu au intrare analogică.
- MPU6050: SDA GPIO23, SCL GPIO22; adresă I²C 0x68 sau 0x69. Pentru montajul vechi este încercată și perechea SDA21/SCL22.
- Divizorul rezistiv este configurat cu `R_FIXED=40000 Ω`; valoarea trebuie să corespundă rezistorului montat.

## Firmware

Firmware-ul este `src/glove.cpp`, mediul PlatformIO `glove`:

```sh
~/.platformio/penv/bin/pio run -e glove              # compilare
~/.platformio/penv/bin/pio run -e glove -t upload    # numai cu mănușa conectată prin USB
```

La trecerea de la versiunea veche, calibrarea salvată se păstrează, iar rețeaua și parola memorate de mănușă se șterg la prima pornire.

| | Versiunea veche | Versiunea de acum |
|---|---|---|
| RAM ocupat | 56.012 octeți | 37.284 octeți |
| Program | 1.067.437 octeți | 639.557 octeți |

## Bluetooth

| | |
|---|---|
| Nume | `Manusa-XXXX` |
| Serviciu | `4d414e55-0001-4a5f-9c1d-0a1b2c3d4e5f` |
| Live | `4d414e55-0002-…`, notificare, 10 pachete pe secundă |
| Control | `4d414e55-0003-…`, scriere cu răspuns: `[cod, valoare]` |

**Prima legare.** Pornește mănușa și ține-o lângă telefon. În aplicație: **Explorează → Mănușa → Caută mănușa**. Telefonul întreabă o singură dată dacă accepți asocierea. De atunci, aplicația se leagă singură.

**Cine se poate lega.** Datele și comenzile merg numai pe o legătură criptată, cu un telefon asociat. Mănușa reține cel mult trei telefoane; al patrulea îl înlocuiește pe cel mai vechi. Un telefon nou se poate asocia doar în primele 3 minute după pornirea mănușii sau dacă nu există niciun telefon asociat.

**Limita cunoscută.** Mănușa nu are ecran sau butoane, deci asocierea este de tip „Just Works”. Ea oprește ascultarea, dar nu și pe cineva care atacă activ chiar în acele 3 minute.

**Când nu merge.** Aplicația reia singură legătura și explică ce lipsește: Bluetooth oprit, permisiune refuzată, asociere respinsă sau mănușă prea departe. Dacă asocierea nu mai este valabilă, șterge „Manusa-XXXX” din setările Bluetooth ale telefonului, repornește mănușa și caut-o din nou.

## Pachetul Live v1

**14 octeți**, little-endian.

| Octeți | Conținut |
|---|---|
| 0 | Versiune: `1` |
| 1 | Flex deget mare: 0–100 %; `255` = necalibrat |
| 2 | Flex arătător: 0–100 %; `255` = necalibrat |
| 3–5 | Rezervat: întotdeauna `255` |
| 6–7 | Frecvență dominantă × 100, uint16 |
| 8–9 | RMS giroscop, °/s × 100, uint16 |
| 10 | Indice orientativ 0–100 |
| 11 | Stare; firmware-ul trimite `0` (repaus). Activitatea testului se alege în aplicație. |
| 12 | Baterie 0–100 %; `255` = alimentare USB |
| 13 | Flaguri: bit 0 ambii senzori flex calibrați; bit 1 giroscop calibrat; bit 2 sesiune activă; bit 3 impact urmat de nemișcare |

Aplicația folosește numai primii doi senzori. Baza de date păstrează coloanele `f3`–`f5`, goale, pentru compatibilitate.

## Comenzi și calibrare

| Cod | Acțiune |
|---|---|
| 1 | Salvează poziția deschisă pentru ambii senzori flex |
| 2 | Salvează poziția îndoită pentru ambii senzori flex |
| 3 | Calibrează offsetul giroscopului (~2 s, mâna sprijinită) |
| 4 / 5 | Începe / oprește sesiunea |
| 6 | Prag orientativ de alertă (alerta este calculată pe telefon) |

Mănușa ignoră orice alt cod și orice valoare în afara limitelor.

Calibrarea flex cere ambele poziții valide și o diferență de cel puțin 2 kΩ pentru **fiecare** senzor. Pozițiile se salvează în memoria ESP32. Dacă un senzor nu este conectat sau calibrarea nu este validă, valoarea lui rămâne `255`, iar calibrarea completă nu este confirmată.

Indicele este RMS-ul giroscopului raportat la 30 °/s, limitat la 0–100. Ajută la compararea sesiunilor aceleiași persoane. Nu are validare clinică pentru diagnostic sau stadializare.

## USB, numai pentru depanare

Prin cablu, mănușa scrie la 115200 baud linii `P <28 cifre hex>` cu același pachet și acceptă `C <cod> <valoare>`. Tastele `o`, `c` și `z` din monitorul serial fac cei trei pași de calibrare.

Puntea `tools/usb_bridge.py` duce aceste linii într-un telefon Android sau în emulator, prin `adb reverse`. Sursa „USB” apare în aplicație doar în versiunile de dezvoltare pentru Android.

## Ce s-a verificat

- Firmware-ul compilează fără avertismente (`pio run -e glove`).
- Protocolul, legarea prin Bluetooth cu o bibliotecă simulată, puntea USB și alertele au teste automate în `Aplicatie_Mobile/test/`.
- **Nu** s-a verificat pe mănușa fizică: asocierea, distanța, consumul, calibrarea și calitatea semnalului.
