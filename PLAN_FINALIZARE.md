# Plan de finalizare — 5 decembrie 2026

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
- [ ] Verificarea vizuală și funcțională a aplicației web.
- [ ] Automatizare GitHub pentru teste/build/publicarea pe Pages și link de încercare în README.
- [ ] Rezultate și limite consemnate în documentație.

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
- Build iOS simulator: `xcodebuild` a încheiat cu `BUILD SUCCEEDED`; aplicația conține arhitecturile arm64 și x86_64, minimum iOS 15.5. Outputul generat este păstrat în cache local pentru a evita metadatele iCloud.
- Verificare GitHub pe checkout curat: analiza și cele 139 de teste au trecut pe Linux. Linkul local către outputul temporar iOS a fost exclus din versionare pentru portabilitate.
- Capturile din `Aplicatie_Mobile/screenshots/accessibility/` au fost generate și inspectate, inclusiv pacient/medic la 320 px și text 200%.

## Limite de validare

Testele de citire pe baza reală nu modifică politici, conturi, asocieri sau date clinice și nu încearcă scrieri interzise pe server. Lista de redirecturi și livrarea emailurilor pentru recuperarea parolei necesită acces la administrarea Supabase și nu au fost confirmate. Evaluarea ergonomiei cu persoane care au tremur și validarea clinică a indicelui necesită studii și probe separate.
