# Rulare și publicare

## Versiunea web

Adresa aplicației: **https://seress26.github.io/Smart-Glove1/**.

GitHub Pages este configurat pentru GitHub Actions. Workflow-ul `.github/workflows/verify-and-publish.yml` verifică proiectul și publică pe Pages după un push pe `main`. Poate fi pornit și manual, din Actions → Verify and publish Mănușa → Run workflow → main.

Pentru dezvoltare sunt necesare Flutter 3.47.5 / Dart 3.13.4 sau o versiune compatibilă cu `pubspec.yaml` și `pubspec.lock`.

```sh
cd Aplicatie_Mobile
flutter pub get
flutter analyze
flutter test
flutter run -d chrome --dart-define-from-file=config/supabase.json
```

Build-ul Pages folosește baza `/Smart-Glove1/` și include resursele grafice local. SQLite rulează în WebAssembly și păstrează datele locale în IndexedDB. Nu redenumi și nu elimina `web/sqlite3.wasm` și `web/sqflite_sw.js`.

Pe iPhone se folosește Safari → Partajare → Adaugă pe ecranul principal; pe Android se poate deschide linkul în Chrome. Aplicația web trebuie încărcată prin HTTP(S), nu deschizând `index.html` ca fișier.

## Conturi și date

Butoanele „Pacient” și „Medic” de pe autentificare folosesc conturile demonstrative existente din Supabase. Parolele acestora sunt publice în proiect și nu trebuie refolosite pentru conturi reale. Datele lor sunt fictive și conturile sunt partajate. Conturile personale se creează prin „Creează cont”. Rolul `doctor` se acordă numai de un administrator în baza de date, niciodată prin formularul de înscriere.

`config/supabase.json` conține numai URL și cheie **publishable**. Protecția datelor este aplicată prin RLS, nu prin ascunderea acestei chei. Nu adăuga chei `service_role`, parole de administrare sau tokenuri GitHub în repository, build sau Pages.

Verificare reală a autentificării și izolării citirilor:

```sh
flutter test tool/auth_live_readonly_test.dart --dart-define-from-file=config/supabase.json --reporter expanded
```

Aceasta permite cererile de autentificare, dar blochează înainte de rețea orice scriere în tabelele clinice. Verifică pacientul și medicul, profilurile, pacienții asociați, evoluția și separarea datelor. Nu dovedește prin încercări reale că toate scrierile interzise sunt refuzate; pentru acestea se revizuiesc politicile din `supabase/migrations/` și se folosește o bază izolată de test.

**Nu rula automat `tool/seed_supabase_test.dart` pe o bază cu date de păstrat:** recreează datele demonstrative.

Pentru resetarea parolei, în Supabase → Authentication → URL Configuration trebuie să fie permise `https://seress26.github.io/Smart-Glove1/` și `ro.manusa.app://login-callback`. Codul revine la adresa web curentă sau la aplicația nativă, după platformă. Lista de redirecturi din administrarea serverului și livrarea emailurilor nu pot fi confirmate numai cu cheia publică.

## Android

```sh
flutter build apk --release --dart-define-from-file=config/supabase.json
```

APK-ul este în `build/app/outputs/flutter-apk/app-release.apk`; workflow-ul îl păstrează ca artifact `Manusa-Android-test`. Artifactele CI folosesc cheia de test a runnerului, care poate diferi între execuții. APK-ul publicat în [v0.3.0-test](https://github.com/SereSS26/Smart-Glove1/releases/tag/v0.3.0-test) a fost resemnat local cu cheia debug existentă, după compilarea în CI; cheia privată nu a fost trimisă în GitHub. Publicarea în Google Play necesită un keystore de release păstrat în afara repository-ului.

Pentru mănușă, telefonul și ESP32 se conectează la aceeași rețea Wi-Fi. USB prin `tools/usb_bridge.py` folosește `adb reverse` și este disponibil pe Android. Bluetooth rămâne implementat pentru compatibilitate, însă fluxul principal oferă Wi-Fi/USB. Firmware-ul și protocolul sunt descrise în [HARDWARE.md](HARDWARE.md).

Android permite HTTP pentru serverul vocal local cu adresă IP dinamică. Autentificarea și sincronizarea Supabase folosesc HTTPS. Serverul vocal trebuie pornit separat; nu este găzduit de GitHub Pages.

## iOS

Pentru compilare sunt necesare macOS, Xcode și CocoaPods. Proiectul include permisiuni Bluetooth, microfon, cameră, galerie și rețea locală. Ținta minimă a Podfile este iOS 15.5, cerută de integrarea ML Kit. Sunt activate în `permission_handler` permisiunile pentru microfon și Bluetooth.

Dacă proiectul este în Desktop/iCloud, rulează întâi `bash tool/prepare_ios_build.sh`. Scriptul păstrează artefactele existente și mută numai outputul iOS în cache local, în afara iCloud. Metadatele Finder adăugate automat în folderele sincronizate pot face să eșueze chiar și semnarea internă a unui build de simulator.

```sh
flutter build ios --simulator --debug --no-codesign --dart-define-from-file=config/supabase.json
flutter build ios --release --no-codesign --dart-define-from-file=config/supabase.json
```

Build-ul fără semnare verifică compilarea; nu este un IPA instalabil direct. Pentru TestFlight/App Store: deschide `ios/Runner.xcworkspace` în Xcode, configurează echipa Apple Developer și identificatorul aplicației, apoi arhivează și distribuie folosind propriul cont. Nu sunt necesare aceste operații pentru a încerca versiunea web pe iPhone.

## Funcții pe platforme

| Funcție | Web iPhone/Android | Android nativ | iOS nativ |
|---|---|---|---|
| Conturi pacient/medic și grafice | Da | Da | Da |
| Senzori simulați și sesiuni | Da | Da | Da |
| Mănușă Wi-Fi | Nu | Da | Da |
| Punte USB cu `adb reverse` | Nu | Da | Nu |
| Remindere în afara aplicației | Nu | Da, cu permisiuni | Da, cu permisiuni |
| Scanare rețetă / test vocal | Nu | Da | Da |

Disponibilitatea funcțiilor native în cod nu înlocuiește o probă cu telefonul și mănușa fizică. Indicele de tremor este o măsură tehnică orientativă, nu un scor clinic validat pentru progresia bolii.
