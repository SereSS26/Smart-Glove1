# Ce urmează: propuneri pentru concurs

Asistentul vocal, curba dozei și pagina de dinaintea consultației au fost primele propuneri și sunt construite, din versiunea 0.6. Restul documentului sunt propuneri, puse în ordinea în care merită făcute. Ce există deja este descris în [README](../README.md).

## Pe scurt

| Când | Propunerea | Impact | Efort | Pe ce se sprijină |
|---|---|---|---|---|
| **Construite** | [Asistentul vocal](ASISTENT.md), cu un buton și comenzi în opt limbi | Foarte mare | făcut; mai rămâne proba cu oameni | citirea rețetei, vocea care ghidează testele |
| | [Curba dozei](#efectul-dozei): cum se schimbă tremorul în orele de după medicament | Mare | făcut | mediile pe minut și dozele bifate |
| | [Pagina de dinaintea consultației](#pagina-de-dinaintea-consultației), din reguli | Mare | făcut | raportul PDF și raportul automat |
| **Înainte de concurs** | [Studiu mic](#5-validarea) cu un neurolog | Foarte mare | 3–4 săptămâni, mai ales aprobări | mănușa de acum |
| | [Proba asistentului](ASISTENT.md#foaia-de-probă-cu-oameni): 30 de fraze, 10 persoane | Mare | o zi | foaia de probă |
| **1–3 luni** | [Asistent care înțelege fraze libere](#1-asistentul-vocal-mai-departe), în opt limbi | Mare | 3–4 săptămâni | serverul vocal, cu cont și acord |
| | [Tapping pe cameră](#2-camera), la ambele mâini | Mare | 3–4 săptămâni | mănușa, ca etalon |
| | [Avertizări explicate](#avertizări-explicate) pentru medic | Mare | 2–3 săptămâni | motivele din lista pacienților |
| **3–12 luni** | Mers, blocaje la mers, expresia feței | De cercetat | luni, cu date noi | un partener clinic |
| | Certificare ca dispozitiv medical | Necesar pentru clinici | peste un an | studiul de mai sus |

Dacă timpul ajunge pentru un singur lucru, acela este studiul mic: un grafic cu scorul neurologului lângă indicele mănușii convinge mai mult decât orice funcție nouă.

## 1. Asistentul vocal, mai departe

Un ecran cere mișcări fine, exact ce pierde un om cu tremor. Vocea ocolește problema, dar nu e o soluție gata făcută: boala schimbă și vocea. Într-un studiu american, un sistem care greșea 3,4 % din cuvinte la vorbitori obișnuiți greșea 36,3 % la persoane cu Parkinson și tot 23,7 % după ce a fost antrenat pe vocile lor [1]. De aceea asistentul are o listă scurtă de comenzi, repetă ce a înțeles și nu salvează nimic periculos fără confirmare. [Ce înțelege și ce refuză](ASISTENT.md)

**Vocea devine text cu dictarea telefonului.** Am vrut un model care rulează pe telefon, fără internet, cu `sherpa_onnx` [2]. Cele trei modele încercate nu au trecut pragul de 90 % pe comenzi. [Cifrele](ASISTENT.md#de-ce-dictarea-telefonului-și-nu-un-model-fără-internet) Pentru română, un model mare ajustat greșește cam 10–11 % din cuvinte [3], iar unul mic a raportat 42 % [4]. Când apare unul mic și bun, se înlocuiește doar partea de ascultare; regulile rămân.

**Numele medicamentelor (câteva ore).** Dictarea poate primi dinainte o listă de nume, ca să scrie „Madopar” și nu „mado par”. Pachetul pe care îl folosim o trimite telefonului abia din versiunea 7.6, acum în beta. Se trimite numai lista generală de nume, niciodată medicamentele omului.

**Fraze libere (1–3 luni).** Doar ce nu înțeleg regulile ajunge la un model de limbaj mic, care primește propoziția și lista acțiunilor permise, fără nume, cont sau istoric. Răspunde numai în formatul cerut (acțiune, medicament, cantitate, ore). Orice alt răspuns se aruncă. Confirmările rămân aceleași. O comandă trimisă la un model mic (de exemplu Claude Haiku 5.5, la 0,10 $ intrare și 0,50 $ ieșire pe un milion de tokeni [5]) ar costa aproximativ 0,0002 $, pentru 1.500 de tokeni trimiși și 150 primiți. La 20 de comenzi pe zi, asta înseamnă în jur de 0,14 $ pe lună pentru un pacient.

**De ce convinge.** Juriul poate încerca pe loc: cineva spune „Am luat doza”, iar bifa apare pe telefonul medicului. Partea care ne deosebește este cea despre greșeli. Mulți arată un asistent care înțelege; puțini arată ce face când nu înțelege.

## 2. Camera

**Tapping pe cameră (1–3 luni).** Telefonul urmărește degetele cu MediaPipe și măsoară viteza, ritmul, pauzele și cât scade deschiderea de la o atingere la alta. Metoda are sprijin: pe înregistrări făcute mai ales acasă de 250 de persoane, un model a greșit în medie cu 0,58 puncte pe scara 0–4, față de 0,53 la neurologi și 0,83 la alți doi evaluatori certificați [6].

- **Avantajul nostru:** mănușa măsoară aceleași două degete, deci poate verifica precizia camerei. Apoi camera măsoară și mâna fără mănușă, iar medicul vede diferența dintre mâini.
- Filmarea se prelucrează pe telefon și nu se salvează. Rămân doar numerele.

**Rețetă și cutie (1–3 luni).** Un cod GS1 și textul de pe cutie trebuie să spună același lucru; dacă nu, aplicația întreabă. Catalogul de opt produse crește din nomenclatorul ANMDMR, după ce verificăm condițiile de folosire. Avertizările despre combinații vin din prospectul oficial, citat, nu dintr-un model.

**Mers, blocaje la mers, expresia feței (cercetare).** Cer filmări etichetate de neurologi și un acord separat. Nu le promitem la concurs.

## 3. Toate semnalele la un loc

### Efectul dozei

Când efectul medicamentului scade înainte de doza următoare, simptomele revin. Fenomenul scapă ușor la consultație: într-un studiu cu 617 pacienți, neurologii l-au găsit la 56,9 %, iar un chestionar completat de pacienți la 67,3 %. La cei cu boala sub doi ani și jumătate, 21,8 % față de 41,8 % [7].

Aplicația arată acum un grafic cu tremorul mediu la fiecare oră de după doză, din ultimele 14 zile, și o propoziție: „În 11 din 12 zile, indicele crește din nou la cam 4 ore după doză.” Pacientul o vede în Istoric, medicul în fișa pacientului, iar amândoi în raportul PDF. Medicul interpretează; aplicația nu propune schimbarea dozei.

Propoziția apare numai dacă indicele urcă cu cel puțin 8 puncte și cu un sfert față de minimul de după doză, rămâne sus și face asta în cel puțin jumătate din zile, din minimum cinci. Ora vine din media tuturor dozelor și se spune numai dacă s-a măsurat și chiar înainte de ea; altfel, aplicația cere măsurători la mai multe ore. Regula e verificată pe pacienți simulați ([testul](../Aplicatie_Mobile/test/dose_curve_test.dart)): când nu există niciun efect, inventează unul în cel mult 2 % din cazuri; când există, spune ora corectă în cel puțin 95 %, chiar dacă mănușa a fost purtată doar la jumătate dintre ore. Pe pacienți adevărați nu a fost încă verificată. Graficul nu separă efectul dozei de ora zilei, iar aplicația spune asta sub el.

### Pagina de dinaintea consultației

O pagină cu ce s-a schimbat de la vizita trecută, dozele sărite, curba dozei, episoadele și întrebările notate de pacient. E construită din reguli, ca raportul: Istoric → **Consultația**.

Mai târziu, un model de limbaj poate scrie propozițiile, cu trei condiții: fiecare propoziție are legătură spre măsurătoarea din care vine, programul compară fiecare număr cu baza de date și respinge textul care nu se potrivește, iar pagina spune că e scrisă automat.

### Avertizări explicate

- **Înrăutățire rapidă:** trei zile la rând peste nivelul obișnuit al persoanei, nu peste un prag general. Cardul spune ce a contribuit: „tremor +18, voce +4, 3 doze sărite”.
- **Cădere:** mănușa simte deja impactul. Confirmarea cu accelerometrul telefonului ar scădea alarmele false.
- **Un model învățat** (cu contribuția fiecărui semnal, de tip SHAP) înlocuiește regulile numai dacă e mai bun decât ele la pacienți pe care nu i-a văzut. Aceeași regulă a scos deja din aplicație vechiul model de voce.

Că direcția e realistă o arată ceasurile: un sistem pe Apple Watch a urmărit tremorul de repaus și mișcările involuntare și a prins schimbările după tratament la 94 % dintre participanți [8].

## 4. Demonstrația de 3 minute

Scenariul, pregătirea și planul de rezervă sunt în [SCMUPT_DEMO.md](SCMUPT_DEMO.md). Merită adăugat, oricum:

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
