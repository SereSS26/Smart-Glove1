# Smart Glove — aplicația mobilă

Aplicația Flutter pentru Android, iOS și web primește date de la mănușă prin Bluetooth (ESP32 + MPU6050 + **2 senzori flex: mare și arătător**, fără motor), înregistrează sesiuni și teste și pregătește rapoarte pentru medic. Are autentificare Supabase și interfețe separate pentru pacient și medic. [Încearcă versiunea web](https://seress26.github.io/Smart-Glove1/), cu senzori simulați. [Scanează un medicament sau încearcă demonstrația](../README.md).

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
Configurația publică Supabase este și valoare implicită în aplicație. Pentru rulare complet locală, folosește `--dart-define=SUPABASE_OFF=true`; testele obișnuite dezactivează automat backendul. Migrările bazei, verificarea medicilor și testele ei: [supabase/README.md](supabase/README.md).

**Fără cont:** pe ecranul de autentificare alege rolul, apoi **Vezi un exemplu**. Se deschide un pacient sau un medic fictiv. Totul rămâne pe telefon.

```sh
# Browser / GitHub Pages:
flutter build web --release --no-wasm-dry-run --no-web-resources-cdn --base-href /Smart-Glove1/ --dart-define-from-file=config/supabase.json
# iOS (verificare compilare; pentru instalare este necesară semnare Apple):
flutter build ios --release --no-codesign --dart-define-from-file=config/supabase.json
```

## Verificări

```sh
flutter analyze
flutter test                                   # logica, ecranele, așezarea pe mai multe mărimi și limbi
flutter test tool/screenshots_test.dart        # capturi ale tuturor ecranelor, în build/screenshots/
flutter test tool/accessibility_preview_test.dart   # contrast, ținte de atingere, etichete pentru cititorul de ecran
flutter test tool/performance_profile_test.dart     # CPU pe 90 de zile și redesenările din pagina Tremor
```

Cum s-a ales recunoașterea vocii pentru asistent și cum se reface proba: [ASISTENT.md](../docs/ASISTENT.md).

Capturile se pot face în orice limbă, mărime și temă; comenzile sunt la începutul fișierului. Dovada că datele pacienților sunt separate și verificarea proiectului live: [DEPLOYMENT.md](../docs/DEPLOYMENT.md#dovada-că-datele-sunt-separate).

## Traduceri

Textul românesc este cheia: `tr('Adaugă {0}', [nume])`. Traducerile stau în `assets/l10n/`, câte un fișier pentru fiecare limbă, cu aceleași chei. `test/language_test.dart` găsește textele netraduse.

Fonturile pentru chineză și japoneză conțin doar caracterele folosite. După ce schimbi o traducere în aceste limbi, refă-le cu `python3 tool/subset_fonts.py FOLDERUL_CU_FONTURI_NOTO`.

Instrucțiuni complete și limite pe platforme: [DEPLOYMENT.md](../docs/DEPLOYMENT.md).

APK-ul release ajunge în `build/app/outputs/flutter-apk/app-release.apk` și se poate instala direct pe orice telefon Android 7+.

În Android Studio: deschide folderul `Aplicatie_Mobile`, alege emulatorul sau telefonul și apasă **Run**.

## Structura

| Folder | Ce conține |
|---|---|
| `lib/core/` | contractul hardware, pachetul Live (14 octeți, 2 senzori + 3 sloturi rezervate), tema, textele, formatările |
| `lib/data/` | mănușa Bluetooth și cea simulată, baza de date locală, sincronizarea, setările, exemplele fictive |
| `lib/state/` | starea aplicației (Riverpod): conexiunea, datele live, sesiunea, alertele |
| `lib/services/` | regula de alertă, notificările, asistentul vocal, efectul dozei, analiza vocii și a spiralei, exportul PDF/CSV |
| `lib/auth/` | conturile, verificarea medicilor, exemplele fără cont |
| `lib/ui/` | piesele de interfață folosite pe mai multe ecrane; regulile lor sunt în [DESIGN.md](DESIGN.md) |
| `lib/features/` | ecranele pacientului și ale medicului |
| `test/`, `tool/` | testele automate; verificările și uneltele pornite de mână |

## Mănușa reală

Firmware-ul se află în `../src/glove.cpp`, mediul PlatformIO `glove`. Aplicația instalată pe telefon caută mănușa prin Bluetooth: **Explorează → Mănușa → Caută mănușa**, apoi calibrarea. Măsurătorile sosesc de 10 ori pe secundă. În browser merg doar senzorii simulați. [Montaj, legare și protocol](../docs/HARDWARE.md)

## De știut

- Proiectul stă pe Desktop, sincronizat cu iCloud. `build`, `.dart_tool` și `android/.gradle` sunt legături către foldere `.nosync`, ca iCloud să nu blocheze compilarea. Nu le înlocui cu foldere obișnuite.
- Aplicația nu este dispozitiv medical; valorile sunt orientative.
