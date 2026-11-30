-- Datele pacientului, urcate de pe telefon. Id-urile (uuid) se generează pe telefon,
-- ca o reîncercare să nu dubleze rânduri. Pacientul are acces complet la ale lui,
-- medicul legat doar citește.

create table public.sessions (
  id uuid primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  started_at timestamptz not null,
  ended_at timestamptz,
  activity smallint not null,
  kind text not null default 'free',
  note text not null default '',
  avg_freq real,
  avg_index smallint not null default 0,
  max_index smallint not null default 0,
  alert_count int not null default 0,
  simulated boolean not null default false
);
create index sessions_user_time on public.sessions (user_id, started_at);

-- Media pe minut a eșantioanelor (cele pe secundă rămân pe telefon).
create table public.minute_samples (
  session_id uuid not null references public.sessions (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  minute timestamptz not null,
  freq real not null,
  rms real not null,
  idx smallint not null,
  idx_max smallint not null,
  state smallint not null,
  f1 smallint, f2 smallint, f3 smallint, f4 smallint, f5 smallint,
  simulated boolean not null default false,
  primary key (session_id, minute)
);
create index minute_samples_user_time on public.minute_samples (user_id, minute);

create table public.test_results (
  id uuid primary key,
  session_id uuid not null references public.sessions (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  test text not null,
  started_at timestamptz not null,
  ended_at timestamptz not null,
  value real not null,
  metrics jsonb not null default '{}'::jsonb,
  trace jsonb not null default '[]'::jsonb,
  simulated boolean not null default false
);
create index test_results_user_test on public.test_results (user_id, test, started_at);
create index test_results_session on public.test_results (session_id);

create table public.medications (
  id uuid primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  name text not null,
  strength text not null default '',
  form text not null default 'comprimat',
  dose real not null default 1,
  times jsonb not null default '[]'::jsonb,
  stock real not null default 0,
  pack_size int not null default 30,
  warn_days int not null default 5,
  color bigint not null,
  shape text not null default 'round',
  note text not null default '',
  active boolean not null default true,
  created_at timestamptz not null
);
create index medications_user on public.medications (user_id);

create table public.intakes (
  med_id uuid not null references public.medications (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  scheduled_at timestamptz not null,
  status text not null,
  taken_at timestamptz,
  primary key (med_id, scheduled_at)
);
create index intakes_user_time on public.intakes (user_id, scheduled_at);

do $$
declare
  t text;
begin
  foreach t in array array['sessions', 'minute_samples', 'test_results', 'medications', 'intakes'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format(
      'create policy %I on public.%I for select to authenticated using (user_id = (select auth.uid()) or private.is_my_patient(user_id))',
      t || '_select', t);
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (user_id = (select auth.uid()))',
      t || '_insert', t);
    execute format(
      'create policy %I on public.%I for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))',
      t || '_update', t);
    execute format(
      'create policy %I on public.%I for delete to authenticated using (user_id = (select auth.uid()))',
      t || '_delete', t);
  end loop;
end $$;
