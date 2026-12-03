# Mănușa

Mănușă inteligentă pentru monitorizarea tremorului mâinii, cu aplicație mobilă pentru pacient și medic.
Pe dosul mâinii, un ESP32 cu senzor de mișcare (MPU6050) măsoară frecvența și intensitatea tremorului, iar cinci senzori flex urmăresc fiecare deget. Aplicația arată datele în timp real, ghidează testele, păstrează istoricul, amintește de medicamente și le arată medicului evoluția.

> Nu este dispozitiv medical. Valorile sunt orientative și nu înlocuiesc evaluarea unui medic.

<p align="center">
  <img src="docs/media/manusa-demo.gif" alt="Demonstrație: autentificare, Live, teste ghidate, istoric, remindere, scanarea rețetei și ecranele medicului" width="320">
</p>
<p align="center"><a href="docs/media/manusa-demo.mp4">Video la calitate mai bună (MP4, 26 s)</a></p>

## Încearcă aplicația pe telefon

<p align="center">
  <a href="https://github.com/SereSS26/Smart-Glove1/releases/download/v0.2.0-test/Manusa-test.apk">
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

- Poți intra cu butoanele **Conturi demo** (Pacient / Medic) sau îți poți face un cont nou de pacient cu **Creează cont**. Contul de medic vede 5 pacienți demo, cu date pe 90 de zile.
- Serverul de conturi (Supabase, plan gratuit) se oprește după 7 zile fără activitate; dacă intrarea dă eroare de conexiune, anunță echipa ca să-l repornească.
- Fără mănușă, alege sursa **Demo** pe ecranul Live: aplicația folosește o mănușă simulată, ca să poți încerca toate ecranele.
- Testul de tremor vocal trimite înregistrarea la serverul `voice_server`, pornit pe un calculator din aceeași rețea Wi-Fi (pe Mac: `voice_server/start_mac.sh`, vezi [voice_server/README.md](voice_server/README.md)). Aplicația găsește singură serverul în rețea; adresa se poate scrie și de mână, în **Setări › Server analiză vocală (AI)**.
- Dacă înregistrarea are prea mult zgomot sau nu seamănă cu vocile pe care a învățat modelul, aplicația spune că rezultatul n-ar fi de încredere și cere o înregistrare nouă, în loc să dea un scor.
- E o versiune de test: o versiune viitoare poate cere dezinstalarea acesteia întâi.

Toate versiunile sunt în [Releases](https://github.com/SereSS26/Smart-Glove1/releases).

## Ce face aplicația

| Pentru pacient | Pentru medic |
|---|---|
| Live: tremorul (frecvență, indice 0–100) și îndoirea celor 5 degete | Lista pacienților, cu cei care necesită atenție primii |
| Teste ghidate: tremor în repaus, postural, în mișcare, tapping, voce (AI) | Graficele fiecărui pacient pe 7, 30 sau 90 de zile |
| Istoric pe zi, săptămână și lună, cu raport PDF | Rapoarte PDF și CSV |
| Alerte peste prag, cu vibrația mănușii | Adăugarea unui pacient după codul lui |
| Remindere pentru medicamente și scanarea rețetei | |

## Structura proiectului

| Folder | Ce conține |
|---|---|
| [`Aplicatie_Mobile/`](Aplicatie_Mobile/) | aplicația Flutter (Android); rulare și detalii în [README-ul ei](Aplicatie_Mobile/README.md) |
| [`src/`](src/) | firmware-ul ESP32 (PlatformIO); mănușa: `glove.cpp`, mediul `glove` |
| [`tools/`](tools/) | puntea USB dintre mănușă și aplicație (`usb_bridge.py`) |
| [`voice_server/`](voice_server/) | serverul Python pentru analiza tremorului vocal |
| [`Documentatie/`](Documentatie/) | documentația proiectului |

## Echipa

Proiect realizat de Artur, Solo și Alina.
