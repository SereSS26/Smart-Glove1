-- Cine ce vede și ce poate schimba, verificat pe o bază locală goală (nu pe proiectul live):
--   supabase start && supabase test db
-- Totul rulează într-o tranzacție anulată la final.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(96);

-- Persoanele din test: a, b = pacienți; d, e = medici; n = medic neverificat.
create temp table who (k text primary key, id uuid not null);
insert into who values
  ('a', '00000000-0000-4000-8000-0000000000a1'), ('b', '00000000-0000-4000-8000-0000000000b1'),
  ('d', '00000000-0000-4000-8000-0000000000d1'), ('e', '00000000-0000-4000-8000-0000000000e1'),
  ('n', '00000000-0000-4000-8000-0000000000f1');
grant select on who to public;

create function pg_temp.login(k text, signed_in timestamptz default now()) returns void language sql as $$
  select set_config('role', 'authenticated', true), set_config('request.jwt.claims', json_build_object(
    'sub', (select id from who where who.k = login.k), 'role', 'authenticated',
    'amr', json_build_array(json_build_object('method', 'password', 'timestamp', extract(epoch from signed_in)::bigint))
  )::text, true)
$$;
create function pg_temp.logout() returns void language sql as $$
  select set_config('role', 'postgres', true), set_config('request.jwt.claims', '', true)
$$;
-- Câte rânduri vede contul curent din datele unei persoane.
create function pg_temp.rows_of(target uuid) returns int language plpgsql as $$
declare t text; n int; total int := 0;
begin
  foreach t in array array['sessions', 'minute_samples', 'test_results', 'medications', 'intakes', 'motor_states', 'safety_events'] loop
    execute format('select count(*) from public.%I where user_id = $1', t) into n using target;
    total := total + n;
  end loop;
  return total + (select count(*) from public.profiles where id = target);
end $$;
grant execute on all functions in schema pg_temp to public;

-- Conturile. `role: doctor` trimis de client nu are niciun efect.
insert into auth.users (id, email, raw_user_meta_data) values
  ((select id from who where k = 'a'), 'ana@test.local', '{"full_name": " Ana A. ", "age": "71", "diagnosis": "Parkinson", "role": "doctor"}'),
  ((select id from who where k = 'b'), 'bogdan@test.local', '{"full_name": "Bogdan B.", "age": "abc"}'),
  ((select id from who where k = 'd'), 'dan@test.local', '{"full_name": "Dr. Dan D.", "account_type": "medical_staff", "age": "40"}'),
  ((select id from who where k = 'e'), 'ema@test.local', '{"full_name": "Dr. Ema E.", "account_type": "medical_staff"}'),
  ((select id from who where k = 'n'), 'nou@test.local', '{"full_name": "Dr. Nou N.", "account_type": "medical_staff", "role": "doctor"}');

-- ---------------------------------------------------------------- 1. toate tabelele, nu doar cele de azi
select is_empty($$
  select c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and not c.relrowsecurity
$$, 'toate tabelele publice au RLS pornit');
select is_empty($$
  select c.relname, p.priv from pg_class c cross join unnest(array['select', 'insert', 'update', 'delete', 'truncate', 'references', 'trigger']) p (priv)
  where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'm') and has_table_privilege('anon', c.oid, p.priv)
$$, 'anon nu are niciun drept pe tabele');
select is_empty($$
  select p.proname from pg_proc p where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
    and p.proname not like 'pg\_%' and p.prosecdef and has_function_privilege('anon', p.oid, 'execute')
$$, 'anon nu poate apela funcții cu drepturi ridicate');
select is_empty($$
  select p.proname from pg_proc p where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
    and p.prosecdef and not coalesce(p.proconfig::text like '%search_path=%', false)
$$, 'funcțiile cu drepturi ridicate au search_path fix');
select set_eq($$
  select p.proname::text from pg_proc p where p.pronamespace = 'private'::regnamespace and has_function_privilege('authenticated', p.oid, 'execute')
$$, array['my_patients'], 'din schema private, conturile pot apela doar lista propriilor pacienți');
select is_empty($$
  select c.relname from pg_class c where c.relnamespace = 'private'::regnamespace and c.relkind in ('r', 'v') and has_table_privilege('authenticated', c.oid, 'select')
$$, 'conturile nu citesc nimic din schema private');

