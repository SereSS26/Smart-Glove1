# Prezentarea live, în 3 minute

Ghidul pentru demonstrația Smart Glove în fața juriului SCMUPT, cu mănușa existentă: ESP32, MPU6050, doi senzori flex și baterie.

## Înainte de prezentare

**Cu câteva zile înainte**

1. Încearcă mănușa cu aplicația nouă, apoi publică baza, site-ul și serverul vocal. [Ordinea pașilor](DEPLOYMENT.md#conturi-și-date)
2. Creează contul medicului în aplicație. Generează o invitație și activează-l cu ea. [Comanda](../Aplicatie_Mobile/supabase/README.md#conturi-de-personal-medical)
3. Creează contul pacientului, leagă mănușa și fă câteva sesiuni în zile diferite, ca graficele să aibă ce arăta.
4. Leagă pacientul de medic: medicul scanează codul QR de pe telefonul pacientului.

**În ziua prezentării**

- [ ] Intră în aplicație cu un cont adevărat. Dacă nu merge, deschide proiectul în Supabase: planul gratuit îl oprește după o săptămână aproape fără activitate. Apasă **Resume project** și așteaptă câteva minute.
- [ ] Deschide [smart-glove-voice-ai.onrender.com/health](https://smart-glove-voice-ai.onrender.com/health). Serverul vocal gratuit pornește în aproximativ un minut.
- [ ] Încarcă bateria mănușii și ambele telefoane.
- [ ] Pornește mănușa și ține-o nemișcată 2 secunde. Verifică în Rezumat → Tremor că se mișcă ambele degete.
- [ ] Fă calibrarea cu mâna celui care o poartă.
- [ ] În sala prezentării, apasă **Spune ce ai nevoie** și zi „Am luat doza de dimineață”. Prima dată aplicația cere acordul pentru dictare și acces la microfon. Răspunde „Nu” la „Bifez?”, ca doza să rămână pentru demonstrație.
- [ ] Oprește notificările altor aplicații.

## Scenariul

| Timp | Ce arăți | Ce spui |
|---|---|---|
| 0:00–0:30 | **Rezumat → Tremor** pe telefonul pacientului: mâna se mișcă, cifra din palmă arată tremorul | „Între două consultații, medicul nu vede nimic. Mănușa măsoară acasă, prin Bluetooth, fără internet.” |
| 0:30–1:10 | **Testul vocal**: un „Aaaa” de 6 secunde, cu nivelul sunetului în direct, apoi comparația cu nivelul obișnuit al persoanei | „Nu punem diagnostice. Arătăm ce s-a schimbat față de omul însuși și spunem cât de bună a fost înregistrarea.” |
| 1:10–1:40 | **Asistentul**: apeși microfonul și spui „Am luat doza de dimineață”, apoi „Da”. Dacă rămâne timp: „Pot să mai iau una?” | „O mână care tremură nu nimerește butoane mici. Aplicația întreabă înainte să bifeze și refuză să dea sfaturi despre doze.” |
| 1:40–2:30 | **Telefonul medicului**: lista arată cine are nevoie de atenție și de ce; deschizi pacientul, 30 de zile, **efectul dozei** | „Aici se vede la câte ore după medicament revine tremorul. Medicul vede doar pacienții care i-au dat codul lor; regula stă în baza de date.” |
| 2:30–3:00 | **Consultația**: o pagină PDF cu întrebările pacientului și ce s-a schimbat, apoi pacientul oprește accesul medicului și lista se golește | „O singură pagină, citită într-un minut. Datele rămân ale pacientului.” |

Efectul dozei apare după cel puțin cinci zile cu măsurători la ore diferite după medicament. Cu conturi noi, arată-l pe exemple: în Istoricul exemplului de pacient sau, la exemplul de medic, în fișa lui Gheorghe Dumitru.

Dacă juriul întreabă de precizie, arată [EVALUATION.md](../voice_server/EVALUATION.md). Acolo scrie și ce nu a mers: vechiul model de voce nu recunoștea vocile de pe telefoane adevărate, așa că nu îl mai folosim.

## Dacă ceva nu merge

| Situație | Ce faci |
|---|---|
| Mănușa nu se leagă | Repornește mănușa și apasă **Încearcă din nou**. Un telefon nou se poate asocia doar în primele 3 minute după pornire. |
| Mănușa rămâne fără baterie | Explorează → Mănușa → **Demo**. Aplicația arată clar că datele sunt simulate; spune și tu asta. |
| Nu este internet în sală | Mănușa, testele, istoricul și rapoartele merg fără internet. Pentru medic, ieși din cont, alege **Personal medical** și **Vezi un exemplu de medic**: cinci pacienți fictivi, pe telefon. |
| Serverul vocal nu răspunde | Apasă **Nu mai aștept: vreau estimarea telefonului**. Folosește aceeași formulă. |
| Sala e prea zgomotoasă pentru voce | Aplicația refuză înregistrarea și explică de ce. Arată un test vocal salvat, din Istoric. |
| Asistentul nu aude sau nu este internet | Apasă **Scriu** și scrie aceeași propoziție. Comenzile se înțeleg pe telefon; doar dictarea are nevoie de internet. |
