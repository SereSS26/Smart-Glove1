# Smart Glove: scanarea medicamentelor și a rețetelor

Smart Glove poate citi un cod de pe cutie sau textul unei fotografii și poate pregăti detalii pentru verificare. Rezultatul este o propunere pe care utilizatorul o confirmă și o poate corecta. O cutie identifică un produs; nu stabilește doza pacientului, orele administrării sau stocul rămas.

## Coduri și catalog local

Aplicația citește QR, DataMatrix, EAN-13, EAN-8, UPC-A și Code 128. Identificatorul GTIN este verificat inclusiv prin cifra de control și normalizat la 14 cifre. Sunt recunoscute și formele GS1 cu identificatorul de aplicație `01`, inclusiv GS1 Digital Link. Linkurile QR nu sunt deschise automat pentru identificarea medicamentului.

Catalogul local include **opt produse**, nu întregul nomenclator din România sau produse din toate țările. Dacă un cod valid nu există în catalog, utilizatorul poate citi denumirea de pe etichetă ori poate completa manual. Un cod necunoscut nu primește o identitate ghicită.

Date incluse în această versiune, verificate în proiect la **5 decembrie 2026**:

| Produs / concentrație | Ambalaj | GTIN-14 | Sursa identității |
|---|---|---|---|
| Madopar 200 mg/50 mg | 30 comprimate | `07613326029247` | [Dr.Max România](https://www.drmax.ro/madopar-200-mg-50-mg-30-comprimate-roche) |
| Ropinirol KRKA 2 mg | 28 comprimate | `05690528192650` | [Dr.Max România](https://www.drmax.ro/ropinirol-2mg-ct-28cpr-cu-elib-prel) |
| Glepark 0,18 mg | 30 comprimate | `08595112672914` | [Dr.Max România](https://www.drmax.ro/glepark-0-18mg-30-comprimate-glenmark) |
| Azilect 1 mg | 30 comprimate | `05690528529029` | [Dr.Max România](https://www.drmax.ro/azilect-1mg-ct-30cpr-teva-pharma) |
| Pramipexol Zentiva 0,7 mg | 30 comprimate | `08594739716858` | [Dr.Max România](https://www.drmax.ro/pramipexol-0-7-mg-ct-30-cpr-film-zentiva) |
| Levodopa/Carbidopa/Entacapona Teva 150 mg/37,5 mg/200 mg | 100 comprimate | `05053058001395` | [Dr.Max România](https://www.drmax.ro/levodopa-carbidopa-entacapona-150-37-5-200mg-ct-100cpr) |
| Paracetamol Terapia 500 mg | 20 comprimate | `05944702204470` | [Dr.Max România](https://www.drmax.ro/paracetamol-500-mg-20-comprimate-terapia) |
| Ibuprofen Dr.Max 400 mg | 10 capsule moi | `08595566460372` | [Dr.Max România](https://www.drmax.ro/dr-max-ibuprofen-400mg-10-capsule-moi) |

Prezența în catalog servește identificării tehnice, fără recomandări de tratament. Compară denumirea, concentrația și forma cu ambalajul propriu, deoarece alte prezentări ale aceluiași nume pot avea alți identificatori.

Pentru prezentarea Madopar de mai sus, proiectul include și codul CIM `W58811002`, verificat în nomenclatorul ANMDMR din 2 decembrie 2026. [Fișierul-sursă ANMDMR](https://nomenclator.anm.ro/files/nomenclator.xlsx). Nomenclatorul complet nu este redistribuit în proiect: nu a fost identificată o licență explicită care să permită această redistribuire.

Catalogul păstrează numai câteva fapte scurte de identificare și linkurile-sursă. Nu include fotografii comerciale, descrieri, prospecte sau o copie a bazei Dr.Max și nu afirmă că acea bază are licență deschisă. Intrările sunt în [`medicine_catalog.dart`](../Aplicatie_Mobile/lib/data/medicine_catalog.dart).

## Fotografii și rețete

Pe Android și iOS, recunoașterea folosește modelele locale ML Kit pentru text latin și coduri. În browser, Tesseract.js citește textul cu modelele română și engleză, iar ZXing-WASM citește codurile. Workerul, modelele și WebAssembly se încarcă la prima utilizare din fișierele aceluiași site; nu sunt cerute pentru deschiderea obișnuită a aplicației.

Imaginea și textul OCR sunt procesate local în timpul recunoașterii. Workerul OCR este închis după operație. Datele pe care utilizatorul le confirmă și le salvează în cont urmează sincronizarea Supabase; această salvare este separată de recunoașterea imaginii.

Pentru o fotografie utilă, documentul sau eticheta trebuie să fie complet vizibile, drepte, bine luminate și fără umbre. Textul tipărit este mai potrivit decât scrisul de mână. **Citirea fiabilă a scrisului de mână nu este garantată.** Un rezultat incomplet sau neclar trebuie corectat, iar câmpurile propuse trebuie confirmate înainte de salvare.

## Limba interfeței nu traduce rețeta

Interfața oferă română, engleză, franceză, germană, chineză simplificată, japoneză, arabă și maghiară. Schimbarea limbii nu schimbă automat modelele OCR. În special, alegerea interfeței chineze, japoneze sau arabe nu adaugă recunoașterea acelor sisteme de scriere în configurația OCR curentă.

Denumirile medicamentelor, concentrațiile, identificatorii, notițele și textul original al rețetei rămân originale. Aplicația nu traduce o prescripție și nu decide ce tratament sau program trebuie urmat. Utilizatorul introduce ori verifică programul primit de la medic.

## Componente și atribuiri

| Componentă | Utilizare / versiune integrată | Licență sau termeni |
|---|---|---|
| Tesseract.js și Tesseract.js-core | OCR în browser, 7.0.0 | [Apache 2.0](https://github.com/naptha/tesseract.js/blob/master/LICENSE.md) |
| `tessdata_fast`, modelele `ron` și `eng` | Modele locale pentru browser; revizia și amprentele sunt fixate în manifestul vendor | [Apache 2.0](https://github.com/tesseract-ocr/tessdata_fast/blob/main/LICENSE) |
| ZXing-WASM | Citirea codurilor în browser, 3.1.8 | [MIT](https://github.com/Sec-ant/zxing-wasm/blob/main/LICENSE) |
| Pluginurile Flutter ML Kit text recognition și barcode scanning | Recunoaștere nativă, 1.0.3 | [Depozitul pluginurilor](https://github.com/flutter-ml/google_ml_kit_flutter) și [termenii Google ML Kit](https://developers.google.com/ml-kit/terms) |

Notificările de licență sunt păstrate alături de fișierele distribuite în [`web/scan/vendor/`](../Aplicatie_Mobile/web/scan/vendor/). Această secțiune descrie componentele integrate și nu acordă drepturi suplimentare asupra mărcilor, ambalajelor sau bazelor comerciale de date.

## Exemplu reproductibil

Salvează [imaginea demonstrativă](media/exemplu-scanare.png) și alege-o din galerie în fluxul de scanare a cutiei. Codul este GS1 Digital Link pentru intrarea Madopar din catalogul de mai sus. Este un exemplu de identificare, fără doză sau ore de administrare prestabilite.

Testele catalogului și ale parsării, precum și verificările pe imaginile de probă, se găsesc în `Aplicatie_Mobile/test/`. Pentru comportamentul complet pe un telefon rămân necesare camera, permisiunile și o probă cu ambalajul fizic.

La citirea unei fotografii prin OCR, câmpul de concentrație rămâne liber. Unele cifre de pe ambalaj pot fi confundate. Pacientul poate transcrie concentrația de pe original și corecta notița înainte de salvare. Un cod GTIN recunoscut poate completa concentrația din catalogul verificat.
