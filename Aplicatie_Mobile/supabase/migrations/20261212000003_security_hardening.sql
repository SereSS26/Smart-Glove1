-- Întărire securitate RLS & protecție la revocare / forță brută pentru link_patient.
-- 1. Folosește pgcrypto.gen_random_bytes pentru coduri aleatorii criptografic.
-- 2. Rotește automat `patient_code` la revocarea unui medic, astfel încât medicul revocat să nu se poată reconecta.
-- 3. Limitează încercările eșuate în `link_patient` (max 5 / 15 min per medic).
-- 4. Verifică apartenența părintelui (`session_id` / `med_id`) în politicile RLS INSERT/UPDATE ale tabelelor copil.

create extension if not exists pgcrypto;

create or replace function private.new_patient_code() returns text
language plpgsql volatile set search_path = '' as $$
declare
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  raw_bytes bytea;
  code text;
begin
  loop
    raw_bytes := extensions.gen_random_bytes(6);
    code := '';
    for i in 0..5 loop
      code := code || substr(alphabet, 1 + (get_byte(raw_bytes, i) % length(alphabet)), 1);
      if i = 2 then code := code || '-'; end if;
    end loop;
    exit when not exists (select 1 from public.profiles p where p.patient_code = code);
  end loop;
  return code;
end $$;

-- Rotire automată a codului pacientului când o legătură medic–pacient este ștearsă.
create or replace function private.rotate_code_on_unlink() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.profiles
  set patient_code = private.new_patient_code()
  where id = old.patient_id and role = 'patient';
  return old;
end $$;

drop trigger if exists on_care_link_deleted on public.care_links;
create trigger on_care_link_deleted
  after delete on public.care_links
  for each row execute function private.rotate_code_on_unlink();

revoke all on function private.rotate_code_on_unlink() from public;

-- Evidență încercări eșuate pentru limitarea ratei în link_patient.
create table if not exists private.link_attempts (
  doctor_id uuid not null references public.profiles (id) on delete cascade,
  attempted_at timestamptz not null default now()
);
create index if not exists link_attempts_doctor_time on private.link_attempts (doctor_id, attempted_at);
revoke all on table private.link_attempts from public, anon, authenticated;

create or replace function public.link_patient(code text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  wanted text := regexp_replace(upper(coalesce(code, '')), '[^A-Z0-9]', '', 'g');
  recent_failures int;
  pid uuid;
begin
  if me is null or not exists (select 1 from public.profiles p where p.id = me and p.role = 'doctor') then
    raise exception 'not_doctor' using errcode = '42501';
  end if;

  delete from private.link_attempts where attempted_at < now() - interval '15 minutes';
  select count(*) into recent_failures
  from private.link_attempts
  where doctor_id = me and attempted_at >= now() - interval '15 minutes';
  if recent_failures >= 5 then
    raise exception 'rate_limited' using errcode = '42901';
  end if;

  select p.id into pid from public.profiles p
  where p.role = 'patient' and replace(p.patient_code, '-', '') = wanted;
  if pid is null then
    insert into private.link_attempts (doctor_id) values (me);
    raise exception 'code_not_found' using errcode = 'P0002';
  end if;

  insert into public.care_links (doctor_id, patient_id) values (me, pid) on conflict do nothing;
  return pid;
end $$;

-- Verificare proprietar părinte pentru tabelele copil (minute_samples, test_results, intakes).
drop policy if exists minute_samples_insert on public.minute_samples;
create policy minute_samples_insert on public.minute_samples for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.sessions s where s.id = session_id and s.user_id = (select auth.uid()))
  );

drop policy if exists minute_samples_update on public.minute_samples;
create policy minute_samples_update on public.minute_samples for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.sessions s where s.id = session_id and s.user_id = (select auth.uid()))
  );

drop policy if exists test_results_insert on public.test_results;
create policy test_results_insert on public.test_results for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.sessions s where s.id = session_id and s.user_id = (select auth.uid()))
  );

drop policy if exists test_results_update on public.test_results;
create policy test_results_update on public.test_results for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.sessions s where s.id = session_id and s.user_id = (select auth.uid()))
  );

drop policy if exists intakes_insert on public.intakes;
create policy intakes_insert on public.intakes for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.medications m where m.id = med_id and m.user_id = (select auth.uid()))
  );

drop policy if exists intakes_update on public.intakes;
create policy intakes_update on public.intakes for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and exists (select 1 from public.medications m where m.id = med_id and m.user_id = (select auth.uid()))
  );
