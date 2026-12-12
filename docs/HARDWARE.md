# Smart Glove: configurația mănușii și protocolul

Configurația curentă folosește **doi senzori flex**, pentru degetul mare și arătător, și un **MPU6050 la baza palmei**. Nu există motor de vibrații. Alertele și confirmarea tactilă sunt gestionate de telefon.

## Conectare

- ESP32 Dev Module, alimentare conform montajului fizic existent.
- Flex deget mare: GPIO32; flex arătător: GPIO33. Firmware-ul final nu citește GPIO34–36.
- MPU6050: SDA GPIO23, SCL GPIO22; adresă I²C 0x68 sau 0x69. Pentru compatibilitate cu montajul vechi este încercată și perechea SDA21/SCL22.
- Flexurile rămân pe GPIO32/33 (ADC1). GPIO18/19 nu au intrare analogică, iar pinii ADC2 (2, 4, 15 etc.) nu pot fi citiți cât timp Wi-Fi-ul este pornit.
- Divizorul rezistiv este configurat cu `R_FIXED=40000 Ω`; valoarea trebuie să corespundă rezistorului montat.

Firmware-ul aplicației este `src/glove.cpp`, mediul PlatformIO `glove`:

```sh
~/.platformio/penv/bin/pio run -e glove
# Numai când mănușa este conectată și se dorește încărcarea firmware-ului:
~/.platformio/penv/bin/pio run -e glove -t upload
```

Firmware-ul trimite 10 pachete pe secundă prin USB și Wi-Fi. Bluetooth este opțional (`GLOVE_BLE=1`), iar versiunea implicită folosește `GLOVE_BLE=0`.

- **Wi-Fi, Android/iPhone instalat:** telefonul și mănușa în aceeași rețea, TCP 8765. Descoperire UDP 8766: `MANUSA?` → `MANUSA <nume> <ip>`. Dacă nu există o rețea salvată sau aceasta nu răspunde în 12 s, mănușa pornește automat propria rețea Wi-Fi (Access Point) `Manusa-XXXX` (parolă `manusa1234`, IP `192.168.4.1`), la care telefonul se poate conecta direct fără router și fără laptop. Rețeaua Wi-Fi salvată se poate seta direct din aplicație (în ecranul de conectare Wi-Fi) sau prin USB cu `W <ssid>;<parolă>`.
- **USB, Android:** puntea `tools/usb_bridge.py` pe calculator, cu `adb reverse`. iPhone nu folosește această punte.
- **Browser, inclusiv Safari pe iPhone:** modul Demo și funcțiile contului/istoricului; browserul nu poate deschide legătura TCP/UDP directă a mănușii. Pentru senzori se folosește aplicația instalată.

## Pachetul Live v1

Păstrăm **14 octeți**, little-endian, pentru compatibilitate cu puntea și firmware-urile existente. În USB/Wi-Fi se transmite ca linie `P <28 cifre hex>`.

| Octeți | Conținut |
|---|---|
| 0 | Versiune: `1` |
| 1 | Flex deget mare: 0–100%; `255` = necalibrat |
| 2 | Flex arătător: 0–100%; `255` = necalibrat |
| 3–5 | Rezervat: întotdeauna `255` în firmware-ul curent |
| 6–7 | Frecvență dominantă × 100, uint16 |
| 8–9 | RMS giroscop, °/s × 100, uint16 |
| 10 | Indice orientativ 0–100 |
| 11 | Stare; firmware-ul curent trimite `0` (repaus). Activitatea testului se alege în aplicație. |
| 12 | Baterie 0–100%; `255` = alimentare USB |
| 13 | Flaguri: bit 0 ambii senzori flex calibrați; bit 1 giroscop calibrat; bit 2 sesiune activă |

Aplicația decodifică numai primii doi senzori. Sloturile suplimentare ale firmware-urilor vechi sunt ignorate. Schema istorică a bazei păstrează coloanele vechi `f3`–`f5`, pentru compatibilitate, fără a le prezenta ca senzori actuali.

## Comenzi și calibrare

În USB/Wi-Fi: `C <cod> <valoare>`. Prin BLE: `[cod, valoare]` în caracteristica Control.

| Cod | Acțiune |
|---|---|
| 1 | Salvează poziția deschisă pentru ambii senzori flex |
| 2 | Salvează poziția îndoită pentru ambii senzori flex |
| 3 | Calibrează offsetul giroscopului (~2 s, mâna sprijinită) |
| 4 / 5 | Începe / oprește sesiunea |
| 6 | Prag orientativ de alertă (alerta este calculată pe telefon) |

**Codul 7 din prototipul vechi este nesuportat și nu acționează vreun motor sau LED.** Aplicația nu îl mai trimite.

Calibrarea flex cere ambele poziții valide și o diferență de cel puțin 2 kΩ pentru **fiecare** senzor. Pozițiile se salvează în memoria ESP32. La actualizarea din versiunea cu cinci sloturi se păstrează calibrarea primilor doi senzori. Dacă un senzor nu este conectat sau calibrarea nu este validă, valoarea lui rămâne `255`, iar calibrarea completă nu este confirmată.

Indicele curent este RMS-ul raportat la 30°/s, limitat la 0–100. Este un indicator tehnic pentru comparația sesiunilor, fără validare clinică pentru diagnostic sau stadializarea bolii. Nu compară direct evoluția bolii între persoane.

## Verificare efectuată

Firmware-ul poate fi verificat cu `pio run -e glove`; protocolul, simulatorul, USB/Wi-Fi și alertele au teste Flutter în `Aplicatie_Mobile/test/`. Compilarea și simularea nu confirmă calibrarea, poziționarea sau calitatea semnalului mănușii fizice; acestea necesită verificare cu montajul conectat.
