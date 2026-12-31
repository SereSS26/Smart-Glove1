# Cât de bun este testul vocal

Toate cifrele de mai jos, în afară de cele despre modelul vechi și despre telefon, se refac cu `python train.py` și sunt salvate în `artifacts/model_meta.json`.

## Pe scurt

- **Indicele 0–100** spune cât tremură un „Aaaa” ținut, față de voci sănătoase înregistrate cu telefonul. Este făcut pentru a compara o persoană cu ea însăși, de la o săptămână la alta.
- **Nu este un test de Parkinson.** Pe apeluri telefonice reale, la oameni de cel puțin 50 de ani, indicele nu separă persoanele cu Parkinson de cele sănătoase (AUC 0,53; 0,50 înseamnă ghicit).
- **Modelul de cercetare a fost antrenat, testat și respins.** Nu a trecut testul pe telefoane reale, așa că serverul nu îl folosește și spune asta în răspuns (`research.available = false`).

## Ce era greșit la modelul vechi

Modelul din versiunea anterioară raporta un AUC de 0,98 în validarea încrucișată. L-am rulat pe înregistrări făcute cu telefoane reale, pe care nu le văzuse niciodată:

| Test | Rezultat |
| --- | --- |
| 81 de apeluri telefonice (41 sănătoși, 40 cu Parkinson) | AUC 0,30: mai prost decât la întâmplare |
| Persoane sănătoase la telefon primite cu „probabilitate Parkinson” de cel puțin 50 % | 76 % |
| 57 de voci sănătoase înregistrate cu telefonul, încadrate „Moderat” sau „Sever” | 53 din 57 |

**Cauza:** în setul de antrenare (vocale italiene), persoanele sănătoase au fost înregistrate mai încet și în alte condiții decât cele cu Parkinson. Modelul a învățat înregistrarea, nu boala. Dovada este primul rând din tabelul următor: un model care primește *doar* nivelul sunetului, zgomotul camerei și coloritul microfonului, deci nimic despre sănătate, separă grupurile italiene aproape perfect (0,97), dar pe telefoane reale nu mai valorează nimic (0,42).

## Ce am încercat

Fiecare persoană este ori la antrenare, ori la test, niciodată în ambele. „Ca la telefon” înseamnă aceleași voci trecute printr-un telefon și o cameră simulate. „Apeluri reale” este un set separat, nefolosit la antrenare sau la reglaje. În paranteză este intervalul de 95 %.

| Ce primește modelul (regresie logistică) | Persoane noi, același set | Persoane noi, ca la telefon | Apeluri reale | Apeluri reale, 50+ ani | Voci sănătoase alarmate |
| --- | --- | --- | --- | --- | --- |
| doar condițiile de înregistrare | 0,97 (0,92–1,00) | 0,94 (0,87–0,99) | 0,42 (0,29–0,55) | 0,52 (0,35–0,68) | 100 % |
| tremor | 0,81 (0,67–0,93) | 0,79 (0,64–0,93) | 0,50 (0,37–0,63) | 0,47 (0,31–0,65) | 100 % |
| jitter, shimmer, HNR, CPPS | 0,96 (0,90–1,00) | 0,77 (0,61–0,90) | 0,36 (0,24–0,49) | 0,37 (0,21–0,54) | 89 % |
| MFCC | 0,85 (0,70–0,97) | 0,92 (0,81–1,00) | 0,31 (0,20–0,43) | 0,29 (0,15–0,44) | 96 % |
| tremor + clinice | 0,92 (0,84–0,98) | 0,76 (0,60–0,90) | 0,41 (0,28–0,54) | 0,40 (0,23–0,58) | 100 % |
| tremor + clinice + MFCC | 0,88 (0,76–0,98) | 0,91 (0,79–0,99) | 0,32 (0,20–0,45) | 0,29 (0,15–0,45) | 96 % |

Cu Extra Trees în loc de regresie logistică, concluzia este aceeași; toate valorile sunt în `model_meta.json`.

**Regula de lansare**, scrisă înainte de rezultat: modelul poate fi folosit doar dacă, pe apeluri reale de la oameni de 50+ ani, limita de jos a AUC trece de 0,60 și cel mult 20 % dintre vocile sănătoase sunt alarmate. Niciuna dintre variante nu trece.

