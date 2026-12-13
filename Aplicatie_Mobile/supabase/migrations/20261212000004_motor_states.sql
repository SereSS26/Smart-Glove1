-- Jurnalul stărilor motorii ON / OFF / Mișcări involuntare, sincronizat din aplicația pacientului
-- și vizibil (doar citire) pentru medicul legat prin care_links.

create table if not exists public.motor_states (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  recorded_at timestamptz not null,
  kind text not null check (kind in ('on', 'off', 'dyskinesia'))
);
create index if not exists motor_states_user_time on public.motor_states (user_id, recorded_at desc);

alter table public.motor_states enable row level security;
revoke all on public.motor_states from anon, authenticated;
grant select, insert, update, delete on public.motor_states to authenticated;

create policy motor_states_select on public.motor_states for select to authenticated
  using (user_id = (select auth.uid()) or private.is_my_patient(user_id));
create policy motor_states_insert on public.motor_states for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy motor_states_update on public.motor_states for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy motor_states_delete on public.motor_states for delete to authenticated
  using (user_id = (select auth.uid()));