-- ---------------------------------------------------------------- 2. crearea contului
select is((select role from profiles where email = 'ana@test.local'), 'patient', 'rolul „doctor” cerut de client e ignorat');
select matches((select patient_code from profiles where email = 'ana@test.local'), '^[A-HJKMNP-Z2-9]{3}-[A-HJKMNP-Z2-9]{3}$', 'pacientul primește un cod');
select results_eq($$ select full_name, age, diagnosis from profiles where email = 'ana@test.local' $$, $$ values ('Ana A.', 71, 'Parkinson') $$, 'datele pacientului se păstrează');
select is((select age from profiles where email = 'bogdan@test.local'), null, 'o vârstă greșită nu blochează înregistrarea');
select results_eq($$ select role, patient_code, age from profiles where email = 'nou@test.local' $$, $$ values ('pending_doctor', null::text, null::int) $$, 'personalul medical intră fără drepturi și fără cod');

-- d și e devin medici pe cele două căi oficiale; n rămâne neverificat.
create temp table invite as select private.create_doctor_invite('test') as code;
grant select on invite to public;
select matches((select code from invite), '^([A-Z2-9]{4}-){3}[A-Z2-9]{4}$', 'invitația are 16 caractere');
select is_empty($$ select 1 from private.doctor_invites i, invite where strpos(i::text, replace(invite.code, '-', '')) > 0 or strpos(i::text, invite.code) > 0 $$, 'codul invitației nu se păstrează în clar');

-- ---------------------------------------------------------------- 3. invitațiile
select pg_temp.login('n');
select is(redeem_doctor_invite('AAAA-AAAA-AAAA-AAAA') ->> 'status', 'invalid_code', 'invitație greșită');
select pg_temp.login('a');
select is(redeem_doctor_invite((select code from invite)) ->> 'status', 'not_medical_staff', 'un pacient nu poate folosi o invitație');
select pg_temp.login('d');
select is(redeem_doctor_invite(lower(replace((select code from invite), '-', ' '))) ->> 'status', 'approved', 'invitația bună activează contul, oricum ar fi scrisă');
select is((select role from profiles where id = auth.uid()), 'doctor', 'contul e de medic imediat');
select is(redeem_doctor_invite((select code from invite)) ->> 'status', 'already_doctor', 'medicul nu mai are nevoie de invitație');
select pg_temp.login('n');
select is(redeem_doctor_invite((select code from invite)) ->> 'status', 'invalid_code', 'invitația e de unică folosință');
select pg_temp.logout();
create temp table bad_invites as
  select private.create_doctor_invite('expirată') as expired, private.create_doctor_invite('anulată') as revoked, private.create_doctor_invite('bună') as good;
grant select on bad_invites to public;
update private.doctor_invites set created_at = now() - interval '9 days', expires_at = now() - interval '1 day' where label = 'expirată';
update private.doctor_invites set revoked_at = now() where label = 'anulată';
select pg_temp.login('n');
select is(redeem_doctor_invite((select expired from bad_invites)) ->> 'status', 'invalid_code', 'invitație expirată');
select is(redeem_doctor_invite((select revoked from bad_invites)) ->> 'status', 'invalid_code', 'invitație anulată');
select is(redeem_doctor_invite('') ->> 'status', 'invalid_code', 'a cincea încercare greșită');
select is(redeem_doctor_invite((select good from bad_invites)) ->> 'status', 'rate_limited', 'după 5 greșeli, nici invitația bună nu mai merge');
select is((select role from profiles where id = auth.uid()), 'pending_doctor', 'contul blocat rămâne fără drepturi');

