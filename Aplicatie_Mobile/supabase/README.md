# Baza de date

Migrările din `migrations/` se aplică în ordine. Nu modifica una deja aplicată; adaugă alta.

## Aplicarea migrării `20261230000005`

Migrarea aduce conturile de medic verificate, limitele la coduri greșite, jurnalul de acces, tabelul impacturilor simțite de mănușă și ștergerea contului. Nu șterge și nu schimbă date existente despre pacienți.

1. Fă o copie de siguranță din Dashboard (Database › Backups) sau cu `supabase db dump`.
2. Aplică migrarea cu `supabase db push` ori lipește fișierul în **SQL Editor** și rulează-l o singură dată. Totul rulează ca `postgres`.
3. Publică imediat aplicația nouă. Aplicația veche nu mai poate lega pacienți și nu mai vede lista medicilor sau a pacienților.

Conturile de medic existente rămân medici. Pacienții rămân legați de medicii lor și își păstrează codul.

## Conturi de personal medical

La „Creează cont”, personalul medical primește un cont fără drepturi (`pending_doctor`). Contul devine de medic numai pe una dintre căile de mai jos. Rulează comenzile în **SQL Editor**.

| Ce vrei să faci | Comanda |
|---|---|
| Creezi o invitație de unică folosință | `select private.create_doctor_invite('Prezentare SCM UPT', interval '2 days');` |
| Vezi cererile în așteptare | `select * from private.pending_doctors;` |
| Aprobi o cerere | `select private.approve_doctor('medic@exemplu.ro');` |
| Respingi o cerere | `select private.reject_doctor('medic@exemplu.ro', 'Seria legitimației nu se potrivește.');` |
| Retragi accesul unui medic | `select private.revoke_doctor('medic@exemplu.ro', 'Nu mai lucrează în clinică.');` |
| Anulezi o invitație nefolosită | `update private.doctor_invites set revoked_at = now() where label = 'Prezentare SCM UPT' and used_at is null;` |

Codul invitației apare o singură dată, când îl creezi. Baza păstrează doar amprenta lui SHA-256. Verifică identitatea și dreptul de practică înainte de aprobare: aplicația nu le poate verifica singură.

La retragere, medicul pierde imediat toți pacienții, iar codurile lor se schimbă.

## Limitele la coduri greșite

| Acțiune | Limită |
|---|---|
| Medicul scrie codul unui pacient | 5 greșeli în 15 minute, 30 pe zi; 100 în 15 minute pentru toți medicii la un loc |
| Personalul medical scrie o invitație | 5 greșeli în 15 minute, 20 pe zi |

## Teste

`tests/database/roles_and_privacy_test.sql` verifică ce vede și ce poate schimba fiecare tip de cont. Rulează-l pe o bază locală, niciodată pe proiectul live:

```sh
cd Aplicatie_Mobile
supabase start
supabase test db
```

`tool/rls_check_test.dart` face aceeași dovadă prin codul aplicației: conturi noi, un medic neverificat, unul verificat, coduri, retragerea accesului, ștergerea contului. Comanda completă e la începutul fișierului și merge tot numai pe baza locală.
