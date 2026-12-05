# Smart Glove — aplicația mobilă

Aplicația Flutter pentru Android, iOS și web primește date de la mănușă (ESP32 + MPU6050 + **2 senzori flex: mare și arătător**, fără motor), înregistrează sesiuni și pregătește rapoarte pentru medic. Are autentificare Supabase și interfețe separate pacient/medic. [Încearcă versiunea web](https://seress26.github.io/Smart-Glove1/), cu senzori simulați. [Scanează un medicament sau încearcă demonstrația](../README.md).

## Limba interfeței

Selectorul din autentificare și din Setările pacientului sau medicului schimbă imediat interfața și salvează alegerea pe dispozitiv. Sunt disponibile română (implicit), engleză, franceză, germană, chineză simplificată, japoneză, arabă (RTL) și maghiară. Datele utilizatorului, denumirile medicamentelor și textul OCR rămân originale.

[Recunoașterea codurilor și textului, surse și limitări](../docs/SCAN_RECOGNITION.md). Limba interfeței nu selectează automat un model OCR și nu traduce rețete.

## Rulare

```
cd Aplicatie_Mobile
flutter run              # pe emulator sau pe telefonul legat prin USB
flutter test             # testele automate
flutter build apk --release
```

**Cu serverul (Supabase):** conturi reale, sincronizare și medicul pe alt telefon. Comanda e aceeași, cu configurația serverului:
```
flutter run --dart-define-from-file=config/supabase.json
flutter build apk --release --dart-define-from-file=config/supabase.json
```
Configurația publică Supabase este și valoare implicită în aplicație. Pentru rulare complet locală, folosește `--dart-define=SUPABASE_OFF=true`; testele obișnuite dezactivează automat backendul. Planul inițial: [PLAN_SUPABASE.md](PLAN_SUPABASE.md). Migrările bazei stau în `supabase/migrations/`.

```sh
# Verificare reală, fără scrieri în tabelele clinice:
flutter test tool/auth_live_readonly_test.dart --dart-define-from-file=config/supabase.json --reporter expanded
# Browser / GitHub Pages:
flutter build web --release --no-wasm-dry-run --no-web-resources-cdn --base-href /Smart-Glove1/ --dart-define-from-file=config/supabase.json
# iOS (verificare compilare; pentru instalare este necesară semnare Apple):
flutter build ios --release --no-codesign --dart-define-from-file=config/supabase.json
```

```sh
# Profilare reproductibilă: CPU pe 90 zile și rebuilduri Live la 10 Hz
flutter test tool/performance_profile_test.dart --reporter expanded
```

Instrucțiuni complete și limite pe platforme: [DEPLOYMENT.md](../docs/DEPLOYMENT.md).

APK-ul release ajunge în `build/app/outputs/flutter-apk/app-release.apk` și se poate instala direct pe orice telefon Android 7+.

În Android Studio: deschide folderul `Aplicatie_Mobile`, alege emulatorul sau telefonul și apasă **Run**.

## Structura

| Folder | Ce conține |
|---|---|
| `lib/core/` | contractul hardware, pachetul Live (14 octeți, 2 senzori + 3 sloturi rezervate), tema, textele, formatările |
| `lib/data/` | mănușa simulată, mănușa BLE, baza de date locală, setările, datele demo |
| `lib/state/` | starea aplicației (Riverpod): conexiunea, datele live, sesiunea, alertele |
| `lib/services/` | regula de alertă, notificările, exportul PDF/CSV |
| `lib/features/` | ecranele: prima pornire, Live, Sesiune, Istoric, Detaliu, Conectare, Calibrare, Setări |
| `test/` | testele automate |

## Mănușa reală

Firmware-ul principal se află în `../src/glove.cpp`, mediul PlatformIO `glove`. Aplicațiile native caută mănușa prin Wi-Fi. Telefonul și mănușa trebuie să fie în aceeași rețea. În Setări alege **Wi-Fi**, caută mănușa și pornește calibrarea. Măsurătorile sunt transmise la 10 Hz. Pentru probe pe Android există și o punte USB. [Montaj, configurarea rețelei și protocol](../docs/HARDWARE.md)

## De știut

- Proiectul stă pe Desktop, sincronizat cu iCloud. `build`, `.dart_tool` și `android/.gradle` sunt legături către foldere `.nosync`, ca iCloud să nu blocheze compilarea. Nu le înlocui cu foldere obișnuite.
- Aplicația nu este dispozitiv medical; valorile sunt orientative.
