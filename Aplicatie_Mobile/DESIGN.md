# Aspectul aplicației

Regulile după care arată fiecare ecran. Culorile și mărimile stau în `lib/core/theme.dart`, așezarea pe ecrane late în `lib/core/responsive.dart`, piesele în `lib/ui/`. Planul vechi, din noiembrie 2026, e în [PLAN_INTERFATA.md](PLAN_INTERFATA.md).

## Ideea
Aplicația folosește limbajul aplicațiilor de sănătate de pe iPhone (iOS 27): fond gri deschis, cartonașe albe cu o lumină colorată în jur, un desen mare pe fiecare pagină, apoi **concluzia în cuvinte** și **cifrele**. Culoarea înseamnă mereu ceva. Tema implicită e cea deschisă.

Ce e al nostru și rămâne așa: sigla, mâna (în locul inimii), iconițele (Material Symbols), fontul (Inter, cu licență liberă) și toate textele. Nu folosim sigla, fonturile, simbolurile sau ilustrațiile Apple. Pe aplicația de iPhone, fontul e cel al telefonului, nu unul pus de noi în aplicație.

## Filele
| Filă | Ce are |
|---|---|
| **Rezumat** | sus, cartonașele mici (rămân pe loc la derulare); cel ales e alb și arată pagina lui: toate pe scurt, Tremor, Doze, Voce, Tapping |
| **Istoric** | perioada, media, graficul pe zile, cifre, observații, sesiuni |
| **Explorează** | căutare, „Notează rapid”, cifrele fixate și toate categoriile; cercul cu inițiale deschide Setările |

Lângă file stă butonul rotund al asistentului. Medicul are Pacienți, Rapoarte și Setări. Pe tabletă și pe telefonul culcat, filele trec în lateral.

## Culori
| Rol | Temă deschisă | Temă întunecată |
|---|---|---|
| Fond / cartonaș | `#F2F2F7` / `#FFFFFF` | `#000000` / `#1C1C1E` |
| Text / text secundar | `#000000` / `#6C6C70` | `#FFFFFF` / `#A8A8AE` |
| Acțiuni (butoane, legături) | `#0073E6`, legături `#0062C9` | la fel, legături `#5CB8FF` |
| Tremor | `#FF2D55` | `#FF375F` |
| Medicamente | `#00B6E0` | `#3CD3FE` |
| Voce, asistent | `#6155F5` | `#6D7CFF` |
| Degete, tapping | `#00BFCC` | `#00D2E0` |
| Spirală, mișcări involuntare | `#CB30E0` | `#DB34F2` |

Culorile pline sunt pentru iconițe și desene. Un text colorat folosește varianta lui mai închisă (`…Fg`), cu contrast de cel puțin 4,5 : 1 pe orice fond pe care stă; verifică `test/accessibility_ui_test.dart`.

**Treapta tremorului** are culorile ei: ușor verde, moderat portocaliu, puternic roșu. Stă mereu lângă cuvânt sau cifră, niciodată singură.

## Piese
| Piesă | Ce face |
|---|---|
| `HeroHand` | mâna mare: indicele stă în palmă, iar degetul mare și arătătorul se umplu cât sunt îndoite |
| `HeroRing`, `DayRing` | inelul unui rezultat fără mănușă; inelul zilei, cu câte un arc pentru fiecare doză |
| `TopicStrip` + `TopicChip`, `SummaryChip` | rândul de cartonașe mici de sus |
| `SummaryCard` + `CardFact` | un cartonaș din Rezumat: cifra în stânga, desenul în dreapta, lumină în culoarea categoriei |
| `ForYouRow` | un rând din „Pentru tine” |
| `PinnedCard`, `AppTile` + `TileGrid`, `CapsuleRow`, `SearchField` | piesele din Explorează |
| `Headline`, `AboutText` | concluzia cu explicația ei; ce înseamnă cifrele, la capătul paginii |
| `Metric` + `MetricGrid` | o cifră cu numele colorat, câte două pe rând |
| `CapsuleChart`, `MiniBars`, `IndexBarChart` | ultimele 30 de secunde sau ultimele teste; barele mici de pe cartonașe; zilele din Istoric, cu scara în dreapta |
| `ChartTouch` | orice grafic se atinge: linia urmează degetul, iar eticheta spune valoarea și ora |
| `AppPage` | pagina derulabilă: titlul mare se strânge în bara de sticlă de sus; trasă în jos, se reîncarcă |
| `RoundIconButton`, `GlassCapsuleButton` | butoanele albe, care plutesc, din capul paginii |
| `BottomAction` | butonul cel mai important, mereu la vedere, jos; pagina se pierde treptat pe sub el |
| `AppTabBar`, `AppSideMenu` | filele |
| `showAppSheet` + `AppSheet` | foaia de jos: titlu, buton rotund de închidere, cartonașe pe fond gri; merge până la marginea ecranului |
| `DialogButtons` | răspunsurile unei ferestre: două capsule la fel de late |
| `AppSegmented`, `AppSwitch`, `StepperField` | alegeri fără tastatură și fără cursoare |
| `SettingsGroup` + `NavRow` | rânduri grupate, cu iconiță colorată |

Cartonașele stau plate pe fond. Umbră au doar piesele care plutesc (`AppShadows`): butoanele din capul paginii, cartonașele mici de sus, bara de file.

## Derularea
Ca pe iPhone, pe orice telefon: pagina sare puțin la capete, linia subțire din dreapta se vede doar cât se mișcă, iar conținutul trece pe sub bara de sus și pe sub file. Ecranele vin din dreapta și se trag înapoi cu degetul.

## Reguli pentru o mână care tremură
- Țintele importante au cel puțin 56 px, chiar dacă desenul lor e mai mic.
- Nimic nu cere glisare, apăsare lungă sau două degete ca singură cale.
- Mâna, concluzia și butonul „Pornește o sesiune” se văd fără derulare pe un telefon obișnuit; la fel media și graficul din Istoric (`test/screens_render_test.dart`).
- „Oprește sesiunea” stă pe loc, jos, oricât s-ar derula.
- Textul merge până la 200 %, pe ecrane de la 320 px, în toate cele 8 limbi, inclusiv araba, de la dreapta la stânga.
- Animațiile se opresc cu „Reducere animații”, vibrația din Setări, iar sticla devine fond plin cu „Contrast mărit”.

## Pagini ușor de desenat
Mulți pacienți au telefoane vechi. Umbra și sticla costă cel mai mult, deci fiecare piesă are o singură umbră, iar sticlă au doar bara de sus și bara de file. Ce se schimbă la fiecare pachet al mănușii stă în piese mici: restul paginii nu se redesenează (`tool/performance_profile_test.dart`).

## Verificare
```
flutter test tool/screenshots_test.dart             # toate ecranele, în build/screenshots/
flutter test tool/accessibility_preview_test.dart   # contrast, ținte, etichete pentru cititorul de ecran
```
Limba, tema, lățimea și mărimea textului se aleg cu `--dart-define` (vezi începutul fișierului). Mărimea unui iPhone 18 Pro: `--dart-define=SIZE=402x874 --dart-define=INSETS=62x34`.
