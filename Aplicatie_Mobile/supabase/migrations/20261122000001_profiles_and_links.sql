-- Profilurile, legătura medic–pacient și funcțiile ajutătoare.
-- Funcțiile interne stau în schema `private`, care nu e expusă prin API.

create schema if not exists private;
grant usage on schema private to authenticated;

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  role text not null default 'patient' check (role in ('patient', 'doctor')),
  full_name text not null default '',
  email text not null default '',
  age int check (age between 0 and 130),
  diagnosis text not null default '',
  details text not null default '',
  patient_code text unique,
  threshold int not null default 60 check (threshold between 1 and 100),
  created_at timestamptz not null default now()
);

create table public.care_links (
  doctor_id uuid not null references public.profiles (id) on delete cascade,
  patient_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (doctor_id, patient_id)
);
create index care_links_patient on public.care_links (patient_id);

alter table public.profiles enable row level security;
alter table public.care_links enable row level security;

-- Codul pacientului: 6 caractere ușor de deosebit (fără 0/O, 1/I/L), ca „K7P-3QX”.
create function private.new_patient_code() returns text
language plpgsql volatile set search_path = '' as $$
declare
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  code text;
begin
  loop
    code := '';
    for i in 1..6 loop
      code := code || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
      if i = 3 then code := code || '-'; end if;
    end loop;
    exit when not exists (select 1 from public.profiles p where p.patient_code = code);
  end loop;
  return code;
end $$;

-- La înregistrare: profil de pacient. Rolul de medic îl dă doar administratorul.
create function private.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
begin
  insert into public.profiles (id, role, full_name, email, age, diagnosis, patient_code)
  values (
    new.id,
    'patient',
    left(coalesce(meta ->> 'full_name', ''), 80),
    coalesce(new.email, ''),
    case when (meta ->> 'age') ~ '^\d{1,3}$' and (meta ->> 'age')::int <= 130 then (meta ->> 'age')::int end,
    left(coalesce(meta ->> 'diagnosis', ''), 80),
    private.new_patient_code()
  );
  return new;
end $$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.handle_new_user();

-- Medicul care întreabă e legat de pacientul [p]?
create function private.is_my_patient(p uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.care_links l
    where l.doctor_id = (select auth.uid()) and l.patient_id = p
  )
$$;

-- Pacientul care întreabă e urmărit de medicul [d]?
create function private.is_my_doctor(d uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.care_links l
    where l.patient_id = (select auth.uid()) and l.doctor_id = d
  )
$$;

revoke all on function private.new_patient_code() from public;
revoke all on function private.handle_new_user() from public;
revoke all on function private.is_my_patient(uuid) from public;
revoke all on function private.is_my_doctor(uuid) from public;
grant execute on function private.is_my_patient(uuid) to authenticated;
grant execute on function private.is_my_doctor(uuid) to authenticated;

-- Profilurile: fiecare își vede profilul, medicul pe pacienții lui, pacientul pe medicul lui.
revoke all on public.profiles from anon, authenticated;
grant select on public.profiles to authenticated;
grant update (full_name, age, diagnosis, details, threshold) on public.profiles to authenticated;

create policy profiles_select on public.profiles for select to authenticated
  using (id = (select auth.uid()) or private.is_my_patient(id) or private.is_my_doctor(id));
create policy profiles_update on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- Legăturile: amândoi le văd și le pot șterge; se creează doar prin link_patient.
revoke all on public.care_links from anon, authenticated;
grant select, delete on public.care_links to authenticated;

create policy care_links_select on public.care_links for select to authenticated
  using (doctor_id = (select auth.uid()) or patient_id = (select auth.uid()));
create policy care_links_delete on public.care_links for delete to authenticated
  using (doctor_id = (select auth.uid()) or patient_id = (select auth.uid()));

-- Medicul își adaugă un pacient după cod („K7P-3QX”, „k7p3qx”). Întoarce id-ul pacientului.
create function public.link_patient(code text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  wanted text := regexp_replace(upper(coalesce(code, '')), '[^A-Z0-9]', '', 'g');
  pid uuid;
begin
  if me is null or not exists (select 1 from public.profiles p where p.id = me and p.role = 'doctor') then
    raise exception 'not_doctor' using errcode = '42501';
  end if;
  select p.id into pid from public.profiles p
  where p.role = 'patient' and replace(p.patient_code, '-', '') = wanted;
  if pid is null then
    raise exception 'code_not_found' using errcode = 'P0002';
  end if;
  insert into public.care_links (doctor_id, patient_id) values (me, pid) on conflict do nothing;
  return pid;
end $$;

revoke all on function public.link_patient(text) from public, anon;
grant execute on function public.link_patient(text) to authenticated;