-- ---------------------------------------------------------------- 4. cererea de verificare
select lives_ok($$ insert into doctor_verification_requests (user_id, full_name, specialty, clinic, license_ref) values (auth.uid(), ' Dr. Nou N. ', 'Neurologie', 'Spitalul Test', 'CMR 123') $$, 'cererea se trimite');
select results_eq($$ select full_name, status from doctor_verification_requests $$, $$ values ('Dr. Nou N.', 'pending') $$, 'cererea așteaptă un răspuns');
select throws_ok($$ update doctor_verification_requests set status = 'approved' $$, '42501', null, 'nimeni nu își aprobă singur cererea');
select throws_ok($$ insert into doctor_verification_requests (user_id, full_name, specialty, clinic, license_ref) values ((select id from who where k = 'e'), 'X Y', 'Neurologie', 'Clinica', 'CMR 1') $$, '42501', null, 'cererea se poate trimite doar pentru contul propriu');
select pg_temp.login('a');
select is_empty($$ select 1 from doctor_verification_requests $$, 'un pacient nu vede cererile altora');
select throws_ok($$ insert into doctor_verification_requests (user_id, full_name, specialty, clinic, license_ref) values (auth.uid(), 'Ana', 'Neurologie', 'Clinica', 'CMR 1') $$, '42501', null, 'un cont de pacient nu poate cere rol de medic');
select throws_ok($$ select private.approve_doctor('nou@test.local') $$, '42501', null, 'aprobarea e doar a administratorului');
select throws_ok($$ select private.create_doctor_invite() $$, '42501', null, 'invitațiile le face doar administratorul');
select pg_temp.logout();
select private.reject_doctor('nou@test.local', 'Seria nu se potrivește.');
select pg_temp.login('n');
select results_eq($$ select status, note from doctor_verification_requests $$, $$ values ('rejected', 'Seria nu se potrivește.') $$, 'persoana vede motivul respingerii');
select lives_ok($$
  insert into doctor_verification_requests (user_id, full_name, specialty, clinic, license_ref) values (auth.uid(), 'Dr. Nou N.', 'Neurologie', 'Spitalul Test', 'CMR 321')
  on conflict (user_id) do update set user_id = excluded.user_id, full_name = excluded.full_name, specialty = excluded.specialty, clinic = excluded.clinic, license_ref = excluded.license_ref
$$, 'cererea se poate corecta și retrimite');
select results_eq($$ select status, note, license_ref from doctor_verification_requests $$, $$ values ('pending', '', 'CMR 321') $$, 'cererea corectată așteaptă din nou');
select pg_temp.logout();
select results_eq($$ select email, license_ref from private.pending_doctors $$, $$ values ('nou@test.local', 'CMR 321') $$, 'administratorul vede cererile în așteptare');
select pg_temp.login('e');
insert into doctor_verification_requests (user_id, full_name, specialty, clinic, license_ref) values (auth.uid(), 'Dr. Ema E.', 'Neurologie', 'Clinica Est', 'CMR 77');
select pg_temp.logout();
select lives_ok($$ select private.approve_doctor(' Ema@test.local ') $$, 'administratorul aprobă după e-mail');
select results_eq($$ select role, details from profiles where email = 'ema@test.local' $$, $$ values ('doctor', 'Neurologie') $$, 'după aprobare contul e de medic');

-- ---------------------------------------------------------------- 5. datele fiecărui pacient
select pg_temp.login('a');
insert into sessions (id, user_id, started_at, activity) values ('00000000-0000-4000-8000-00000000a001', auth.uid(), now(), 0);
insert into minute_samples (session_id, user_id, minute, freq, rms, idx, idx_max, state) values ('00000000-0000-4000-8000-00000000a001', auth.uid(), now(), 5, .1, 40, 50, 0);
insert into test_results (id, session_id, user_id, test, started_at, ended_at, value) values ('00000000-0000-4000-8000-00000000a002', '00000000-0000-4000-8000-00000000a001', auth.uid(), 'spiral', now(), now(), 70);
insert into medications (id, user_id, name, color, created_at) values ('00000000-0000-4000-8000-00000000a003', auth.uid(), 'Madopar', 1, now());
insert into intakes (med_id, user_id, scheduled_at, status) values ('00000000-0000-4000-8000-00000000a003', auth.uid(), now(), 'taken');
insert into motor_states (user_id, recorded_at, kind) values (auth.uid(), now(), 'off');
insert into safety_events (user_id, recorded_at, outcome) values (auth.uid(), now(), 'help');

select is(pg_temp.rows_of((select id from who where k = 'a')), 8, 'pacientul își vede datele din toate cele 8 tabele');
select throws_ok($$ insert into safety_events (user_id, recorded_at, outcome) values (auth.uid(), now(), 'altceva') $$, '23514', null, 'răspunsul la impact e unul dintre cele trei');

