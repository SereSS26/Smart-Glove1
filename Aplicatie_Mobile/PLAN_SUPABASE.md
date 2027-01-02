# Plan: baza de date Supabase pentru aplicația Mănușa

> Plan din noiembrie 2026, păstrat pentru istoric. De atunci medicii sunt verificați înainte să vadă pacienți, exemplele merg fără cont, iar scriptul care crea conturi demonstrative pe server a fost scos. Starea de acum: [supabase/README.md](supabase/README.md).

## Stare (22 noiembrie 2026)
Codul e gata pentru toate cele 6 etape: `flutter analyze` nu are probleme, iar testele automate trec (cele 102 vechi și 13 noi). Proiectul Supabase `manusa` e creat și are schema. Mai rămân trei pași:

- [ ] **Tu, în Dashboard** ([proiectul manusa](https://supabase.com/dashboard/project/lalswqwzhxarjlcxkgpo)):
  1. Authentication › Sign In / Providers › Email: oprești **Confirm email** și salvezi.
  2. Authentication › Emails › **Reset password**: în șablon, înlocuiești linkul cu `Codul tău: {{ .Token }}` și salvezi.
- [ ] **Conturile demo** (după pasul 1):
  - `flutter test tool/seed_supabase_test.dart --dart-define-from-file=config/supabase.json`;
  - prima rulare se oprește la medic și afișează comanda SQL pentru rolul de medic; după ce rulezi comanda, pornești scriptul din nou.
- [ ] **Verificările pe server și pe telefon:**
  - `flutter test tool/rls_check_test.dart --dart-define-from-file=config/supabase.json`;
  - apoi bifele *Tu verifici* de la fiecare etapă.

**Diferențe față de plan:**
- Conturile demo se creează fără cheia secretă, prin înregistrarea obișnuită. Fiecare pacient fictiv își urcă datele cu propriul cont. Rolul de medic rămâne singurul pas făcut din SQL.
- Verificarea RLS prin SQL a fost refuzată la rulare. O face scriptul `tool/rls_check_test.dart`, cu conturile reale.
- Pornirea, cu sau fără server, se alege din Cursor: Run and Debug › „Mănușa (cu Supabase)” sau „Mănușa (fără server, conturi demo)” (`.vscode/launch.json`, local, nu e în git).


## Context
Aplicația are acum totul pe telefon: conturile sunt scrise în cod (`lib/auth/auth.dart`, `HardcodedAuth`), datele stau în SQLite (`lib/data/db/app_database.dart`), iar medicul vede o clinică demo (`lib/data/demo_clinic.dart`). Codul e deja pregătit pentru server: ecranele lucrează doar cu interfețele `AuthRepository` și `ClinicRepository`.

Cu Supabase vin conturile reale, crearea contului, „Ai uitat parola?”, legarea pacientului de medic printr-un cod și datele pacientului văzute de medic pe telefonul lui.

## Decizii
| Subiect | Decizie |
|---|---|
| Proiectul | Proiect nou **`manusa`**, regiunea eu-west-1, plan gratuit (organizația SereSS26). `app0-artur` și `app1-artur` rămân neatinse. |
| Sincronizarea | **Întâi pe telefon.** SQLite rămâne baza principală. Sesiunile, testele și medicamentele urcă în fundal când există internet și vin înapoi pe alt telefon, la intrarea în cont. Fără internet, aplicația merge la fel ca acum. |
| Eșantioanele | Pe server urcă **media pe minut**. Eșantioanele pe secundă rămân pe telefon. Calculele din `services/history_stats.dart` folosesc proporții, deci merg și pe minute. |
| Conturile demo | `pacient@manusa.ro` și `medic@manusa.ro` devin conturi reale, cu aceleași parole. Cei 4 pacienți fictivi devin și ei conturi, legate de medic. Butoanele „Conturi demo” rămân. |
| Fără server | Dacă aplicația pornește fără configurația Supabase (de exemplu în teste), folosește `HardcodedAuth` și `DemoClinic`, ca acum. |
| Rolul de medic | „Creează cont” face doar conturi de **pacient**. Conturile de medic le faci tu, din SQL sau din scriptul cu conturi demo, ca nimeni să nu se poată declara singur medic. |
| Legarea | Medicul scrie codul pacientului (de exemplu `K7P-3QX`, vizibil în Profilul pacientului). Pacientul vede „Medicul meu” și poate opri accesul oricând. |
| Ce nu urcă | reminderele, mișcările de stoc, întrebările pentru medic, contactul SOS, evenimentele din sesiuni și eșantioanele pe secundă. Rămân pe telefonul pe care au fost făcute. |

## Schema din Supabase
Toate tabelele au RLS pornit. Id-urile sunt `uuid`, generate pe telefon, ca o reîncercare să nu dubleze rânduri.

| Tabel | Coloane principale | Cine are acces |
|---|---|---|
| `profiles` | `id` (= `auth.users.id`), `role` (`patient`/`doctor`), `full_name`, `age`, `diagnosis`, `details`, `patient_code` (unic), `threshold` | proprietarul citește și schimbă doar numele, vârsta, diagnosticul și pragul; medicul își citește pacienții; pacientul își citește medicul |
| `care_links` | `doctor_id`, `patient_id`, `created_at` | amândoi văd legătura și o pot șterge; se creează doar prin funcția `link_patient(code)` |
| `sessions` | `id`, `user_id`, `started_at`, `ended_at`, `activity`, `kind`, `note`, `avg_freq`, `avg_index`, `max_index`, `alert_count`, `simulated` | pacientul are acces complet la ale lui; medicul legat doar citește |
| `minute_samples` | `session_id`, `user_id`, `minute`, `freq`, `rms`, `idx`, `idx_max`, `state`, `f1`–`f5`, `simulated` | la fel |
| `test_results` | `id`, `session_id`, `user_id`, `test`, `started_at`, `ended_at`, `value`, `metrics` (jsonb), `trace` (jsonb) | la fel |
| `medications` | `id`, `user_id`, `name`, `strength`, `form`, `dose`, `times` (jsonb), `stock`, `pack_size`, `warn_days`, `color`, `shape`, `note`, `active`, `created_at` | la fel |
| `intakes` | `med_id`, `user_id`, `scheduled_at`, `status`, `taken_at` | la fel |

- Un trigger pe `auth.users` creează profilul la înregistrare. Rolul e mereu `patient`, iar codul de pacient se generează din litere și cifre ușor de deosebit.
- Funcția `is_my_patient(uuid)` (`security definer`, `stable`) e folosită în regulile RLS ale tabelelor cu date, fără recursivitate. Regulile folosesc `(select auth.uid())`.
- Indexuri pe `(user_id, started_at)`, `(user_id, minute)`, `(user_id, scheduled_at)` și `care_links(patient_id)`.
- Migrările stau și în repo, în `Aplicatie_Mobile/supabase/migrations/*.sql`, ca să poată fi refăcute.

## Ce se schimbă în aplicație
**Configurația**
- `flutter pub add supabase_flutter uuid`.
- `config/supabase.json` conține adresa proiectului și cheia publică (publishable). Se poate pune în git: cheia publică e făcută să stea în aplicație, iar RLS protejează datele.
- Pornirea: `flutter run --dart-define-from-file=config/supabase.json`. Pun aceeași comandă în `.vscode/launch.json`, ca să meargă cu F5 din Cursor.
- `lib/core/backend.dart`: `Backend.enabled` e adevărat când există configurația. `main.dart` apelează `Supabase.initialize` doar atunci.

**Autentificarea** (`lib/auth/supabase_auth.dart`, nou)
- Implementează `AuthRepository`, cu `signInWithPassword`. Profilul se citește din `profiles` și se ține în `SharedPreferences`, ca `restore()` să meargă și fără internet.
- În interfață se adaugă `canRegister`, `signUp(...)`, `sendResetCode(email)` și `resetPassword(email, code, parolaNouă)`. `HardcodedAuth` întoarce `canRegister = false`, iar ecranul ascunde butoanele.
- Erorile apar ca mesaje în română: parolă greșită, fără internet, e-mail deja folosit, parolă prea scurtă.
- „Ține-mă minte” oprit: sesiunea se închide la pornirea următoare.
- Ecrane noi: `features/auth/register_screen.dart` (nume, vârstă, diagnostic opțional, e-mail, parolă) și `features/auth/reset_password_screen.dart`. Resetarea folosește un cod de 6 cifre primit pe e-mail, scris în aplicație, fără linkuri care trebuie să deschidă aplicația.

**Baza locală v3** (`data/db/app_database.dart`, migrare de la v2, cu test)
- `sessions`, `test_results`, `medications` și `intakes` primesc `remote_id TEXT` (uuid) și `dirty INTEGER DEFAULT 1`. Tabelul nou `sync_deletes(tbl, remote_id)` ține minte ce s-a șters local.
- `AppDatabase.localPatient` (`'p-ion'`) e înlocuit de id-ul contului autentificat. `sessions()`, `samplesBetween()` și `resultsOf()` filtrează după `user_id`, ca două conturi de pe același telefon să nu se amestece. `MedicationRepository` primește id-ul din `authProvider`, iar notificările (cu aplicația închisă) îl citesc din `SharedPreferences`.
- La prima intrare a unui pacient, rândurile vechi cu `'p-ion'` trec la contul lui, o singură dată.

**Sincronizarea** (`lib/data/sync/`, nou)
- `RemoteStore` e o interfață. `SupabaseRemoteStore` o implementează pentru server, iar `FakeRemoteStore` pentru teste, fără rețea.
- `SyncService.push()` urcă, în ordine:
  1. medicamentele și dozele;
  2. sesiunile încheiate, cu mediile pe minut calculate din eșantioane;
  3. rezultatele testelor;
  4. ștergerile.

  Urcarea se face cu `upsert`, în loturi de 500, apoi rândurile se marchează curate. Dacă pică, se reia data viitoare.
- `SyncService.pull()` aduce din cont ce lipsește pe telefon: prima dată tot, apoi ultimele 30 de zile. O sesiune adusă are aici doar mediile pe minut (`sessions.from_account`), iar în mediile zilei fiecare minut cântărește cât secundele lui.
- Lista de medicamente e la fel pe toate telefoanele contului: unul șters pe un telefon dispare și de pe celelalte. Pragul de alertă ține și el de cont. Ce s-a schimbat pe telefon și n-a urcat încă nu se înlocuiește niciodată.
- Pornește la deschiderea aplicației, la revenirea din fundal și cu „Sincronizează acum”. La 5 secunde după orice salvare doar urcă.
- În Setări › Cont apare starea: „Sincronizat acum 2 min” sau „3 sesiuni așteaptă internet”.

**Medicul** (`lib/data/supabase_clinic.dart`, nou)
- Implementează `ClinicRepository`. `patients()` citește profilurile legate prin `care_links`, iar `record()` citește sesiunile, mediile pe minut, tapping-ul, medicamentele și dozele. Ca în `localRecord()`, ia întâi datele reale, iar dacă nu sunt, pe cele simulate.
- Serverul dă cel mult 1.000 de rânduri pe cerere, așa că citirea se face pe pagini (`range`). Dacă 90 de zile se încarcă greu, se adaugă o funcție SQL care face mediile pe 5–15 minute.
- `clinicProvider` (`state/clinic_providers.dart`) alege `SupabaseClinic` când serverul e configurat.
- În `patients_screen.dart`, butonul „Adaugă pacient” cere codul pacientului și apelează `link_patient`. În Profilul pacientului apar „Medicul meu: …” și „Oprește accesul”.

**Conturile demo** (`tool/seed_supabase_test.dart`, nou)
- Se pornește cu `flutter test tool/seed_supabase_test.dart --dart-define-from-file=config/supabase.json`, la fel ca scriptul de capturi.
- Creează `pacient@manusa.ro` și `medic@manusa.ro` (rol `doctor`), plus cei 4 pacienți fictivi. Îi leagă pe toți de medic și urcă datele pacienților fictivi, generate cu aceeași logică din `DemoClinic`, făcută publică. Poate fi rulat de mai multe ori.
- Datele lui Ion vin de pe telefon: butonul existent „Adaugă date demo” → sincronizare.
- Pacienții fictivi au e-mailuri `@demo.manusa.ro` (de ex. `maria.ionescu@demo.manusa.ro`).

## Etape
La finalul fiecărei etape rulez `flutter analyze` și `flutter test`, iar tu primești mesajul de commit pentru branch-ul `artur`.

**Etapa 1 · Proiectul și schema** (eu, prin conectorul Supabase)
- [x] Creez proiectul `manusa` și aplic migrările: profiluri și trigger, `care_links` și `link_patient`, tabelele cu date, RLS, indexuri.
- [x] Rulez `get_advisors` (securitate și performanță) și repar până nu mai rămâne nicio eroare. Rămâne un singur avertisment, intenționat: `link_patient` e apelabilă de conturile autentificate (verifică singură că apelantul e medic).
- [ ] Verific RLS: medicul B nu vede nimic de la pacientul medicului A, iar un pacient nu-și poate schimba rolul. Se face cu `tool/rls_check_test.dart`, după conturile demo.
- [ ] **Tu, în Dashboard:**
  - Authentication › Sign In / Providers › Email: oprești „Confirm email”;
  - Authentication › Emails › Reset password: pui `{{ .Token }}` în șablon;

**Etapa 2 · Configurația și autentificarea**
- [x] Pachetele, `config/supabase.json`, `Backend`, `SupabaseAuth`, ecranele Creează cont și Ai uitat parola.
- *Tu verifici:* îți faci un cont nou de pacient și intri cu el. Parola greșită dă un mesaj clar. Fără internet, după repornire, rămâi autentificat.

**Etapa 3 · Baza locală v3**
- [x] Migrarea, filtrarea după cont, preluarea rândurilor `'p-ion'`, testul migrării.
- *Tu verifici:* istoricul tău de acum apare neschimbat după actualizare. Alt cont pe același telefon pornește gol.

**Etapa 4 · Sincronizarea**
- [x] `SyncService`, `RemoteStore`, declanșatoarele, starea din Setări.
- *Tu verifici:* faci o sesiune în modul avion, apoi pornești internetul. Sesiunea apare în Table Editor din Supabase, în `sessions` și `minute_samples`.

**Etapa 5 · Medicul pe server și legarea**
- [x] `SupabaseClinic`, „Adaugă pacient” cu cod, „Medicul meu” și „Oprește accesul”.
- *Tu verifici:* pe două telefoane (sau telefon + emulator), sesiunea pacientului apare la medic după sincronizare. Dacă pacientul oprește accesul, pacientul dispare de la medic.

**Etapa 6 · Conturile demo**
- [x] Scriptul de conturi demo (`tool/seed_supabase_test.dart`).
- [ ] Rulat o dată, după oprirea „Confirm email” (vezi Stare).
- *Tu verifici:* `medic@manusa.ro` vede 5 pacienți cu grafice pe 90 de zile, ca în clinica demo de acum.

## Verificare
- Teste noi, care rulează fără rețea:
  - migrarea v2 → v3;
  - `SyncService` cu `FakeRemoteStore`: urcă doar sesiunile încheiate, nu dublează nimic la reluare, trimite ștergerile, calculează corect mediile pe minut;
  - erorile din `SupabaseAuth`, traduse în română;
  - `SupabaseClinic` pe date false: alege datele reale înaintea celor simulate și citește pe pagini.
- Cele 102 teste de acum rulează fără configurație, deci cu `HardcodedAuth` și `DemoClinic`.
- RLS, verificat cu SQL prin conector: interogări cu `request.jwt.claims` setat pe doi medici și doi pacienți.
- Cap-coadă, în emulator: cont nou → sesiune Demo → apare în Supabase → medicul o vede după legarea cu cod.

## Riscuri
- **E-mailurile Supabase din planul gratuit** pleacă doar către adresele membrilor organizației și sunt puține pe oră. Pentru „Ai uitat parola?” la alți utilizatori e nevoie de un SMTP propriu (de exemplu Resend, gratuit), configurat în Dashboard.
- **Proiectul gratuit se oprește după 7 zile fără activitate**, ca `app0-artur` și `app1-artur`. Datele rămân pe telefon, iar proiectul se repornește din Dashboard. Înaintea unei prezentări, îl deschizi o dată.
- **Datele de sănătate:** în conturile demo nu se pun date reale. Cu pacienți reali ar fi nevoie de consimțământ GDPR, iar regiunea eu-west-1 (Irlanda) rămâne în UE.
- **Media pe minut** poate ascunde vârfuri scurte peste prag. Procentul „timp peste prag” poate fi la medic puțin mai mic decât la pacient. Dacă deranjează, se adaugă coloana „secunde peste prag” pe minut.
- **Mac cu Intel**: fără `flutter upgrade`, iar `flutter pub add` alege versiuni compatibile.
