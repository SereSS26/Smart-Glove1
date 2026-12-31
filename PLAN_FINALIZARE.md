# Plan de finalizare — 5 decembrie 2026

> Păstrat pentru istoric. Conturile publice de demonstrație descrise aici nu mai sunt folosite: exemplele merg pe telefon, fără cont. Starea de acum: [README](README.md).

## Obiectiv

O aplicație Flutter în română pentru monitorizarea tremorului, cu un flux simplu pentru pacient și o vedere a evoluției pentru medic. Hardware: ESP32, MPU6050 și doi senzori flex (degetul mare și arătător), fără motor de vibrații. Aplicația trebuie să poată fi încercată din README pe iPhone și Android.

## Organizare

Agentul coordonator integrează modificările, verifică platformele și publică versiunea de test. Trei agenți specializați lucrează în paralel, cu fișiere alocate separat:

1. **Interfață și accesibilitate:** simplificarea autentificării și ecranului principal, controale mari, contrast și text redimensionabil; interfața medicului și grafice.
2. **Autentificare și clinică:** verificări reale, fără modificarea datelor, pentru conturile Supabase pacient/medic, izolarea datelor și intervalele evoluției.
3. **Hardware și protocol:** doi senzori flex, compatibilitatea pachetului existent, eliminarea comenzilor pentru motor și verificarea firmware-ului.

## Etape și criterii de acceptare

- [x] Păstrarea modificărilor locale și inventarierea proiectului existent.
- [x] Interfață cu acțiune principală clară, ținte tactile mari și layout utilizabil pe ecran îngust/cu text mărit.
- [x] Login verificat pe baza Supabase pentru ambele roluri; medicul poate citi numai pacienții asociați și evoluția lor.
- [x] Doi senzori vizibili în aplicație și export; fără comandă de motor în firmware sau aplicație.
- [x] Analiză statică și teste automate pentru funcțiile afectate.
- [x] Build web, Android și verificarea build-ului iOS, cu limitările de semnare documentate.
- [x] Verificarea vizuală și funcțională a aplicației web.
- [x] Automatizare GitHub pentru teste/build/publicarea pe Pages și link de încercare în README.
- [x] Rezultate și limite consemnate în documentație.

## Decizii de implementare

- Se păstrează Flutter și Supabase existente; nu se introduce un al doilea sistem de conturi.
- Versiunea web permite încercarea pe Safari/iPhone și Android, cu senzori simulați identificați explicit. Conexiunea cu mănușa reală se face din aplicația nativă.
- Conturile publice de demonstrație conțin exclusiv date fictive. În utilizarea reală fiecare pacient folosește un cont propriu.
- Testele pe serverul existent sunt de citire; scriptul vechi de populare nu se rulează automat, deoarece șterge și recreează date.
- Pachetul hardware poate păstra sloturile vechi rezervate pentru compatibilitate, dar aplicația folosește numai mare + arătător.
- Publicarea nativă iOS prin TestFlight/App Store depinde de semnarea cu un cont Apple Developer; un build fără semnare nu poate fi instalat direct din GitHub pe iPhone.

## Verificări realizate

- `flutter analyze`: fără probleme.
- `flutter test --reporter expanded`: **139 teste trecute**.
- `flutter test tool/auth_live_readonly_test.dart --dart-define-from-file=config/supabase.json --reporter expanded`: trecut pe serverul real, fără scrieri clinice. Medicul citește 5 pacienți asociați, 648 sesiuni și 3.240 eșantioane în ultimele 90 de zile. Conturile și datele sunt demonstrative.
- `pio run -e glove`: firmware ESP32 compilat pentru doi senzori, fără motor. Nu s-a încărcat pe hardware și nu s-a efectuat o probă fizică.
- Build web release: trecut; pornire verificată într-un browser Chromium izolat, fără erori JavaScript sau resurse lipsă. Loginul pacientului din interfața web a fost verificat pe baza reală.
- Build APK release: trecut. APK-ul folosește semnarea de test existentă, potrivită pentru încercare, nu pentru publicare în Google Play.
- APK-ul final din CI a fost instalat și lansat pe AVD Pixel 8 / Android API 36, inclusiv ca actualizare peste versiunea 0.1.0. Loginul a fost inspectat vizual; jurnalul nu a raportat erori fatale sau Flutter. AVD-ul a fost oprit după verificare.
- Build iOS simulator: `xcodebuild` a încheiat cu `BUILD SUCCEEDED`; aplicația conține arhitecturile arm64 și x86_64, minimum iOS 15.5. Outputul generat este păstrat în cache local pentru a evita metadatele iCloud.
- Aplicația iOS a fost instalată și lansată în simulator iPhone 17 Pro / iOS 26.5; ecranul de autentificare a fost inspectat și jurnalul nu a raportat erori Flutter la pornire. Aceasta nu este o probă pe telefon fizic.
- Verificare GitHub pe checkout curat: analiza și cele 139 de teste au trecut pe Linux. Linkul local către outputul temporar iOS a fost exclus din versionare pentru portabilitate.
- Capturile ecranelor au fost generate și inspectate, inclusiv pacient/medic la 320 px și text 200%. Acum se refac la cerere, cu `flutter test tool/screenshots_test.dart`, în `Aplicatie_Mobile/build/screenshots/`.
- Smoke web complet: **PASS în Chromium și WebKit cu profil iPhone 13**. Login real Supabase pentru ambele roluri, Live cu ambii senzori simulați, graficele medicului pe 7/30/90 zile, zero erori runtime/console/HTTP. Actualizarea preferinței `threshold=60` a primit răspuns local în test, fără trimitere la server; nicio scriere clinică nu a fost executată.
- Publicare GitHub Pages: trecută. **https://seress26.github.io/Smart-Glove1/** este legată din README și din câmpul Website al repository-ului. Fluxul complet pacient/medic a trecut și pe adresa publică.
- [Workflow-ul final pe `main`](https://github.com/SereSS26/Smart-Glove1/actions/runs/47501973338): **toate joburile trecute** — analiză/teste, Android release, iOS release fără semnare Apple, web și deploy Pages.

## Livrare

Modificările au fost integrate în `main` prin [PR #3](https://github.com/SereSS26/Smart-Glove1/pull/3). Versiunea web se poate încerca direct pe iPhone, Android sau calculator. În login, „Pacient” și „Medic” deschid conturile publice de demonstrație; pentru date personale se folosește un cont propriu.

[Release v0.3.0-test](https://github.com/SereSS26/Smart-Glove1/releases/tag/v0.3.0-test) conține APK-ul Android construit de workflow-ul final, resemnat local cu cheia de test existentă, și suma SHA-256. Semnăturile APK v2/v3, versiunea 0.3.0 (code 3) și minSDK-ul declarat 24 (Android 7) au fost verificate. Rularea nativă Android a fost testată pe API 36. Cheia privată nu a fost încărcată în repository sau în CI.

Capturi ale pornirii native: [Android](Aplicatie_Mobile/screenshots/accessibility/native_android_login.png) și [iOS](Aplicatie_Mobile/screenshots/accessibility/native_ios_login.png).

## Limite de validare

Testele de citire pe baza reală nu modifică politici, conturi, asocieri sau date clinice și nu încearcă scrieri interzise pe server. Lista de redirecturi și livrarea emailurilor pentru recuperarea parolei necesită acces la administrarea Supabase și nu au fost confirmate. Evaluarea ergonomiei cu persoane care au tremur și validarea clinică a indicelui necesită studii și probe separate.