select pg_temp.login('b');
select is(pg_temp.rows_of((select id from who where k = 'a')), 0, 'alt pacient nu vede nimic');
select throws_ok($$ insert into sessions (id, user_id, started_at, activity) values (gen_random_uuid(), (select id from who where k = 'a'), now(), 0) $$, '42501', null, 'nu se pot scrie sesiuni în contul altcuiva');
select throws_ok($$ insert into minute_samples (session_id, user_id, minute, freq, rms, idx, idx_max, state) values ('00000000-0000-4000-8000-00000000a001', auth.uid(), now() + interval '1 minute', 5, .1, 40, 50, 0) $$, '42501', null, 'nu se pot lega măsurători de sesiunea altcuiva');
select throws_ok($$ insert into test_results (id, session_id, user_id, test, started_at, ended_at, value) values (gen_random_uuid(), '00000000-0000-4000-8000-00000000a001', auth.uid(), 'spiral', now(), now(), 1) $$, '42501', null, 'nu se pot lega teste de sesiunea altcuiva');
select throws_ok($$ insert into intakes (med_id, user_id, scheduled_at, status) values ('00000000-0000-4000-8000-00000000a003', auth.uid(), now(), 'taken') $$, '42501', null, 'nu se pot lega doze de medicamentul altcuiva');
select throws_ok($$ insert into safety_events (user_id, recorded_at, outcome) values ((select id from who where k = 'a'), now(), 'ok') $$, '42501', null, 'nu se pot scrie impacturi în contul altcuiva');
update sessions set note = 'x' where user_id = (select id from who where k = 'a');
delete from motor_states where user_id = (select id from who where k = 'a');
select pg_temp.login('a');
select is((select note from sessions), '', 'alt pacient nu poate modifica sesiunea');
select is((select count(*)::int from motor_states), 1, 'alt pacient nu poate șterge date');
select throws_ok($$ update profiles set role = 'doctor' $$, '42501', null, 'rolul nu se poate schimba din aplicație');
select throws_ok($$ update profiles set patient_code = 'AAA-AAA' $$, '42501', null, 'codul nu se poate alege');
select throws_ok($$ update profiles set email = 'alt@test.local' $$, '42501', null, 'e-mailul din profil nu se poate schimba');
select throws_ok($$ insert into profiles (id, role) values (gen_random_uuid(), 'doctor') $$, '42501', null, 'nu se pot crea profiluri');
select throws_ok($$ insert into care_links (doctor_id, patient_id) values ((select id from who where k = 'd'), auth.uid()) $$, '42501', null, 'legăturile se fac doar cu cod');
select lives_ok($$ update profiles set full_name = 'Ana Alexandru', threshold = 55 $$, 'numele și pragul se pot schimba');

-- ---------------------------------------------------------------- 6. medicul nelegat și cel neverificat
create temp table code as select patient_code from profiles where id = auth.uid();
grant select on code to public;
select pg_temp.login('d');
select is(pg_temp.rows_of((select id from who where k = 'a')), 0, 'un medic nelegat nu vede nimic');
select is_empty($$ select 1 from linked_patients() $$, 'un medic nou nu are pacienți');
select throws_ok($$ select log_report_export((select id from who where k = 'a')) $$, '42501', null, 'un medic nelegat nu poate nota exporturi');
select throws_ok($$ select log_report_export(null) $$, '42501', null, 'exportul are nevoie de un pacient');
select pg_temp.login('n');
select is(link_patient((select patient_code from code)) ->> 'status', 'not_doctor', 'un cont neverificat nu poate lega pacienți');
select is(pg_temp.rows_of((select id from who where k = 'a')), 0, 'un cont neverificat nu vede nimic');
select pg_temp.logout();
insert into care_links (doctor_id, patient_id) select n.id, a.id from who n, who a where n.k = 'n' and a.k = 'a';
select pg_temp.login('n');
select is(pg_temp.rows_of((select id from who where k = 'a')), 0, 'nici o legătură pusă din greșeală nu îi dă acces unui cont neverificat');
select is_empty($$ select 1 from linked_patients() $$, 'contul neverificat nu are listă de pacienți');
select pg_temp.logout();
alter table care_links disable trigger on_care_link_deleted;
delete from care_links;
alter table care_links enable trigger on_care_link_deleted;

-- ---------------------------------------------------------------- 7. legarea cu cod
select pg_temp.login('d');
select is(link_patient(lower(replace((select patient_code from code), '-', ''))) ->> 'status', 'linked', 'codul merge și scris fără liniuță');
select is(link_patient((select patient_code from code)) ->> 'status', 'already_linked', 'a doua legare e recunoscută');
select is(pg_temp.rows_of((select id from who where k = 'a')), 7, 'medicul legat citește datele, dar nu și rândul de profil');
select results_eq($$ select full_name, age, diagnosis, threshold from linked_patients() $$, $$ values ('Ana Alexandru', 71, 'Parkinson', 55) $$, 'medicul vede numele, vârsta, diagnosticul și pragul');
select throws_ok($$ insert into medications (id, user_id, name, color, created_at) values (gen_random_uuid(), (select id from who where k = 'a'), 'X', 1, now()) $$, '42501', null, 'medicul nu scrie în datele pacientului');
update sessions set note = 'modificat de medic';
select pg_temp.login('a');
select is((select note from sessions), '', 'medicul nu modifică sesiunile');
select results_eq($$ select full_name, specialty, clinic from linked_doctors() $$, $$ values ('Dr. Dan D.', '', '') $$, 'pacientul vede cine îl urmărește');
select pg_temp.login('e');
select is(pg_temp.rows_of((select id from who where k = 'a')), 0, 'alt medic nu vede pacientul');
select is((select count(*)::int from generate_series(2, 6) g where link_patient('AAA-AA' || g) ->> 'status' = 'code_not_found'), 5, 'coduri greșite');
select is(link_patient((select patient_code from code)) ->> 'status', 'rate_limited', 'după 5 coduri greșite, medicul e oprit chiar și cu codul bun');
select pg_temp.logout();
select is((select count(*)::int from private.link_attempts), 5, 'încercările greșite rămân numărate');
delete from private.link_attempts;
insert into private.link_attempts (doctor_id) select id from who, generate_series(1, 100) where k = 'd';
select pg_temp.login('e');
select is(link_patient((select patient_code from code)) ->> 'status', 'rate_limited', 'limita comună oprește un atac din mai multe conturi');
select pg_temp.logout();
delete from private.link_attempts;

