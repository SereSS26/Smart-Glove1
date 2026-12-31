# Baza de date

Migrările din `migrations/` se aplică în ordine. Nu modifica una deja aplicată; adaugă alta.

## Aplicarea migrării `20261230000005`

**Pe proiectul live, toate cele cinci migrări sunt aplicate din 31 decembrie 2026.** Pașii de mai jos rămân pentru alt proiect sau ca model pentru următoarea migrare.

Migrarea aduce conturile de medic verificate, limitele la coduri greșite, jurnalul de acces, tabelul impacturilor simțite de mănușă și ștergerea contului. Nu șterge și nu schimbă date existente despre pacienți.

Pe planul gratuit, Supabase oprește proiectul după o săptămână aproape fără activitate. Cât e oprit, nimeni nu se poate autentifica. Deschide [proiectul](https://supabase.com/dashboard/project/lalswqwzhxarjlcxkgpo) și fă pașii în ordine:

1. **Copia de siguranță.** Dacă pagina spune că proiectul este oprit: **Download backups → Database backup**, apoi **Resume project** și așteaptă câteva minute. Dacă proiectul merge deja, rulează copia de mai jos.
2. **Verificarea.** În **SQL Editor**, rulează interogarea. Înainte de migrare trebuie să apară `true` și `false`; după migrare, `true` și `true`. Dacă apare `false` și `false`, lipsesc migrările din 12 decembrie: rulează întâi [`20261212000003`](migrations/20261212000003_security_hardening.sql), apoi [`20261212000004`](migrations/20261212000004_motor_states.sql).

   ```sql
   select to_regclass('public.motor_states') is not null as gata_de_actualizare,
          to_regclass('public.audit_events') is not null as deja_actualizata;
   ```

3. **Migrarea.** Copiază tot conținutul [fișierului](migrations/20261230000005_doctor_verification_and_privacy.sql) într-o interogare nouă și apasă **Run**. Supabase avertizează că interogarea conține operații distructive: înlocuiește câteva reguli și funcții vechi. Alege **Run query**. Dacă apare o eroare, nu s-a schimbat nimic.
4. **Aplicația nouă.** Public-o imediat. Aplicația veche nu mai poate lega pacienți și nu mai vede lista medicilor sau a pacienților.

Conturile de medic existente rămân medici. Pacienții rămân legați de medicii lor și își păstrează codul.

Nu folosi `supabase db push` pe proiectul live: primele migrări au fost aplicate prin conectorul Supabase, deci comanda ar putea încerca să le aplice din nou.

### Copia de siguranță, când proiectul merge deja

Planul gratuit nu face copii automate, iar `supabase db dump` fără alte opțiuni salvează doar structura, nu și datele. Copia de mai jos stă în aceeași bază, într-un loc la care aplicația nu are acces. Te apără de o greșeală, nu și de pierderea proiectului.

```sql
create schema copie_veche;
do $$
declare t record;
begin
  for t in select schemaname s, tablename n from pg_tables
    where schemaname = 'public' or (schemaname = 'auth' and tablename in ('users', 'identities'))
  loop
    execute format('create table copie_veche.%I as table %I.%I', t.s || '_' || t.n, t.s, t.n);
  end loop;
end $$;
select (select count(*) from copie_veche.auth_users) as conturi, (select count(*) from copie_veche.public_sessions) as sesiuni;
```

Pe proiectul live există o astfel de copie, făcută chiar înainte de migrare. După ce ai verificat că totul merge, șterge-o, pentru că păstrează și datele conturilor șterse între timp: `drop schema copie_veche cascade;`

## Conturile vechi de demonstrație

Conturile `pacient@manusa.ro`, `medic@manusa.ro` și `@demo.manusa.ro` au fost șterse din proiectul live pe 31 decembrie 2026, pentru că parolele lor erau publice în depozit. Aplicația nu mai are nevoie de ele: exemplele rulează pe telefon. Comenzile rămân pentru alt proiect; ștergerea este definitivă și ia cu ea toate datele conturilor.

Întâi vezi toate conturile:

```sql
select email, created_at::date as creat, last_sign_in_at::date as ultima_intrare from auth.users order by created_at;
```

Apoi le ștergi pe cele vechi. Rezultatul arată ce s-a șters:

```sql
delete from auth.users
where email in ('pacient@manusa.ro', 'medic@manusa.ro') or email like '%@demo.manusa.ro'
returning email;
```

Dacă vrei să păstrezi datele unui cont, schimbă-i parola și închide sesiunile deschise cu cea veche:

```sql
delete from auth.sessions where user_id = (select id from auth.users where email = 'pacient@manusa.ro');
update auth.users set encrypted_password = extensions.crypt('PAROLA_NOUĂ', extensions.gen_salt('bf'))
where email = 'pacient@manusa.ro' returning email;
```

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
