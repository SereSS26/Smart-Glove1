-- Conturi de personal medical verificate, limită reală la ghicirea codurilor, date minime
-- între conturile legate, jurnal de acces, cod nou la cerere și ștergerea contului.
--
-- Comenzile de administrator (aprobă un medic, creează o invitație) sunt în supabase/README.md.
--
-- Funcțiile care numără încercări greșite întorc un `status`, nu aruncă o eroare: o eroare
-- anulează toată tranzacția, deci și rândul cu încercarea numărată.

-- 1. Rolul fără drepturi `pending_doctor` ------------------------------------------------

alter table public.profiles drop constraint profiles_role_check;
alter table public.profiles add constraint profiles_role_check
  check (role in ('patient', 'pending_doctor', 'doctor'));

-- `account_type` vine din aplicație, deci nu e de încredere. Poate cere doar starea
-- `pending_doctor`, care vede mai puțin decât un pacient. Rolul `doctor` se dă numai
-- din private.grant_doctor (invitație sau aprobare).
create or replace function private.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  staff boolean := coalesce(meta ->> 'account_type', '') = 'medical_staff';
begin
  insert into public.profiles (id, role, full_name, email, age, diagnosis, patient_code)
  values (
    new.id,
    case when staff then 'pending_doctor' else 'patient' end,
    left(trim(coalesce(meta ->> 'full_name', '')), 80),
    coalesce(new.email, ''),
    case when not staff and (meta ->> 'age') ~ '^\d{1,3}$' and (meta ->> 'age')::int <= 130 then (meta ->> 'age')::int end,
    case when staff then '' else left(trim(coalesce(meta ->> 'diagnosis', '')), 80) end,
    case when staff then null else private.new_patient_code() end
  );
  return new;
end $$;

-- 2. Jurnalul de acces ---------------------------------------------------------------------

-- Cine a primit sau a pierdut accesul și cine a exportat un raport. Fără conținut medical.
create table public.audit_events (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  kind text not null check (kind in (
    'doctor_approved', 'doctor_rejected', 'doctor_revoked', 'invite_redeemed',
    'patient_linked', 'patient_unlinked', 'code_rotated', 'report_exported'
  )),
  actor_id uuid references public.profiles (id) on delete set null,
  patient_id uuid references public.profiles (id) on delete set null,
  doctor_id uuid references public.profiles (id) on delete set null
);
create index audit_events_actor on public.audit_events (actor_id, at desc);
create index audit_events_patient on public.audit_events (patient_id, at desc);
create index audit_events_doctor on public.audit_events (doctor_id, at desc);

alter table public.audit_events enable row level security;
revoke all on public.audit_events from anon, authenticated;
grant select on public.audit_events to authenticated;

create policy audit_events_select on public.audit_events for select to authenticated
  using ((select auth.uid()) in (actor_id, patient_id, doctor_id));

-- Evenimentele nu se schimbă și nu se șterg. Singura excepție: când o persoană își șterge
-- contul, legătura cu ea dispare din eveniment (on delete set null).
create function private.audit_is_append_only() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    if (new.id, new.at, new.kind) = (old.id, old.at, old.kind)
      and (new.actor_id is null or new.actor_id is not distinct from old.actor_id)
      and (new.patient_id is null or new.patient_id is not distinct from old.patient_id)
      and (new.doctor_id is null or new.doctor_id is not distinct from old.doctor_id)
    then
      return new;
    end if;
  end if;
  raise exception 'audit_events_append_only' using errcode = '42501';
end $$;

create trigger audit_events_append_only
  before update or delete on public.audit_events
  for each row execute function private.audit_is_append_only();
create trigger audit_events_no_truncate
  before truncate on public.audit_events
  for each statement execute function private.audit_is_append_only();

create function private.log_event(kind text, patient uuid default null, doctor uuid default null) returns void
language sql security definer set search_path = '' as $$
  -- Conturile șterse în aceeași tranzacție nu mai au profil, deci devin null.
  insert into public.audit_events (kind, actor_id, patient_id, doctor_id)
  values (
    kind,
    (select p.id from public.profiles p where p.id = (select auth.uid())),
    (select p.id from public.profiles p where p.id = patient),
    (select p.id from public.profiles p where p.id = doctor)
  )
