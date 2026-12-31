# Smart Glove

O mănușă cu senzori și o aplicație pentru persoanele cu Parkinson și medicii lor, în opt limbi. Pacientul urmărește tremorul mâinii și al vocii, își organizează medicamentele și păstrează un istoric. Medicul vede evoluția pacienților care i-au dat codul lor și scoate rapoarte PDF și CSV.

[**Deschide aplicația**](https://seress26.github.io/Smart-Glove1/) · [Vezi prezentarea video](https://seress26.github.io/Smart-Glove1/media/manusa-demo.mp4) · [Versiuni pentru Android](https://github.com/SereSS26/Smart-Glove1/releases)

[![Redă prezentarea Smart Glove. Ecranul pacientului cu o sesiune simulată, indicele de tremor și doi senzori flex.](docs/media/prezentare.jpg)](https://seress26.github.io/Smart-Glove1/media/manusa-demo.mp4)

Filmul arată versiunea 0.4, cu date demonstrative. Interfața de acum:

| Mâna, în timp real | Istoricul săptămânii | Testul vocal | Lista medicului |
|---|---|---|---|
| <img src="docs/media/ecran-live.webp" width="190" alt="Ecranul Live: inelul cu indicele de tremor 16 din 100, tremor ușor, și îndoirea degetelor"> | <img src="docs/media/ecran-istoric.webp" width="190" alt="Istoricul: media săptămânii, graficul pe zile cu pragul de alertă și sesiunile recente"> | <img src="docs/media/ecran-voce.webp" width="190" alt="Rezultatul testului vocal: indicele, comparația cu nivelul obișnuit și butonul de salvare"> | <img src="docs/media/ecran-medic.webp" width="190" alt="Lista medicului: pacienții care necesită atenție și motivul fiecăruia"> |

## Încearcă aplicația, fără cont

**[Deschide Smart Glove în browser](https://seress26.github.io/Smart-Glove1/)**. Pe pagina de autentificare, alege **Pacient** sau **Personal medical**, apoi apasă **Vezi un exemplu**. Exemplele rulează doar pe dispozitivul tău, cu date fictive: nu cer parolă și nu trimit nimic.

- **iPhone** — Deschide aplicația în Safari, apasă **Partajare → Adaugă pe ecranul principal → Adaugă**. Iconița Smart Glove va deschide aplicația web.
- **Android** — Folosește browserul sau instalează aplicația, când vrei notificări și legătura cu mănușa prin Bluetooth.
- **De pe calculator** — Scanează acest cod cu telefonul pentru a deschide aplicația web.

<img src="docs/media/descarca-qr.png" width="116" alt="Cod QR către aplicația web Smart Glove">

## Alege limba interfeței

Din selectorul de limbă de pe autentificare sau din **Setări**, pacientul și medicul pot alege **română, engleză, franceză, germană, chineză simplificată, japoneză, arabă sau maghiară**. Interfața se schimbă imediat, iar alegerea se păstrează pe dispozitiv. Româna este limba implicită; araba folosește afișare de la dreapta la stânga.

Denumirile medicamentelor, identificatorii, notițele și textul rețetei rămân în forma originală. Alegerea limbii interfeței nu traduce și nu interpretează rețeta.

## Medicamente și ore de administrare

Din **Notificări**, poți adăuga un medicament în patru moduri.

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
| Date Live despre tremor și mișcarea degetului mare și a arătătorului | Lista pacienților, cu motivul pentru care merită văzuți: tremor în creștere, aderență mică, impact, lipsa datelor |
| Teste ghidate: repaus, postură, mișcare, tapping, spirală și voce | Grafice pe 7, 30 sau 90 de zile și legătura dintre doze și tremor |
| Programul medicamentelor și evidența dozelor | Rapoarte PDF cu grafice și exporturi CSV |
| Întrebarea „Ești bine?” după un impact simțit de mănușă | Pacienți adăugați numai cu codul lor, tastat sau scanat |

Interfața folosește caractere Atkinson, ținte de atingere mari și text care poate fi mărit la 200 %, pe temă deschisă sau întunecată.

Mănușa folosește un ESP32, un MPU6050 la baza palmei și doi senzori flex. Se leagă de telefon prin Bluetooth, fără internet. Valorile sunt orientative. Proiectul nu este un dispozitiv medical.

## Conturi și date

- **Pacientul** își face singur cont și primește un cod. Medicul îl poate urmări doar cu acest cod. Pacientul oprește accesul oricând, iar codul se schimbă.
- **Personalul medical** își face cont, dar nu vede niciun pacient până la verificare: cu o invitație de unică folosință sau după aprobarea unui administrator.
- Regulile sunt aplicate de baza de date, nu de aplicație. Un cont poate fi șters definitiv din aplicație.
- Fotografiile rețetelor se citesc pe dispozitiv. Vocea pleacă la server numai cu acordul pacientului și nu se păstrează.

## Dezvoltare

| Componentă | Unde o găsești |
|---|---|
| Aplicația Flutter pentru iOS, Android și web | [Cod și rulare locală](Aplicatie_Mobile/) |
| Baza de date și rolurile Supabase | [Migrări, verificarea medicilor, teste](Aplicatie_Mobile/supabase/README.md) |
| Mănușa și protocolul de date | [Firmware ESP32](src/glove.cpp) · [Montaj și protocol](docs/HARDWARE.md) |
| Analiza vocii | [Server și instrucțiuni](voice_server/README.md) · [Ce măsoară și cât de bine](voice_server/EVALUATION.md) |
| Prezentarea live, în 3 minute | [Scenariu și plan de rezervă](docs/SCMUPT_DEMO.md) |
| Ce urmează | [Propuneri pentru concurs și după el](docs/COMPETITION_ROADMAP.md) |
| Verificări, semnare și publicare | [Ghidul proiectului](docs/DEPLOYMENT.md) · [Rezultate CI](https://github.com/SereSS26/Smart-Glove1/actions/workflows/verify-and-publish.yml) |

Proiect realizat de Artur, Solo și Alina.
