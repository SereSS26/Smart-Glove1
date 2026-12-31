# Aspectul aplicației

Regulile după care arată fiecare ecran. Culorile și mărimile stau în `lib/core/theme.dart`, așezarea pe ecrane late în `lib/core/responsive.dart`, piesele în `lib/ui/`. Planul vechi, din noiembrie 2026, e în [PLAN_INTERFATA.md](PLAN_INTERFATA.md).

## Ideea
Un ecran spune un singur lucru, în ordinea asta: **desenul mare**, **concluzia în cuvinte**, **cifrele**. Fondul e neutru, cartonașele sunt albe, iar culoarea înseamnă mereu ceva. Desenul aplicației e mâna: indicele de tremor stă în palmă, iar degetul mare și arătătorul se umplu cât sunt îndoite.

Aspectul e inspirat din aplicațiile de sănătate de pe iPhone, dar sigla, mâna, textele și așezarea sunt ale noastre. Nu folosim fonturi, simboluri sau imagini Apple.

## Culori
| Rol | Temă deschisă | Temă întunecată |
|---|---|---|
| Fond / cartonaș | `#F2F2F7` / `#FFFFFF` | `#000000` / `#1C1C1E` |
| Text / text secundar | `#1C1C1E` / `#5A5A60` | `#FFFFFF` / `#AEAEB2` |
| Acțiuni (butoane, legături) | `#0071E3` → `#005EC4`, legături `#0055B3` | la fel, legături `#64B5FF` |
| Tremor | `#FF2D55` | `#FF375F` |
| Degete, tapping | `#00A0B0` | `#40CBE0` |
| Voce, asistent | `#5856D6` | `#7D7AFF` |
| Spirală, mișcări involuntare | `#AF52DE` | `#BF5AF2` |

**Treapta tremorului** are culorile ei: ușor verde, moderat portocaliu, puternic roșu. Stă mereu lângă cuvânt sau cifră, niciodată singură. Textul are contrast de cel puțin 4,5 : 1 pe orice fond pe care stă, verificat de `test/accessibility_ui_test.dart`.

## Piese
| Piesă | Ce face |
|---|---|
| `HeroHand` | mâna mare, cu indicele în palmă |
| `HeroRing`, `DayRing` | inelul unui rezultat fără mănușă; inelul zilei, cu câte un arc pentru fiecare doză |
| `Headline` | concluzia și explicația ei |
| `Metric` + `MetricGrid` | o cifră cu numele colorat, câte două pe rând |
| `TopicStrip` + `TopicChip` | cartonașele mici de sus, care se trag cu degetul |
| `AppPage` | pagina derulabilă: titlul mare se strânge în bara de sticlă de sus |
| `AppTabBar`, `AppSideMenu` | filele: capsulă care plutește pe telefon, meniu lateral pe tabletă și pe telefonul culcat |
| `ChartTouch` | orice grafic se atinge: linia urmează degetul, iar eticheta spune valoarea și ora |
| `AppSegmented`, `AppSwitch`, `StepperField` | alegeri fără tastatură și fără cursoare |
| `SettingsGroup` + `NavRow` | rânduri grupate, cu iconiță colorată |

## Reguli pentru o mână care tremură
- Țintele importante au cel puțin 56 px, butonul principal 64.
- Nimic nu cere glisare, apăsare lungă sau două degete ca singură cale.
- Live și Istoric încap pe un ecran obișnuit, fără derulare (`test/screens_render_test.dart`).
- Textul merge până la 200 %, pe ecrane de la 320 px, în toate cele 8 limbi, inclusiv araba, de la dreapta la stânga.
- Animațiile se opresc cu „Reducere animații”, vibrația din Setări, iar sticla devine fond plin cu „Contrast mărit”.

## Pagini ușor de desenat
Mulți pacienți au telefoane vechi. Umbra și sticla costă cel mai mult, deci fiecare piesă are o singură umbră (`AppShadows`), iar sticlă au doar bara de sus și bara de file.

## Verificare
```
flutter test tool/screenshots_test.dart             # toate ecranele, în build/screenshots/
flutter test tool/accessibility_preview_test.dart   # contrast, ținte, etichete pentru cititorul de ecran
```
Limba, tema, lățimea și mărimea textului se aleg cu `--dart-define` (vezi începutul fișierului).
