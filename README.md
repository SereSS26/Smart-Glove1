# Smart Glove

O aplicație pentru persoanele cu Parkinson și medicii lor, disponibilă în opt limbi. Pacientul urmărește tremorul mâinii, își organizează medicamentele și păstrează un istoric al sesiunilor. Medicul poate deschide fișa unui pacient și urmări schimbările de la o săptămână la alta.

[**Deschide aplicația**](https://seress26.github.io/Smart-Glove1/) · [Vezi prezentarea video](https://seress26.github.io/Smart-Glove1/media/manusa-demo.mp4) · [Descarcă pentru Android](https://github.com/SereSS26/Smart-Glove1/releases/download/v0.4.0-test/Smart-Glove-test.apk)

[![Redă prezentarea Smart Glove. Ecranul pacientului cu o sesiune simulată, indicele de tremor și doi senzori flex.](docs/media/prezentare.jpg)](https://seress26.github.io/Smart-Glove1/media/manusa-demo.mp4)

Filmul arată interfața aplicației cu date demonstrative. Poți urmări pașii și fără sunet.

## Încearcă aplicația pe telefon

**[Deschide Smart Glove în browser](https://seress26.github.io/Smart-Glove1/)**. Pe pagina de autentificare, mergi la **Încearcă aplicația** și alege **Pacient** sau **Medic**. Aceste conturi sunt partajate și conțin date fictive. Folosește exemple fictive când le încerci.

- **iPhone** — Deschide aplicația în Safari, apasă **Partajare → Adaugă pe ecranul principal → Adaugă**. Iconița Smart Glove va deschide aplicația web.
- **Android** — Folosește browserul sau descarcă APK-ul de test din GitHub Releases. Pentru notificări locale și legătura cu mănușa prin Wi-Fi, instalează APK-ul. [Versiunea pentru Android](https://github.com/SereSS26/Smart-Glove1/releases/tag/v0.4.0-test)
- **De pe calculator** — Scanează acest cod cu telefonul pentru a deschide aplicația web.

<img src="docs/media/descarca-qr.png" width="116" alt="Cod QR către aplicația web Smart Glove">

## Alege limba interfeței

Din selectorul de limbă de pe autentificare sau din **Setări**, pacientul și medicul pot alege **română, engleză, franceză, germană, chineză simplificată, japoneză, arabă sau maghiară**. Interfața se schimbă imediat, iar alegerea se păstrează pe dispozitiv. Româna este limba implicită; araba folosește afișare de la dreapta la stânga.

Denumirile medicamentelor, identificatorii, notițele și textul rețetei rămân în forma originală. Alegerea limbii interfeței nu traduce și nu interpretează rețeta.

## Medicamente și ore de administrare

Din **Remindere**, poți adăuga un medicament în patru moduri.

| Ce ai la îndemână | Ce faci în aplicație |
|---|---|
| O cutie cu un cod | Fotografiezi codul QR, DataMatrix sau codul de bare. Aplicația verifică identificatorul și îl caută într-un catalog local restrâns de opt produse. |
| O cutie cu etichetă | Fotografiezi denumirea și concentrația. Aplicația propune denumirea și o notiță. Copiezi concentrația de pe etichetă în câmpul de verificare. |
| Rețeta medicului | Fotografiezi rețeta sau alegi o imagine din galerie. Verifici fiecare denumire citită. Dacă scrisul e greu de descifrat, poți corecta rezultatul sau introduce manual medicamentul. |
| Doar denumirea | O scrii direct. Poți adăuga și o notiță. |

Confirmi detaliile și stabilești programul primit de la medic: de câte ori pe zi și la ce ore apare medicamentul. Codul cutiei nu stabilește doza, orele sau stocul rămas. Fotografia este procesată pe dispozitiv. Un cod necunoscut poate fi completat din textul de pe cutie sau manual. Scanarea nu este un catalog național complet și nu garantează citirea scrisului de mână. [Cum funcționează recunoașterea și ce produse include](docs/SCAN_RECOGNITION.md). În browser poți consulta programul. Notificările la orele alese funcționează în aplicația nativă, cu permisiunea telefonului.

**Încearcă scanarea fără o cutie.** Salvează imaginea demonstrativă și alege-o din galerie la scanarea cutiei. [Imagine cu un cod de test](docs/media/exemplu-scanare.png)

## Măsurători și evoluție

| Pentru pacient | Pentru medic |
|---|---|
| Date Live despre tremor și mișcarea degetului mare și a arătătorului | Listă cu pacienții asociați contului |
| Sesiuni, teste ghidate și istoric | Grafice pentru ultimele 7, 30 sau 90 de zile |
| Programul medicamentelor și evidența dozelor | Rapoarte PDF și exporturi CSV |

Interfața folosește caractere Atkinson, ținte de atingere mari și spațiu între acțiuni. Un cont nou se creează din **Creează cont**. Rolul de medic este acordat în administrarea bazei de date.

Mănușa fizică folosește un ESP32, un MPU6050 la baza palmei și doi senzori flex. Conexiunea principală prevăzută pentru telefon este Wi-Fi. În browser poți încerca aceleași ecrane cu senzori simulați. Valorile sunt orientative. Proiectul nu este un dispozitiv medical.

## Dezvoltare

| Componentă | Unde o găsești |
|---|---|
| Aplicația Flutter pentru iOS, Android și web | [Cod și rulare locală](Aplicatie_Mobile/) |
| Baza de date și rolurile Supabase | [Migrări](Aplicatie_Mobile/supabase/migrations/) |
| Mănușa și protocolul de date | [Firmware ESP32](src/glove.cpp) · [Montaj și protocol](docs/HARDWARE.md) |
| Analiza vocală opțională în rețeaua locală | [Server și instrucțiuni](voice_server/README.md) |
| Verificări, semnare și publicare | [Ghidul proiectului](docs/DEPLOYMENT.md) · [Rezultate CI](https://github.com/SereSS26/Smart-Glove1/actions/workflows/verify-and-publish.yml) |

Proiect realizat de Artur, Solo și Alina.