$$;

create function private.log_care_link() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    perform private.log_event('patient_linked', new.patient_id, new.doctor_id);
  else
    perform private.log_event('patient_unlinked', old.patient_id, old.doctor_id);
  end if;
  return null;
end $$;

create trigger on_care_link_changed
  after insert or delete on public.care_links
  for each row execute function private.log_care_link();

-- 3. Cererea de verificare a personalului medical --------------------------------------------

create table public.doctor_verification_requests (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  full_name text not null check (char_length(full_name) between 2 and 80),
  specialty text not null check (char_length(specialty) between 2 and 80),
  clinic text not null check (char_length(clinic) between 2 and 120),
  license_ref text not null check (char_length(license_ref) between 2 and 60),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  note text not null default '' check (char_length(note) <= 300),
  submitted_at timestamptz not null default now(),
  decided_at timestamptz
);

-- Când persoana trimite sau corectează cererea, ea revine la „în așteptare”.
create function private.prepare_doctor_request() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.full_name := trim(new.full_name);
  new.specialty := trim(new.specialty);
  new.clinic := trim(new.clinic);
  new.license_ref := trim(new.license_ref);
  new.status := 'pending';
  new.note := '';
  new.submitted_at := now();
  new.decided_at := null;
  return new;
end $$;

create trigger prepare_doctor_request
  before insert or update of full_name, specialty, clinic, license_ref
  on public.doctor_verification_requests
  for each row execute function private.prepare_doctor_request();

alter table public.doctor_verification_requests enable row level security;
revoke all on public.doctor_verification_requests from anon, authenticated;
grant select on public.doctor_verification_requests to authenticated;
grant insert (user_id, full_name, specialty, clinic, license_ref),
  update (user_id, full_name, specialty, clinic, license_ref)
  on public.doctor_verification_requests to authenticated;

create policy doctor_requests_select on public.doctor_verification_requests for select to authenticated
  using (user_id = (select auth.uid()));
create policy doctor_requests_insert on public.doctor_verification_requests for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.profiles p where p.id = (select auth.uid()) and p.role = 'pending_doctor')
  );
create policy doctor_requests_update on public.doctor_verification_requests for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.profiles p where p.id = (select auth.uid()) and p.role = 'pending_doctor')
  );

-- 4. Invitațiile de medic --------------------------------------------------------------------

-- Se păstrează doar amprenta SHA-256; codul se vede o singură dată, la creare.
create table private.doctor_invites (
  id bigint generated always as identity primary key,
  code_hash bytea not null unique check (octet_length(code_hash) = 32),
  label text not null default '' check (char_length(label) <= 120),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  used_by uuid references public.profiles (id) on delete set null,
  used_at timestamptz,
  revoked_at timestamptz,
  check (expires_at > created_at)
);
create index doctor_invites_used_by on private.doctor_invites (used_by);

create table private.invite_attempts (
  user_id uuid not null references public.profiles (id) on delete cascade,
  attempted_at timestamptz not null default now()
);
create index invite_attempts_user_time on private.invite_attempts (user_id, attempted_at);
create index link_attempts_time on private.link_attempts (attempted_at);

alter table private.doctor_invites enable row level security;
alter table private.invite_attempts enable row level security;
alter table private.link_attempts enable row level security;
revoke all on private.doctor_invites, private.invite_attempts, private.link_attempts from public, anon, authenticated;

