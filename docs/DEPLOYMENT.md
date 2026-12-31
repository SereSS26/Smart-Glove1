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

La prima scanare în browser, workerul, codul WebAssembly și modelele OCR se încarcă la cerere de pe același site, fără un serviciu OCR extern. La fel, rapoartele PDF se văd pe ecran cu pdf.js din `web/pdfjs/`, nu cu cod luat de pe un server străin. Aceste fișiere trebuie publicate împreună cu build-ul; nu elimina `web/scan/` și `web/pdfjs/`. Fotografiile sunt procesate local. Confirmarea și salvarea unui medicament în cont folosesc sincronizarea normală a datelor.

## Conturi și date

Aplicația se publică împreună cu migrarea bazei. **Ordinea contează**, pentru că aplicația veche nu mai poate lega pacienți după migrare, iar cea nouă are nevoie de ea:

1. Fă o copie de siguranță a bazei și aplică migrarea `20261230000005`. [Pașii, comenzile pentru invitații și aprobări](../Aplicatie_Mobile/supabase/README.md)
2. Publică serverul vocal și pune adresa lui în `Aplicatie_Mobile/config/supabase.json`, la `VOICE_SERVER_URL`. [Pașii pentru Render](../voice_server/README.md)
3. Integrează schimbările în `main`. Workflow-ul publică site-ul singur.
4. Publică o versiune nouă pentru Android și încarcă firmware-ul nou în mănușă. [Pașii](HARDWARE.md)
5. În Supabase, șterge sau schimbă parolele conturilor `pacient@manusa.ro` și `medic@manusa.ro` și ale pacienților `@demo.manusa.ro`. Parolele lor au fost publice în versiunile vechi ale proiectului. Aplicația nu mai are nevoie de ele: exemplele rulează pe telefon.

În Dashboard mai verifică:

- **Authentication › URL Configuration**: `https://seress26.github.io/Smart-Glove1/` și `ro.manusa.app://login-callback` sunt permise. Linkurile din e-mailuri se întorc acolo.
- **Authentication › Emails › SMTP**: planul gratuit trimite e-mailuri doar către membrii organizației și puține pe oră. Pentru pacienți reali ai nevoie de un serviciu SMTP propriu și de **Confirm email** pornit.
- **Authentication › Attack Protection**: pornește protecția împotriva parolelor compromise, dacă planul o include.

`config/supabase.json` conține numai valori publice: adresa, cheia **publishable** și adresa serverului vocal. Datele sunt protejate de regulile din bază (RLS), nu de ascunderea cheii. Nu adăuga chei `service_role`, parole de administrare sau tokenuri în depozit.

### Dovada că datele sunt separate

Pe o bază locală, cu conturi create de test, prin același cod ca aplicația:

```sh
cd Aplicatie_Mobile
supabase start
supabase test db
COD=$(psql postgresql://postgres:postgres@127.0.0.1:54322/postgres -Atc "select private.create_doctor_invite('test')")
flutter test tool/rls_check_test.dart --reporter expanded --dart-define=SUPABASE_URL=http://127.0.0.1:54321 \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=CHEIA_DIN_SUPABASE_STATUS --dart-define=DOCTOR_INVITE=$COD
```

Testul refuză orice altă adresă decât calculatorul local. Pe proiectul live, după migrare, există o verificare care nu scrie nimic. Are nevoie de un pacient și de un medic de test, scriși într-un fișier care rămâne la tine:

```sh
flutter test tool/auth_live_readonly_test.dart --reporter expanded \
  --dart-define-from-file=config/supabase.json --dart-define-from-file=conturi.json
```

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

Aplicația publicată acceptă numai HTTPS. HTTP merge doar în versiunile de depanare, pentru un server vocal pornit pe calculator.

## iOS

Pentru compilare sunt necesare macOS, Xcode și CocoaPods. Proiectul cere permisiuni pentru Bluetooth, microfon, cameră, galerie și Face ID. Ținta minimă a Podfile este iOS 15.5, cerută de integrarea ML Kit. Sunt activate în `permission_handler` permisiunile pentru microfon și Bluetooth.

Dacă proiectul este în Desktop/iCloud, rulează întâi `bash tool/prepare_ios_build.sh`. Scriptul păstrează artefactele existente și mută numai outputul iOS în cache local, în afara iCloud. Metadatele Finder adăugate automat în folderele sincronizate pot face să eșueze chiar și semnarea internă a unui build de simulator.

```sh
flutter build ios --simulator --debug --no-codesign --dart-define-from-file=config/supabase.json
flutter build ios --release --no-codesign --dart-define-from-file=config/supabase.json
```

Build-ul fără semnare verifică compilarea; nu este un IPA instalabil direct. Pentru TestFlight/App Store: deschide `ios/Runner.xcworkspace` în Xcode, configurează echipa Apple Developer și identificatorul aplicației, apoi arhivează și distribuie folosind propriul cont. Nu sunt necesare aceste operații pentru a încerca versiunea web pe iPhone.

## Funcții pe platforme

| Funcție | Web | Android | iOS |
|---|---|---|---|
| Conturi pacient și medic, grafice, rapoarte | Da | Da | Da |
| Exemple fără cont, cu senzori simulați | Da | Da | Da |
| Mănușa prin Bluetooth | Nu | Da | Da |
| Punte USB pentru depanare | Nu | Doar versiunea de dezvoltare | Nu |
| Notificări la ora dozei | Nu | Da, cu permisiuni | Da, cu permisiuni |
| Fotografie cutie, cod sau rețetă | Da | Da | Da |
| Test vocal | Da | Da | Da |

Testul vocal folosește serverul, cu acordul pacientului. Fără server, telefonul calculează singur o estimare.

Funcțiile native din cod nu înlocuiesc o probă cu telefonul și mănușa fizică. Indicele de tremor este o măsură tehnică orientativă, nu un scor clinic validat.
