-- Studies and memberships. Every right is per study (access-matrix principle 1).
-- Studies are created by the CRC lead only (T18). Membership writes come with AC2 (T15, T24).

create table public.studies (
  id         uuid primary key default gen_random_uuid(),
  code       text not null unique,
  title      text not null,
  status     public.study_status not null default 'feasibility',
  created_by uuid not null default auth.uid() references public.profiles (id),
  created_at timestamptz not null default now()
);

create table public.memberships (
  id         uuid primary key default gen_random_uuid(),
  study_id   uuid not null references public.studies (id),
  user_id    uuid not null references public.profiles (id),
  role       public.study_role not null,
  added_by   uuid not null default auth.uid() references public.profiles (id),
  created_at timestamptz not null default now(),
  unique (study_id, user_id)
);

create index memberships_user_id_idx on public.memberships (user_id);

alter table public.studies enable row level security;
alter table public.memberships enable row level security;

-- Caller's role in the study, or null. Null as well when the caller is not active,
-- so a role never outlives an account's approval.
create or replace function app.my_role(study uuid)
returns public.study_role
language sql
stable
security definer
set search_path = ''
as $$
  select m.role
  from public.memberships m
  join public.profiles p on p.id = m.user_id
  where m.study_id = study and m.user_id = auth.uid() and p.status = 'active';
$$;

create or replace function app.is_archived(study uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select s.status = 'archived' from public.studies s where s.id = study),
    false
  );
$$;

-- Site roles that see internal checks (crc, pi, site_monitor, site_qm) or the CRC lead.
create or replace function app.can_see_internal(study uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(app.my_role(study) in ('crc', 'pi', 'site_monitor', 'site_qm'), false)
      or app.is_crc_lead();
$$;

-- Read: members, or the CRC lead for oversight (T23).
create policy studies_select on public.studies
  for select to authenticated
  using (app.is_active() and (app.my_role(id) is not null or app.is_crc_lead()));

-- Create: the CRC lead only, as themselves (T18). The new row has no id to pass to
-- app.is_archived yet, so the archive rule is checked on its status (T25).
create policy studies_insert_crc_lead on public.studies
  for insert to authenticated
  with check (app.is_crc_lead() and created_by = auth.uid() and status <> 'archived');

-- memberships: RLS on, no policies yet (deny-all until AC2). app.my_role reads them as definer.
