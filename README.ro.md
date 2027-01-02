# Smart Glove

O mănușă cu senzori și o aplicație pentru persoanele cu Parkinson și medicii lor, în opt limbi. Pacientul urmărește tremorul mâinii și al vocii, își organizează medicamentele, cere cu vocea ce are nevoie și păstrează un istoric. Medicul vede evoluția pacienților care i-au dat codul lor și scoate rapoarte PDF și CSV.

[**Deschide aplicația**](https://seress26.github.io/Smart-Glove1/) · [**Vezi filmul**](https://seress26.github.io/Smart-Glove1/media/manusa-demo.mp4) (40 de secunde, cu sunet) · [Versiuni pentru Android](https://github.com/SereSS26/Smart-Glove1/releases) · [English](README.md)

[![Vezi filmul Smart Glove: mănușa simte cât se îndoaie degetul mare și arătătorul, telefonul arată mâna în timp real, iar medicul urmărește pacientul pe tabletă](docs/media/smart-glove-preview.webp)](https://seress26.github.io/Smart-Glove1/media/manusa-demo.mp4)

Filmul arată aplicația adevărată, în engleză, cu date simulate. Mănușa și telefonul din film sunt desene 3D; telefonul are mărimea unui iPhone 18 Pro Max.

## Cum arată

![Opt ecrane de telefon. Rezumatul: o propoziție despre acum, apoi câte un card pentru tremor, dozele de azi și voce. Tremorul: o mână verde, mare, cu indicele 14 din 100 în palmă, iar degetul mare și arătătorul se umplu cât sunt îndoite. Dozele de azi: un inel cu 1 din 4 luate și programul zilei. Istoricul: media săptămânii, comparația cu săptămâna trecută și câte o bară pentru fiecare zi. Explorează: căutarea, notarea rapidă și paginile fixate. Asistentul: ce poți spune sau apăsa. Apoi Rezumatul și Istoricul, pe tema întunecată.](docs/media/ecrane-telefon.jpg)

![Partea medicului și tableta. Lista pacienților, cu motivul pentru care merită văzut fiecare; lista alături de pagina pacientului ales; pagina tremorului, în timp real, pe tabletă, cu meniu lateral; rezumatul unui pacient pe 30 de zile, cu episoadele de urmărit.](docs/media/ecrane-medic-tableta.jpg)

Ecranul spune un lucru pe rând: desenul, concluzia în cuvinte, apoi cifrele. Graficele răspund la deget și la cititorul de ecran. Pe tabletă și pe telefonul ținut culcat, filele trec într-un meniu lateral.

## Încearcă aplicația, fără cont

**[Deschide Smart Glove în browser](https://seress26.github.io/Smart-Glove1/)**. Pe pagina de autentificare, alege **Pacient** sau **Personal medical**, apoi apasă **Vezi un exemplu de pacient** sau **Vezi un exemplu de medic**. Exemplele rulează doar pe dispozitivul tău, cu date fictive: nu cer parolă și nu trimit nimic.

- **iPhone** — Deschide aplicația în Safari, apasă **Partajare → Adaugă pe ecranul principal → Adaugă**. Iconița Smart Glove va deschide aplicația web.
- **Android** — Folosește browserul sau instalează aplicația, când vrei notificări și legătura cu mănușa prin Bluetooth.
- **De pe calculator** — Scanează acest cod cu telefonul pentru a deschide aplicația web.

<img src="docs/media/descarca-qr.png" width="116" alt="Cod QR către aplicația web Smart Glove">

## Alege limba interfeței

Din selectorul de limbă de pe autentificare sau din **Setări**, pacientul și medicul pot alege **română, engleză, franceză, germană, chineză simplificată, japoneză, arabă sau maghiară**. Interfața se schimbă imediat, iar alegerea se păstrează pe dispozitiv. Româna este limba implicită; araba folosește afișare de la dreapta la stânga.

Denumirile medicamentelor, identificatorii, notițele și textul rețetei rămân în forma originală. Alegerea limbii interfeței nu traduce și nu interpretează rețeta.

## Spune ce ai nevoie

Butonul mare cu microfon stă pe toate filele pacientului. O apăsare și o propoziție: „Am luat doza de dimineață”, „Mă simt rigid”, „Fă raportul pentru medic”, „Mi-e rău, anunț-o pe fiica mea”. Același lucru se poate scrie sau apăsa.

Asistentul repetă ce a înțeles și întreabă înainte să bifeze o doză. Un medicament dictat se salvează numai după ce îl verifici pe ecran. Nu dă sfaturi despre doze și nu trimite nimic singur. Vocea devine text cu dictarea telefonului sau a browserului, de obicei prin Apple sau Google, și numai cu acordul tău. [Ce înțelege, ce refuză și cum a fost probat](docs/ASISTENT.md)

## Medicamente și ore de administrare

Din **Explorează → Medicamente**, poți adăuga un medicament în patru moduri.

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
| Efectul dozei: cum se schimbă tremorul în orele de după medicament | Același grafic, în fișa pacientului și în raport |
| Pagina „Consultația”: întrebările tale și ce s-a schimbat de la ultima vizită, pe o singură pagină PDF | Pagina pe care pacientul o aduce la consultație |
| Întrebarea „Ești bine?” după un impact simțit de mănușă | Pacienți adăugați numai cu codul lor, tastat sau scanat |

Interfața folosește fontul Inter, ținte de atingere mari și text care poate fi mărit la 200 %, pe temă deschisă sau întunecată.

Mănușa folosește un ESP32, un MPU6050 la baza palmei și doi senzori flex. Se leagă de telefon prin Bluetooth, fără internet. Valorile sunt orientative. Proiectul nu este un dispozitiv medical.

## Conturi și date

- **Pacientul** își face singur cont și primește un cod. Medicul îl poate urmări doar cu acest cod. Pacientul oprește accesul oricând, iar codul se schimbă.
- **Personalul medical** își face cont, dar nu vede niciun pacient până la verificare: cu o invitație de unică folosință sau după aprobarea unui administrator.
- Regulile sunt aplicate de baza de date, nu de aplicație. Un cont poate fi șters definitiv din aplicație.
- Aplicația merge și fără internet, iar ce e nou urcă în cont când se poate. Dacă intri în cont pe alt telefon, medicamentele, dozele, testele și istoricul vin din cont. Reminderele făcute de tine și contactul SOS rămân pe telefonul pe care le-ai pus.
- Fotografiile rețetelor se citesc pe dispozitiv. Vocea din testul vocal pleacă la server numai cu acordul pacientului și nu se păstrează.
- Întrebările pentru medic rămân pe telefon. Medicul le vede doar în pagina PDF pe care i-o arăți.

## Dezvoltare

| Componentă | Unde o găsești |
|---|---|
| Aplicația Flutter pentru iOS, Android și web | [Cod și rulare locală](Aplicatie_Mobile/) |
| Baza de date și rolurile Supabase | [Migrări, verificarea medicilor, teste](Aplicatie_Mobile/supabase/README.md) |
| Mănușa și protocolul de date | [Firmware ESP32](src/glove.cpp) · [Montaj și protocol](docs/HARDWARE.md) |
| Analiza vocii | [Server și instrucțiuni](voice_server/README.md) · [Ce măsoară și cât de bine](voice_server/EVALUATION.md) |
| Asistentul vocal | [Comenzi, reguli și probe](docs/ASISTENT.md) |
| Prezentarea live, în 3 minute | [Scenariu și plan de rezervă](docs/SCMUPT_DEMO.md) |
| Ce urmează | [Propuneri pentru concurs și după el](docs/COMPETITION_ROADMAP.md) |
| Verificări, semnare și publicare | [Ghidul proiectului](docs/DEPLOYMENT.md) · [Rezultate CI](https://github.com/SereSS26/Smart-Glove1/actions/workflows/verify-and-publish.yml) |

Proiect realizat de Artur, Solo și Alina.