-- ---------------------------------------------------------------- 8. retragerea accesului
select pg_temp.login('d');
select log_report_export((select id from who where k = 'a')), log_report_export((select id from who where k = 'a'));
select pg_temp.login('a');
select is((select count(*)::int from audit_events where kind = 'report_exported'), 1, 'pacientul vede că s-a exportat un raport, o singură dată');
delete from care_links;
select isnt((select patient_code from profiles), (select patient_code from code), 'codul se schimbă când pacientul oprește accesul');
select set_eq($$ select kind from audit_events $$, array['patient_linked', 'patient_unlinked', 'report_exported'], 'jurnalul arată legarea, exportul și oprirea');
select throws_ok($$ delete from audit_events $$, '42501', null, 'jurnalul nu se poate șterge din aplicație');
select throws_ok($$ insert into audit_events (kind) values ('report_exported') $$, '42501', null, 'jurnalul nu se poate falsifica');
select pg_temp.login('d');
select is(pg_temp.rows_of((select id from who where k = 'a')), 0, 'medicul pierde accesul imediat');
select is(link_patient((select patient_code from code)) ->> 'status', 'code_not_found', 'codul vechi nu mai merge');
select pg_temp.login('b');
select is_empty($$ select 1 from audit_events $$, 'alt pacient nu vede jurnalul');
select pg_temp.logout();
select throws_ok($$ update audit_events set at = now() - interval '1 year' $$, '42501', null, 'nici administratorul nu rescrie jurnalul din greșeală');

-- ---------------------------------------------------------------- 9. cod nou și ștergerea contului
select pg_temp.login('a');
select isnt(rotate_patient_code(), (select patient_code from code), 'pacientul își poate schimba codul');
select pg_temp.login('d');
select throws_ok($$ select rotate_patient_code() $$, '42501', null, 'medicul nu are cod de schimbat');
select pg_temp.login('a', now() - interval '1 hour');
select is(delete_my_account() ->> 'status', 'reauth_required', 'ștergerea cere o parolă scrisă recent');
select pg_temp.login('a');
select is(delete_my_account() ->> 'status', 'deleted', 'pacientul își șterge contul');
select pg_temp.logout();
select is(pg_temp.rows_of((select id from who where k = 'a')) + (select count(*)::int from auth.users where email = 'ana@test.local'), 0, 'nu rămâne nimic din datele lui');

-- ---------------------------------------------------------------- 10. medicul retras sau plecat
delete from code;
insert into code select patient_code from profiles where email = 'bogdan@test.local';
select pg_temp.login('d');
select is(link_patient((select patient_code from code)) ->> 'status', 'linked', 'medicul leagă alt pacient');
select pg_temp.logout();
select private.revoke_doctor('dan@test.local', 'Contract încheiat.');
select pg_temp.login('d');
select is((select role from profiles), 'pending_doctor', 'medicul retras nu mai are rolul');
select is(pg_temp.rows_of((select id from who where k = 'b')) + (select count(*)::int from care_links), 0, 'medicul retras pierde toți pacienții');
select pg_temp.logout();
select isnt((select patient_code from profiles where email = 'bogdan@test.local'), (select patient_code from code), 'codul pacientului se schimbă');
delete from code;
insert into code select patient_code from profiles where email = 'bogdan@test.local';
select pg_temp.login('e');
select is(link_patient((select patient_code from code)) ->> 'status', 'linked', 'pacientul poate fi legat de alt medic');
select is(delete_my_account() ->> 'status', 'deleted', 'medicul își șterge contul');
select pg_temp.login('b');
select isnt((select patient_code from profiles), (select patient_code from code), 'codul se schimbă și când medicul își șterge contul');
select is((select count(*)::int from audit_events where kind = 'patient_unlinked' and doctor_id is null and actor_id is null), 1, 'evenimentul rămâne, fără persoana ștearsă');

select * from finish();
rollback;
