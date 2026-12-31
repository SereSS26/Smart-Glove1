# Ce urmează: propuneri pentru concurs

Nimic din acest document nu este construit. Sunt propuneri, puse în ordinea în care merită făcute. Ce există deja este descris în [README](../README.md).

## Pe scurt

| Când | Propunerea | Impact | Efort | Pe ce se sprijină |
|---|---|---|---|---|
| **Înainte de concurs** | [Asistent vocal](#1-asistentul-vocal), cu buton și șase comenzi | Foarte mare | 8–10 zile | citirea rețetei, ecranul de confirmare, vocea care ghidează testele |
| | [Curba dozei](#efectul-dozei): cum se schimbă tremorul la 1, 2, 3 ore după medicament | Mare | 3–4 zile | mediile pe minut și dozele bifate |
| | [Pagina de dinaintea consultației](#pagina-de-dinaintea-consultației), din reguli | Mare | 2–3 zile | raportul PDF și raportul automat |
| | [Studiu mic](#5-validarea) cu un neurolog | Foarte mare | 3–4 săptămâni, mai ales aprobări | mănușa de acum |
| **1–3 luni** | Asistent care înțelege fraze libere, în opt limbi | Mare | 3–4 săptămâni | serverul vocal, cu cont și acord |
| | [Tapping pe cameră](#2-camera), la ambele mâini | Mare | 3–4 săptămâni | mănușa, ca etalon |
| | [Avertizări explicate](#avertizări-explicate) pentru medic | Mare | 2–3 săptămâni | motivele din lista pacienților |
| **3–12 luni** | Mers, blocaje la mers, expresia feței | De cercetat | luni, cu date noi | un partener clinic |
| | Certificare ca dispozitiv medical | Necesar pentru clinici | peste un an | studiul de mai sus |

Dacă timpul ajunge pentru un singur lucru, acela este asistentul vocal. Dacă ajunge pentru două, al doilea este studiul mic: un grafic cu scorul neurologului lângă indicele mănușii convinge mai mult decât orice funcție nouă.

## 1. Asistentul vocal

Un ecran cere mișcări fine, exact ce pierde un om cu tremor. Vocea ocolește problema, dar nu e o soluție gata făcută: boala schimbă și vocea. Într-un studiu american, un sistem care greșea 3,4 % din cuvinte la vorbitori obișnuiți greșea 36,3 % la persoane cu Parkinson și tot 23,7 % după ce a fost antrenat pe vocile lor [1]. De aceea asistentul are o listă scurtă de comenzi, repetă ce a înțeles și nu salvează nimic periculos fără confirmare.

### Primele șase comenzi

| Omul spune | Aplicația face | Cum confirmă |
|---|---|---|
| „Am luat doza de dimineață” | Găsește doza programată și o bifează | „Madopar 250, ora 8. Bifez?” Da sau Nu |
| „Adaugă Levodopa 250 miligrame, la 8 și la 20” | Completează ecranul de verificare de la rețete | Citește tot cu voce tare; se salvează numai de pe ecran |
| „Mă simt rigid” · „Am mișcări necontrolate” | Notează starea OFF sau mișcările involuntare | O citește și așteaptă 5 secunde, cu „Anulează” |
| „Începe testul de tremor” · „Testul vocal” | Deschide testul | Nu e nevoie |
| „Arată-mi ziua de azi” · „Fă raportul pentru medic” | Deschide Istoricul sau previzualizarea PDF | Raportul se trimite de pe ecran |
| „Mi-e rău, anunț-o pe fiica mea” | Deschide „Ești bine?”, cu contactul de urgență și 112 | Mesajul pleacă după „Da, trimite” sau o apăsare |

Exemplu, cu un nume neclar:

> **Omul:** Adaugă Madopar două sute cincizeci, dimineața la opt și seara la opt.
> **Aplicația:** Am înțeles: Madopar, doi-cinci-zero miligrame, câte o dată la 8:00 și la 20:00. În listă ai Madopar 250. Pe acesta îl adaug?
> **Omul:** Da.
> **Aplicația:** L-am pus pe ecran. Verifică-l cu rețeta și apasă Salvează.

### Cum funcționează

1. **Ascultare.** O singură apăsare pe un buton mare, prezent pe toate ecranele pacientului. Se oprește singur la liniște. Fără cuvânt de trezire: un microfon mereu pornit consumă bateria și ridică întrebări legitime despre intimitate.
2. **Voce în text, pe telefon.** Pachetul `sherpa_onnx` rulează fără internet pe Android și iOS [2]. Alegerea modelului se face prin măsurare, nu din reclamă: pentru română, un model mare ajustat greșește cam 10–11 % din cuvinte [3], iar unul mic, care încape ușor pe telefon, a raportat 42 % [4]. Pentru șase comenzi cu cuvinte cunoscute poate fi de ajuns; pentru dictare liberă, nu.
3. **Text în comandă, cu reguli.** Aplicația are deja un cititor de rețete care înțelege „Madopar 250 mg 1 cp de 3 ori pe zi”. Aceleași reguli, plus sinonimele comenzilor, merg fără internet și fără cost.
4. **Fraze libere, după concurs.** Doar ce nu înțeleg regulile ajunge la un model de limbaj mic, care primește propoziția și lista acțiunilor permise, fără nume, cont sau istoric. Răspunde numai în formatul cerut (acțiune, medicament, cantitate, ore). Orice alt răspuns se aruncă.
5. **Verificare, aceeași pe ambele drumuri.** Medicamentul trebuie să se potrivească cu lista omului sau cu un catalog oficial. La nume asemănătoare se arată variantele. Cantitatea și orele sunt cele rostite; dacă lipsesc, aplicația întreabă.
6. **Citire înapoi, confirmare, execuție** prin funcțiile care există. Fiecare acțiune se poate anula.

### Reguli care nu se negociază

- Un medicament nu se adaugă, nu se schimbă și nu se șterge doar prin voce.
- Aplicația nu alege doza și nu răspunde la „pot să iau încă una?”. Spune să întrebe medicul sau farmacistul.
- La „mi-e rău” nu pune diagnostice. Arată 112 și contactul de urgență.
- După două încercări neînțelese, trece la butoane mari, fără reproș.
- Înregistrarea se șterge după transformarea în text. Dacă pleacă la server, cere același acord ca testul vocal.

### Cost, viteză și cum știm că merge

Varianta pe telefon nu costă nimic. O comandă trimisă la un model mic (de exemplu Claude Haiku 5.5, la 0,10 $ intrare și 0,50 $ ieșire pe un milion de tokeni [5]) ar costa aproximativ 0,0002 $, pentru 1.500 de tokeni trimiși și 150 primiți. La 20 de comenzi pe zi, asta înseamnă în jur de 0,14 $ pe lună pentru un pacient.

Ținte, de măsurat înainte de a le spune juriului: 30 de fraze, 10 persoane, dintre care cel puțin 5 cu Parkinson; comanda corectă din cel mult două încercări în 95 % din cazuri; niciun medicament salvat greșit; sub 2 secunde până la citirea înapoi.

### Zece zile

Zilele 1–2, butonul și înregistrarea. Zilele 3–4, trei modele de voce comparate pe aceleași 30 de fraze. Zilele 5–6, regulile și testele lor. Ziua 7, citirea înapoi în română și engleză. Ziua 8, ecranele. Zilele 9–10, probe cu oameni și corecturi. Dacă în ziua 4 niciun model nu trece de 90 % pe comenzi, recunoașterea se mută pe serverul vocal, cu acordul omului.

### De ce convinge

Juriul poate încerca pe loc: cineva spune „Am luat doza”, iar bifa apare pe telefonul medicului. Partea care ne deosebește este cea despre greșeli. Mulți arată un asistent care înțelege; puțini arată ce face când nu înțelege.

## 2. Camera

**Tapping pe cameră (1–3 luni).** Telefonul urmărește degetele cu MediaPipe și măsoară viteza, ritmul, pauzele și cât scade deschiderea de la o atingere la alta. Metoda are sprijin: pe înregistrări făcute mai ales acasă de 250 de persoane, un model a greșit în medie cu 0,58 puncte pe scara 0–4, față de 0,53 la neurologi și 0,83 la alți doi evaluatori certificați [6].

- **Avantajul nostru:** mănușa măsoară aceleași două degete, deci poate verifica precizia camerei. Apoi camera măsoară și mâna fără mănușă, iar medicul vede diferența dintre mâini.
- Filmarea se prelucrează pe telefon și nu se salvează. Rămân doar numerele.

**Rețetă și cutie (1–3 luni).** Un cod GS1 și textul de pe cutie trebuie să spună același lucru; dacă nu, aplicația întreabă. Catalogul de opt produse crește din nomenclatorul ANMDMR, după ce verificăm condițiile de folosire. Avertizările despre combinații vin din prospectul oficial, citat, nu dintr-un model.

**Mers, blocaje la mers, expresia feței (cercetare).** Cer filmări etichetate de neurologi și un acord separat. Nu le promitem la concurs.

## 3. Toate semnalele la un loc

### Efectul dozei

Când efectul medicamentului scade înainte de doza următoare, simptomele revin. Fenomenul scapă ușor la consultație: într-un studiu cu 617 pacienți, neurologii l-au găsit la 56,9 %, iar un chestionar completat de pacienți la 67,3 %. La cei cu boala sub doi ani și jumătate, 21,8 % față de 41,8 % [7].

Aplicația are ambele jumătăți ale răspunsului: tremorul pe minut și ora fiecărei doze. Propunerea este un grafic cu tremorul mediu la fiecare oră de după doză și o propoziție, de forma „în 9 din ultimele 14 zile, indicele crește de la a treia oră”. Medicul interpretează; aplicația nu propune schimbarea dozei.

### Pagina de dinaintea consultației

O pagină cu ce s-a schimbat de la vizita trecută, dozele sărite, curba dozei, episoadele și întrebările notate de pacient. Prima variantă se face din reguli, ca raportul de acum.

Mai târziu, un model de limbaj poate scrie propozițiile, cu trei condiții: fiecare propoziție are legătură spre măsurătoarea din care vine, programul compară fiecare număr cu baza de date și respinge textul care nu se potrivește, iar pagina spune că e scrisă automat.

### Avertizări explicate

- **Înrăutățire rapidă:** trei zile la rând peste nivelul obișnuit al persoanei, nu peste un prag general. Cardul spune ce a contribuit: „tremor +18, voce +4, 3 doze sărite”.
- **Cădere:** mănușa simte deja impactul. Confirmarea cu accelerometrul telefonului ar scădea alarmele false.
- **Un model învățat** (cu contribuția fiecărui semnal, de tip SHAP) înlocuiește regulile numai dacă e mai bun decât ele la pacienți pe care nu i-a văzut. Aceeași regulă a scos deja din aplicație vechiul model de voce.

Că direcția e realistă o arată ceasurile: un sistem pe Apple Watch a urmărit tremorul de repaus și mișcările involuntare și a prins schimbările după tratament la 94 % dintre participanți [8].

## 4. Demonstrația de 3 minute

Scenariul, pregătirea și planul de rezervă sunt în [SCMUPT_DEMO.md](SCMUPT_DEMO.md). Dacă asistentul vocal e gata, intră în locul bifei făcute cu mâna, la minutul 1:10. Merită adăugat, oricum:

- **Juriul încearcă singur.** Un cod QR pe masă deschide exemplul de pacient. Un membru al juriului face testul vocal pe telefonul lui și își vede propriul rezultat.
- **Două ecrane alăturate.** Pacientul oprește accesul, iar pacientul dispare de pe telefonul medicului. Se vede în două secunde și spune totul despre date.
- **O filmare de rezervă** de 60 de secunde, cu versiunea de acum.

## 5. Validarea

### Un studiu mic, bine făcut

- **Cine:** 20–30 de persoane cu Parkinson sau tremor esențial și 10–15 persoane sănătoase de vârstă apropiată, împreună cu o clinică de neurologie.
- **Cum:** o vizită de 40 de minute. Neurologul dă notele MDS-UPDRS pentru tremor și tapping fără să vadă aplicația. Fiecare test se face de două ori.
- **Ce aflăm:** cât de bine urmează indicele nota medicului, cât diferă două măsurători la rând și care e cea mai mică schimbare care înseamnă ceva. Un chestionar de ușurință spune dacă oamenii ar folosi-o.
- **Apoi:** două săptămâni acasă, cu 10 persoane. Câte zile măsoară, de fapt?
- **Înainte de prima persoană:** aprobarea comisiei de etică, consimțământ scris și o evaluare a impactului asupra datelor personale. Fără ele, probele se fac numai pe echipă.

### Ce spunem când suntem întrebați

- **„E dispozitiv medical?”** Nu. E un prototip de cercetare. După regula 11 din regulamentul european, un program care informează decizii de tratament intră de regulă cel puțin în clasa IIa [9] și cere un organism notificat. Obligațiile din AI Act pentru astfel de produse se aplică din 2 august 2028 [10].
- **„Cât de precis e?”** Pentru voce, cifrele sunt în [EVALUATION.md](../voice_server/EVALUATION.md). Pentru mănușă, încă nu știm: de aceea cerem studiul.
- **„Pune diagnosticul?”** Nu, și nu încercăm. Vechiul nostru model arăta 0,98 în laborator și 0,30 pe telefoane adevărate, așa că l-am scos. Comparăm omul cu el însuși.
- **„Cine vede datele?”** Pacientul și medicii cărora le-a dat codul. Regula e în baza de date și se verifică automat la fiecare schimbare de cod.

## Ce lăsăm deoparte, intenționat

Diagnostic, recomandări de doză, ascultare permanentă, filmări trimise pe server și orice procent pe care nu l-am măsurat noi.

## Surse

1. Hasegawa-Johnson și colab., 2024, [Speech Accessibility Project](https://doi.org/10.1044/2024_JSLHR-24-00122)
2. [sherpa_onnx](https://pub.dev/packages/sherpa_onnx), pub.dev
3. [BuzzASR Romanian](https://huggingface.co/BuzzASR/romanian): 9,84 % pe FLEURS, 11,36 % pe Common Voice 25
4. [Whisper small ajustat pentru română](https://huggingface.co/Artanis1551/whisper_romanian3/blob/main/README.md): rezultat raportat de autor, pe Common Voice 11
5. [Prețurile API Claude](https://platform.claude.com/docs/en/about-claude/pricing), valori din octombrie–noiembrie 2026; de verificat înainte de folosire
6. Islam și colab., 2023, [Using AI to measure Parkinson’s disease severity at home](https://doi.org/10.1038/s41746-023-00905-9)
7. Stocchi și colab., 2014, [studiul DEEP](https://pubmed.ncbi.nlm.nih.gov/24275586/)
8. Powers și colab., 2021, Science Translational Medicine; [rezumat](https://ajmc.com/view/apple-watch-effective-in-monitoring-symptoms-of-parkinson-disease)
9. [MDCG 2019-11 rev. 1](https://health.ec.europa.eu/latest-updates/update-mdcg-2019-11-rev1-qualification-and-classification-software-regulation-eu-2017745-and-2025-06-17_en), Comisia Europeană, iunie 2025
10. Regulamentul (UE) 2026/1744, [prezentare CMS](https://cms.law/en/gbr/publication/the-eu-s-digital-omnibus-streamlined-ai-act-compliance-rules-are-now-in-force)

Interpretările juridice de mai sus sunt orientative și trebuie confirmate de un specialist înainte de un studiu sau de o lansare.
