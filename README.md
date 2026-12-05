# Mănușa

Mănușă inteligentă pentru monitorizarea tremorului mâinii, cu aplicație mobilă pentru pacient și medic.
Un ESP32 cu senzor de mișcare MPU6050 la baza palmei măsoară mișcarea mâinii, iar **doi senzori flex urmăresc degetul mare și arătătorul**. Hardware-ul nu are motor de vibrații. Aplicația arată datele în timp real, ghidează testele, păstrează istoricul, amintește de medicamente și le arată medicului evoluția.

> Nu este dispozitiv medical. Valorile sunt orientative și nu înlocuiesc evaluarea unui medic.

<p align="center">
  <img src="Aplicatie_Mobile/screenshots/accessibility/patient.png" alt="Interfața pacientului: buton mare pentru sesiune, tremor și doi senzori flex" width="300">
  <img src="Aplicatie_Mobile/screenshots/accessibility/doctor.png" alt="Interfața medicului: pacienți și evoluția tremorului" width="300">
</p>
<p align="center"><a href="docs/media/manusa-demo.mp4">Video al versiunii anterioare (MP4, 26 s)</a></p>

## Încearcă aplicația pe telefon

<p align="center">
  <a href="https://seress26.github.io/Smart-Glove1/">
    <img src="https://img.shields.io/badge/Deschide%20aplica%C8%9Bia-iPhone%20%C8%99i%20Android-A3214F?style=for-the-badge&logo=googlechrome&logoColor=white" alt="Deschide aplicația în browser pe iPhone sau Android">
  </a>
</p>

**[Deschide Mănușa în browser](https://seress26.github.io/Smart-Glove1/)**, apoi alege **Pacient** sau **Medic** din secțiunea „Încearcă aplicația”. Sunt conturi reale de test din baza Supabase, cu date fictive. În versiunea web, mănușa este simulată și acest lucru este afișat explicit. Nu introduce date personale în conturile publice demo.

- **iPhone:** deschide linkul în Safari. Din meniul de partajare poți alege **Adaugă pe ecranul principal**.
- **Android:** deschide același link în Chrome sau instalează APK-ul de mai jos pentru conectarea la hardware.
- **Calculator/tabletă:** medicul are listă de pacienți și grafice; pe ecran lat, lista și detaliile apar alăturat.

Versiunea web permite autentificare, sesiuni simulate, istoric, contul medicului și exporturi. Conectarea la mănușa reală, notificările locale, scanarea rețetei și testul vocal necesită aplicația nativă. Instalarea nativă pe iPhone prin TestFlight/App Store necesită semnare Apple Developer; un APK nu se instalează pe iPhone.

<p align="center">
  <a href="https://github.com/SereSS26/Smart-Glove1/releases/download/v0.3.0-test/Manusa-test.apk">
    <img src="https://img.shields.io/badge/Descarc%C4%83%20pentru%20Android-APK%20de%20test-D6336C?style=for-the-badge&logo=android&logoColor=white" alt="Descarcă pentru Android">
  </a>
</p>

<p align="center">
  <img src="docs/media/descarca-qr.png" alt="Cod QR pentru descărcarea aplicației" width="160"><br>
  <sub>Scanează codul cu camera telefonului ca să descarci direct.</sub>
</p>

**Pași de instalare (Android 7 sau mai nou):**

1. Pe telefon, apasă butonul **Descarcă pentru Android** de mai sus sau scanează codul QR. Se descarcă `Manusa-test.apk` (aproximativ 100 MB).
2. Deschide fișierul din notificarea de descărcare sau din aplicația **Fișiere › Descărcări**.
3. Android întreabă dacă permiți instalarea din această sursă: apasă **Setări**, activează **Permite din această sursă**, apoi revino și apasă **Instalează**.
4. Dacă apare un avertisment Google Play Protect („aplicație necunoscută”), alege **Instalează oricum**. Apare pentru că aplicația nu vine din Magazin Play.
5. Deschide **Mănușa** din lista de aplicații.

**De știut despre versiunea de test:**

- Poți intra cu butoanele **Pacient / Medic** sau îți poți face un cont nou de pacient cu **Creează cont**. Contul de medic vede 5 pacienți demo, cu date pe 90 de zile. Un cont nou de pacient nu primește automat acces de medic; rolul de medic se acordă în administrarea bazei.
- Serverul Supabase trebuie să fie activ; dacă proiectul este suspendat, autentificarea revine după reluarea lui din administrare.
- Fără mănușă, alege sursa **Demo** pe ecranul Live: aplicația folosește o mănușă simulată, ca să poți încerca toate ecranele.
- Testul de tremor vocal trimite înregistrarea la serverul `voice_server`, pornit pe un calculator din aceeași rețea Wi-Fi (pe Mac: `voice_server/start_mac.sh`, vezi [voice_server/README.md](voice_server/README.md)). Aplicația găsește singură serverul în rețea; adresa se poate scrie și de mână, în **Setări › Server analiză vocală (AI)**.
- Dacă înregistrarea are prea mult zgomot sau nu seamănă cu vocile pe care a învățat modelul, aplicația spune că rezultatul n-ar fi de încredere și cere o înregistrare nouă, în loc să dea un scor.
- E o versiune de test: o versiune viitoare poate cere dezinstalarea acesteia întâi.

Toate versiunile sunt în [Releases](https://github.com/SereSS26/Smart-Glove1/releases).

## Ce face aplicația

| Pentru pacient | Pentru medic |
|---|---|
| Live: tremorul (frecvență, indice tehnic 0–100) și îndoirea degetului mare + arătătorului | Lista pacienților, cu cei care necesită atenție primii |
| Teste ghidate: tremor în repaus, postural, în mișcare, tapping, voce (AI) | Graficele fiecărui pacient pe 7, 30 sau 90 de zile |
| Istoric pe zi, săptămână și lună, cu raport PDF | Rapoarte PDF și CSV |
| Alerte peste prag, vizibile în aplicație; feedback opțional pe telefon | Adăugarea unui pacient după codul lui |
| Remindere pentru medicamente și scanarea rețetei | |

## Structura proiectului

| Folder | Ce conține |
|---|---|
| [`Aplicatie_Mobile/`](Aplicatie_Mobile/) | aplicația Flutter (Android, iOS și web); rulare și detalii în [README-ul ei](Aplicatie_Mobile/README.md) |
| [`src/`](src/) | firmware-ul ESP32 (PlatformIO); mănușa: `glove.cpp`, mediul `glove` |
| [`tools/`](tools/) | puntea USB dintre mănușă și aplicație (`usb_bridge.py`) |
| [`voice_server/`](voice_server/) | serverul Python pentru analiza tremorului vocal |
| [`Documentatie/`](Documentatie/) | documentația proiectului |

## Interfață și verificări

Interfața folosește fontul Atkinson, butoane principale de minimum 64 dp, controale de minimum 56 dp în componentele comune, spațiu între acțiuni, etichete text și feedback vizual. Acțiunile principale ignoră apăsările repetate într-un interval de 650 ms. Textul mărit și ecranele înguste sunt verificate prin teste; aceasta nu înlocuiește evaluarea cu utilizatori.

[Planul și rezultatele](PLAN_FINALIZARE.md), [protocolul hardware](docs/HARDWARE.md) și [rularea/publicarea](docs/DEPLOYMENT.md) descriu implementarea și limitele. Workflow-ul [Verify and publish](.github/workflows/verify-and-publish.yml) rulează analiza, testele și build-urile web/Android/iOS. Pe `main`, publică automat versiunea web pe GitHub Pages.

## Echipa

Proiect realizat de Artur, Solo și Alina.
