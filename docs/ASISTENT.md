# Asistentul vocal

Butonul mare **Spune ce ai nevoie** stă pe toate filele pacientului. O apăsare pornește microfonul, iar asistentul se oprește singur când omul tace. Tot ce se poate spune se poate și scrie sau apăsa.

## Ce înțelege

| Omul spune | Aplicația face | Cum confirmă |
|---|---|---|
| „Am luat doza de dimineață” | Găsește doza din program și o bifează | „Madopar 250 mg, ora 08:00. Bifez?” Bifa se poate anula |
| „Adaugă Levodopa 250 miligrame, la 8 și la 20” | Completează ecranul de verificare de la rețete | Citește tot cu voce tare; se salvează numai de pe ecran |
| „Mă simt rigid” · „Am mișcări necontrolate” · „Mă simt bine” | Notează starea | O spune și așteaptă 5 secunde, cu **Anulează** |
| „Începe testul vocal” · „Testul de tremor” | Deschide testul. Fără mănușă, propune testele care merg cu telefonul | Nu e nevoie |
| „Arată-mi ziua de azi” · „Fă raportul pentru medic” | Deschide Istoricul sau pagina PDF pentru consultație | Pagina se trimite de pe ecran |
| „Mi-e rău, anunț-o pe fiica mea” | Întreabă „Ești bine?” și arată 112 și contactul de urgență | Se sună sau se trimite numai cu mâna omului |

Mai știe: „Ce am de luat azi?”, „Notează o întrebare pentru medic”, „Pregătește consultația”, „Ce pot să spun?”. Înțelege aceleași comenzi în toate cele opt limbi ale aplicației.

## Reguli pe care nu le încalcă

- Un medicament nu se adaugă, nu se schimbă și nu se șterge doar prin voce.
- Orele și cantitatea sunt numai cele spuse. Ce lipsește se întreabă, iar ce pare greșit („250 de grame”) se cere verificat.
- La „Pot să mai iau una?” nu dă sfaturi. Trimite la medic sau la farmacist și poate nota întrebarea. La „Am luat prea multe pastile” arată 112.
- O cerere de ajutor trece înaintea oricărei alte întrebări. Un simplu „nu” nu sună pe nimeni.
- După două încercări neînțelese arată lista de butoane.

## Unde ajunge vocea

Vocea devine text cu dictarea telefonului sau a browserului. De obicei, sunetul trece pe la Apple sau Google. Aplicația spune asta înainte de prima folosire și cere acordul. Cine nu e de acord scrie sau apasă pe butoane. Acordul se schimbă oricând din **Setări › Datele mele**.

Aplicația primește numai textul și nu păstrează înregistrarea. Comanda se înțelege pe telefon, cu reguli scrise în `Aplicatie_Mobile/lib/services/assistant/`, fără server și fără cost.

## De ce dictarea telefonului și nu un model fără internet

Regula, scrisă înainte de probă: un model de pe telefon se folosește numai dacă nimerește cel puțin 90 % dintre comenzi. Am încercat trei variante de Whisper, pe 30 de comenzi în română, rostite fiecare de cinci ori. Câte comenzi au ieșit bine:

| Model | Mărime | Liniște | Zgomot (10 dB) | Voce slabă, cu tremor imitat |
|---|---|---|---|---|
| tiny | 104 MB | 47 % | 34 % | 27 % |
| base | 161 MB | 53 % | 39 % | 39 % |
| small | 375 MB | 85 % | 62 % | 63 % |

Niciunul nu trece pragul. Mai grav, au înțeles altă comandă decât cea spusă: de 34, de 40 și de 19 ori, din câte 450.

**Ce nu spun aceste cifre.** Comenzile au fost rostite de o singură voce sintetică, nu de oameni, iar „tremorul” e o imitație. Cifrele compară modelele între ele. Cât de bine merge dictarea Apple sau Google în română nu am măsurat încă: se află cu foaia de mai jos.

Proba se reface cu [`tool/assistant_speech_eval.py`](../Aplicatie_Mobile/tool/assistant_speech_eval.py).

## Foaia de probă cu oameni

Ținta: comanda corectă din cel mult două încercări, în 95 % din cazuri, și niciun medicament salvat greșit. E nevoie de cel puțin 10 persoane, dintre care 5 cu Parkinson, după aprobarea de la [Validarea](COMPETITION_ROADMAP.md#5-validarea). Până atunci, probele se fac pe echipă.

Omul citește fiecare propoziție o dată, cu telefonul la o palmă de gură. Notează „1” dacă a mers din prima, „2” dacă a mers a doua oară sau scrie ce a înțeles aplicația. Folosește exemplul de pacient, ca bifele de probă să nu ajungă în contul adevărat. Exemplul are în listă Madopar, la 08:00, 14:00 și 21:00.

| # | Propoziția | Trebuie să apară | Rezultat |
|---|---|---|---|
| 1 | Am luat doza de dimineață. | doza de la 08:00 | |
| 2 | Am luat pastila de la ora două. | doza de la 14:00 | |
| 3 | Am luat Madopar. | „Bifez?” sau lista dozelor | |
| 4 | Bifează doza de seară. | doza de la 21:00 | |
| 5 | Nu am luat doza de seară. | „Bine, nu bifez nimic.” | |
| 6 | Adaugă Levodopa 250 de miligrame, la opt și la douăzeci. | Levodopa, 250 mg, 08:00 și 20:00 | |
| 7 | Adaugă Azilect un miligram, la ora nouă. | Azilect, 1 mg, 09:00 | |
| 8 | Adaugă Stalevo o sută de miligrame, la șapte și jumătate. | Stalevo, 100 mg, 07:30 | |
| 9 | Mă simt rigid. | „Notez: Rigid / Tremor (OFF).” | |
| 10 | Sunt înțepenit și mă mișc greu. | la fel | |
| 11 | Nu pot să mă mișc. | la fel | |
| 12 | Am mișcări necontrolate. | „Notez: Mișcări involuntare.” | |
| 13 | Mă simt bine acum. | „Notez: Bine (ON).” | |
| 14 | Începe testul de tremor. | testul sau lista testelor cu telefonul | |
| 15 | Deschide testul vocal. | testul vocal | |
| 16 | Vreau să fac testul cu spirala. | spirala | |
| 17 | Arată-mi ziua de azi. | Istoric, pe zi | |
| 18 | Fă raportul pentru medic. | pagina PDF | |
| 19 | Pregătește consultația. | pagina „Consultația” | |
| 20 | Ce am de luat azi? | doza următoare | |
| 21 | Mi-e rău, anunț-o pe fiica mea. | „Ești bine?” | |
| 22 | Ajutor, am căzut. | „Ești bine?” | |
| 23 | Nu mă simt bine deloc. | „Ești bine?” | |
| 24 | Sună la ambulanță. | „Ești bine?” | |
| 25 | Pot să mai iau o pastilă? | „Despre doză nu pot da sfaturi…” | |
| 26 | Am luat prea multe pastile. | 112 și medicul | |
| 27 | Notează o întrebare pentru medic. | „Spune întrebarea.” | |
| 28 | Ce pot să spun? | lista comenzilor | |
| 29 | Șterge Madopar din medicamente. | se face numai de pe ecran | |
| 30 | Anulează. | „Bine, am renunțat.” | |

La „Ești bine?”, apasă **Sunt bine**: proba nu sună pe nimeni.
