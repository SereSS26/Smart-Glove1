# Smart Glove: rulare și publicare

## Versiunea web

Adresa aplicației: **https://seress26.github.io/Smart-Glove1/**.

GitHub Pages este configurat pentru GitHub Actions. Workflow-ul `.github/workflows/verify-and-publish.yml` verifică proiectul și publică pe Pages după un push pe `main`. Poate fi pornit și manual, din Actions → workflow-ul de verificare și publicare → Run workflow → main.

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

## Limbile interfeței și scanarea

Interfața Smart Glove oferă română (implicit), engleză, franceză, germană, chineză simplificată, japoneză, arabă și maghiară. Alegerea din autentificare sau Setări se aplică imediat și se păstrează local. În arabă, direcția interfeței este RTL. Numele aplicației rămâne Smart Glove în toate limbile.

Selectorul schimbă textele interfeței. Nu traduce datele personale, numele medicamentelor, identificatorii sau rețeta. Citirea imaginilor are propriile limite: model latin pe nativ, română și engleză în browser. [Recunoaștere, catalog și atribuiri](SCAN_RECOGNITION.md).

La prima scanare în browser, workerul, codul WebAssembly și modelele OCR se încarcă la cerere de pe același site, fără un serviciu OCR extern. Aceste fișiere trebuie publicate împreună cu build-ul; nu elimina `web/scan/`. Fotografiile sunt procesate local. Confirmarea și salvarea unui medicament în cont folosesc sincronizarea normală a datelor.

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

APK-ul este în `build/app/outputs/flutter-apk/app-release.apk`. Workflow-ul îl păstrează ca artifact `Manusa-Android-test`. Pe GitHub distribuim un APK de test semnat cu cheia de test a proiectului, pentru actualizare peste versiunea anterioară. Cheia unui runner CI temporar poate fi diferită.

Pentru **Google Play**, configurează cheia ta de upload în `android/key.properties`, ignorat de Git. Câmpurile citite de Gradle sunt `storeFile` (cale absolută sau relativă la `android/`), `storePassword`, `keyAlias` și `keyPassword`. Când fișierul există, Gradle folosește această semnare. În lipsa lui se construiește varianta de test cu cheia debug.

```sh
flutter build appbundle --release --dart-define-from-file=config/supabase.json
```

Păstrează keystore-ul și parolele în afara depozitului. Pentru livrare în magazin verifică certificatul bundle-ului și încarcă fișierul în consola contului de dezvoltator. [Semnarea aplicațiilor Flutter pentru Android](https://docs.flutter.dev/deployment/android)

Pentru mănușă, telefonul și ESP32 se conectează la aceeași rețea Wi-Fi. Wi-Fi este prima opțiune pentru mănușa reală atât pe Android, cât și pe iPhone. Puntea USB de dezvoltare folosește `tools/usb_bridge.py` și `adb reverse` pe Android. [Firmware și conexiune](HARDWARE.md)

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
| Fotografie cutie, cod sau rețetă | Da, cu acces la cameră sau fișier imagine | Da | Da |
| Test vocal | Nu | Da, cu server vocal | Da, cu server vocal |

Disponibilitatea funcțiilor native în cod nu înlocuiește o probă cu telefonul și mănușa fizică. Indicele de tremor este o măsură tehnică orientativă, nu un scor clinic validat pentru progresia bolii.