## Cum se calculează indicele

Intră doar măsurile care rămân aceleași când vocea trece printr-un telefon:

1. **Tremorul tonului**: cât oscilează înălțimea vocii între 3 și 8 Hz.
2. **Tremorul intensității**: același lucru pentru tăria vocii.
3. **Stabilitatea**: cât de imprevizibil variază tonul (PPE).

`indice = 0,5 × tremorul mai puternic + 0,3 × celălalt + 0,2 × stabilitatea`, fiecare pe o scară în care 10 este o voce sănătoasă obișnuită, iar 30 este marginea a 95 % dintre ele. Până la 30 este „obișnuit”, 31–50 „crescut”, peste 50 „ridicat”.

Jitter, shimmer, HNR și CPPS se raportează pentru medic, dar nu intră în indice: un telefon într-o cameră normală dublează jitterul și shimmerul unei voci perfect sănătoase.

| Cine | Persoane | Mediana | 95 % sunt sub | Peste 30 |
| --- | --- | --- | --- | --- |
| Voci sănătoase, înregistrate cu telefonul | 56 | 10 | 21 | 4 % |
| Persoane sănătoase, apel telefonic | 41 | 16 | 39 | 7 % |
| Persoane cu Parkinson, apel telefonic | 35 | 23 | 38 | 14 % |

- **Repetabilitate:** două înregistrări la rând ale aceleiași persoane diferă, de obicei, cu 4 puncte (239 de perechi; ICC 0,64). Serverul trimite `noticeable_change`, diferența sub care o schimbare poate fi doar întâmplare; 95 % dintre perechi se încadrează în ea.
- **Același glas la telefon:** simularea unui telefon și a unei camere mută indicele cu 1 punct (mediana), rareori cu mai mult de 15.

## Estimarea făcută pe telefon

Fără server, telefonul calculează singur aceleași trei măsuri, cu aceleași limite. Pe cele 1.077 de înregistrări acceptate de ambele variante, indicele a diferit cu cel mult 1 punct. Comparația a rulat pe calculator, cu codul din aplicație.

Telefonul nu calculează jitter, shimmer și CPPS. Fără verificarea prin CPPS, acceptă mai multe înregistrări zgomotoase: 49 dintre cele 495 de vocale trecute prin camera simulată au fost refuzate de server, dar nu și de telefon.

## Ce înregistrări refuză

| Sunet | Acceptate |
| --- | --- |
| vorbire, 336 de fișiere | 1 |
| tuse, respirație, râs, ploaie, motor, alarmă, aspirator, mașină de spălat, 320 de clipuri | 0 |
| plâns de bebeluș, 40 de clipuri | 1 |
| sirene, 40 de clipuri | 14 (sunt chiar un ton ținut) |
| vocale ținute, 495 de înregistrări | 483 |

## Limite

- Seturile sunt mici, iar vocile sunt în italiană și engleză. Indicele nu a fost verificat pe pacienți din România și nici pe pacienți urmăriți în timp.
- La apeluri, 5 dintre cele 40 de persoane cu Parkinson au fost refuzate (sunet distorsionat sau voce întreruptă) și niciuna dintre cele 41 sănătoase. O voce foarte instabilă poate deci să nu primească deloc un indice.
- Tremorul vocii are multe cauze: vârstă, oboseală, tremor esențial, medicamente.

## Seturile de date

| Set | Folosit pentru | Licență |
| --- | --- | --- |
| Italian Parkinson's Voice and Speech (Dimauro, Girardi, 2019), 46 de persoane | antrenare, reglaje | CC BY 4.0 |
| Iyer și alții, 2023, figshare 23849127, 81 de apeluri | doar test | fișierele nu au o licență declarată: nu le redistribuim |
| VOICED (Cesari și alții, 2018, PhysioNet), 57 de voci sănătoase | ancorarea scării, test | ODC-By 1.0 |
| ESC-50 (Piczak, 2015), 400 de clipuri | verificarea refuzurilor | CC BY-NC 3.0 |