-- Singurul loc care dă rolul de medic.
create function private.grant_doctor(target uuid, event text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.doctor_verification_requests
  set status = 'approved', note = '', decided_at = now()
  where user_id = target;

  update public.profiles p
  set role = 'doctor',
      patient_code = null,
      details = coalesce(
        nullif(p.details, ''),
        (select r.specialty from public.doctor_verification_requests r where r.user_id = target),
        ''
      )
  where p.id = target;

  perform private.log_event(event, null, target);
end $$;

create function public.redeem_doctor_invite(invite_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  my_role text;
  clean text := regexp_replace(upper(coalesce(invite_code, '')), '[^A-Z0-9]', '', 'g');
begin
  -- Cererile paralele ale aceluiași cont așteaptă la rând, ca să nu ocolească limita.
  perform pg_advisory_xact_lock(hashtextextended('invite:' || coalesce(me::text, ''), 0));

  select p.role into my_role from public.profiles p where p.id = me;
  if my_role = 'doctor' then
    return jsonb_build_object('status', 'already_doctor');
  elsif my_role is distinct from 'pending_doctor' then
    return jsonb_build_object('status', 'not_medical_staff');
  end if;

  delete from private.invite_attempts where attempted_at < now() - interval '1 day';
  if (select count(*) from private.invite_attempts a where a.user_id = me and a.attempted_at > now() - interval '15 minutes') >= 5
    or (select count(*) from private.invite_attempts a where a.user_id = me) >= 20
  then
    return jsonb_build_object('status', 'rate_limited');
  end if;

  update private.doctor_invites i
  set used_by = me, used_at = now()
  where i.code_hash = sha256(convert_to(clean, 'UTF8'))
    and i.used_at is null and i.revoked_at is null and i.expires_at > now();
  if not found then
    -- Același răspuns pentru cod greșit, folosit, anulat sau expirat.
    insert into private.invite_attempts (user_id) values (me);
    return jsonb_build_object('status', 'invalid_code');
  end if;

  perform private.grant_doctor(me, 'invite_redeemed');
  return jsonb_build_object('status', 'approved');
end $$;

-- 5. Comenzile administratorului (numai din SQL Editor) ---------------------------------------

create function private.create_doctor_invite(label text default '', valid_for interval default interval '7 days') returns text
language plpgsql security definer set search_path = '' as $$
declare
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  raw_bytes bytea := extensions.gen_random_bytes(16);
  code text := '';
begin
  if valid_for < interval '10 minutes' or valid_for > interval '90 days' then
    raise exception 'Valabilitatea trebuie să fie între 10 minute și 90 de zile.';
  end if;
  for i in 0..15 loop
    code := code || substr(alphabet, 1 + (get_byte(raw_bytes, i) % length(alphabet)), 1);
  end loop;
  insert into private.doctor_invites (code_hash, label, expires_at)
  values (sha256(convert_to(code, 'UTF8')), create_doctor_invite.label, now() + valid_for);
  return regexp_replace(code, '(.{4})(?!$)', '\1-', 'g');
end $$;

create function private.staff_account(account_email text, wanted_role text) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare
  target uuid;
begin
  select p.id into target
  from public.profiles p
  where lower(p.email) = lower(trim(account_email)) and p.role = wanted_role;
  if target is null then
    raise exception 'Nu există un cont cu e-mailul % și rolul %.', account_email, wanted_role;
  end if;
  return target;
end $$;

create function private.approve_doctor(account_email text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.grant_doctor(private.staff_account(account_email, 'pending_doctor'), 'doctor_approved');
end $$;

create function private.reject_doctor(account_email text, reason text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare
  target uuid := private.staff_account(account_email, 'pending_doctor');
begin
  update public.doctor_verification_requests
  set status = 'rejected', note = left(trim(reason), 300), decided_at = now()
  where user_id = target;
  perform private.log_event('doctor_rejected', null, target);
end $$;

-- Retrage accesul unui medic: pierde imediat toți pacienții, iar codurile lor se schimbă.
create function private.revoke_doctor(account_email text, reason text default '') returns void
language plpgsql security definer set search_path = '' as $$
declare
  target uuid := private.staff_account(account_email, 'doctor');
begin
  delete from public.care_links where doctor_id = target;
  update public.profiles set role = 'pending_doctor' where id = target;
  update public.doctor_verification_requests
  set status = 'rejected', note = left(trim(reason), 300), decided_at = now()
  where user_id = target;
  perform private.log_event('doctor_revoked', null, target);
end $$;

-- Cererile care așteaptă un răspuns.
create view private.pending_doctors with (security_invoker = true) as
  select r.submitted_at, p.email, r.full_name, r.specialty, r.clinic, r.license_ref
  from public.doctor_verification_requests r
  join public.profiles p on p.id = r.user_id
  where r.status = 'pending' and p.role = 'pending_doctor'
  order by r.submitted_at;

-- 6. Legarea medic–pacient --------------------------------------------------------------------

-- Impacturile semnalate de mănușă și ce a răspuns pacientul la „Ești bine?”, ca medicul să le vadă.
create table public.safety_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  recorded_at timestamptz not null,
  outcome text not null check (outcome in ('ok', 'help', 'no_answer')),
  simulated boolean not null default false
);
create index safety_events_user_time on public.safety_events (user_id, recorded_at desc);
alter table public.safety_events enable row level security;
revoke all on public.safety_events from anon, authenticated;
grant select, insert, update, delete on public.safety_events to authenticated;
create policy safety_events_select on public.safety_events for select to authenticated
  using (user_id = (select auth.uid()));
create policy safety_events_insert on public.safety_events for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy safety_events_update on public.safety_events for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy safety_events_delete on public.safety_events for delete to authenticated
  using (user_id = (select auth.uid()));

-- Un medic retras sau neverificat nu vede nimic, chiar dacă ar rămâne o legătură. Lista se
-- calculează o dată pe interogare; vechea funcție rula pentru fiecare rând citit.
create function private.my_patients() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select l.patient_id
  from public.care_links l
  join public.profiles d on d.id = l.doctor_id and d.role = 'doctor'
  where l.doctor_id = (select auth.uid())
$$;

do $$
declare
  t text;
begin
  foreach t in array array['sessions', 'minute_samples', 'test_results', 'medications', 'intakes', 'motor_states', 'safety_events'] loop
    execute format(
      'alter policy %I on public.%I using (user_id = (select auth.uid()) or user_id in (select private.my_patients()))',
      t || '_select', t);
  end loop;
end $$;

-- Vechea funcție număra încercările greșite, apoi arunca o eroare care le ștergea: limita nu
-- funcționa. Parametrul are alt nume, ca o aplicație veche să primească o eroare clară.
drop function public.link_patient(text);
create function public.link_patient(patient_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  clean text := regexp_replace(upper(coalesce(link_patient.patient_code, '')), '[^A-Z0-9]', '', 'g');
  pid uuid;
begin
  if not exists (select 1 from public.profiles p where p.id = me and p.role = 'doctor') then
    return jsonb_build_object('status', 'not_doctor');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('link:' || me::text, 0));

  -- Per medic: 5 greșeli în 15 minute, 30 pe zi. Pentru toți medicii la un loc: 100 în 15 minute.
  delete from private.link_attempts where attempted_at < now() - interval '1 day';
  if (select count(*) from private.link_attempts a where a.doctor_id = me and a.attempted_at > now() - interval '15 minutes') >= 5
    or (select count(*) from private.link_attempts a where a.doctor_id = me) >= 30
    or (select count(*) from private.link_attempts a where a.attempted_at > now() - interval '15 minutes') >= 100
  then
    return jsonb_build_object('status', 'rate_limited');
  end if;

  select p.id into pid
  from public.profiles p
  where p.role = 'patient' and char_length(clean) = 6
    and p.patient_code = left(clean, 3) || '-' || right(clean, 3);
  if pid is null then
    insert into private.link_attempts (doctor_id) values (me);
    return jsonb_build_object('status', 'code_not_found');
  end if;

  insert into public.care_links (doctor_id, patient_id) values (me, pid) on conflict do nothing;
  return jsonb_build_object('status', case when found then 'linked' else 'already_linked' end, 'patient_id', pid);
end $$;

-- Pacientul își schimbă codul oricând, de exemplu dacă l-a văzut altcineva.
create function public.rotate_patient_code() returns text
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  fresh text;
begin
  update public.profiles p
  set patient_code = private.new_patient_code()
  where p.id = me and p.role = 'patient'
  returning p.patient_code into fresh;
  if fresh is null then
    raise exception 'not_patient' using errcode = '42501';
  end if;
  perform private.log_event('code_rotated', me, null);
  return fresh;
end $$;

-- 7. Doar datele necesare între conturile legate ------------------------------------------------

-- Fiecare își citește doar propriul profil. E-mailul și codul nu ajung la conturile legate.
drop policy profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated
  using (id = (select auth.uid()));
drop function private.is_my_doctor(uuid);
drop function private.is_my_patient(uuid);

create function public.linked_patients()
returns table (id uuid, full_name text, age int, diagnosis text, threshold int, linked_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select p.id, p.full_name, p.age, p.diagnosis, p.threshold, l.created_at
  from public.care_links l
  join public.profiles d on d.id = l.doctor_id and d.role = 'doctor'
  join public.profiles p on p.id = l.patient_id and p.role = 'patient'
  where l.doctor_id = (select auth.uid())
$$;

create function public.linked_doctors()
returns table (id uuid, full_name text, specialty text, clinic text, linked_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select d.id, d.full_name, coalesce(r.specialty, d.details), coalesce(r.clinic, ''), l.created_at
  from public.care_links l
  join public.profiles d on d.id = l.doctor_id and d.role = 'doctor'
  left join public.doctor_verification_requests r on r.user_id = d.id and r.status = 'approved'
  where l.patient_id = (select auth.uid())
$$;

-- Aplicația notează că s-a exportat un raport (cel mult o dată pe minut pentru același pacient).
create function public.log_report_export(patient uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
begin
  if me is null or patient is null or not (patient = me or patient in (select private.my_patients())) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.audit_events e
    where e.actor_id = me and e.patient_id = patient and e.kind = 'report_exported' and e.at > now() - interval '1 minute'
  ) then
    perform private.log_event('report_exported', patient, case when patient <> me then me end);
  end if;
end $$;

-- 8. Ștergerea contului ----------------------------------------------------------------------------

-- Șterge contul și, prin cascadă, toate datele lui. Cere o autentificare din ultimele
-- 10 minute, ca un telefon găsit deblocat să nu poată șterge contul.
create function public.delete_my_account() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := (select auth.uid());
  claims jsonb := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
  signed_in timestamptz;
begin
  if me is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if jsonb_typeof(claims -> 'amr') = 'array' then
    select to_timestamp(max((m ->> 'timestamp')::bigint)) into signed_in
    from jsonb_array_elements(claims -> 'amr') m
    where m ->> 'timestamp' ~ '^\d+$';
  end if;
  if signed_in is null or signed_in < now() - interval '10 minutes' then
    return jsonb_build_object('status', 'reauth_required');
  end if;
  delete from auth.users where id = me;
  return jsonb_build_object('status', 'deleted');
end $$;

-- 9. Drepturile de execuție ----------------------------------------------------------------------------

revoke execute on function
  private.audit_is_append_only(),
  private.log_event(text, uuid, uuid),
  private.log_care_link(),
  private.prepare_doctor_request(),
  private.grant_doctor(uuid, text),
  private.create_doctor_invite(text, interval),
  private.staff_account(text, text),
  private.approve_doctor(text),
  private.reject_doctor(text, text),
  private.revoke_doctor(text, text)
from public, anon, authenticated;
revoke all on private.pending_doctors from public, anon, authenticated;
revoke execute on function private.my_patients() from public, anon;
grant execute on function private.my_patients() to authenticated;

revoke execute on function
  public.redeem_doctor_invite(text),
  public.link_patient(text),
  public.rotate_patient_code(),
  public.linked_patients(),
  public.linked_doctors(),
  public.log_report_export(uuid),
  public.delete_my_account()
from public, anon;
grant execute on function
  public.redeem_doctor_invite(text),
  public.link_patient(text),
  public.rotate_patient_code(),
  public.linked_patients(),
  public.linked_doctors(),
  public.log_report_export(uuid),
  public.delete_my_account()
to authenticated;

-- Vizitatorii neautentificați nu au niciun drept pe tabele, nici pe cele create pe viitor.
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon, authenticated;
alter default privileges in schema public revoke all on tables from anon;
