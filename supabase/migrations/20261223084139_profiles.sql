-- Profiles: one per auth user, created pending on sign-up (AC1).
-- Only the CRC lead changes `status` or `is_crc_lead` (T02, T18).

create table public.profiles (
  id           uuid primary key references auth.users (id) on delete restrict,
  display_name text not null,
  status       public.account_status not null default 'pending',
  is_crc_lead  boolean not null default false,
  created_at   timestamptz not null default now()
);

alter table public.profiles enable row level security;

-- Caller's profile is active.
create or replace function app.is_active()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.status = 'active'
  );
$$;

-- Caller is the site CRC lead (and active).
create or replace function app.is_crc_lead()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.status = 'active' and p.is_crc_lead
  );
$$;

-- Sign-up: every new auth user gets a pending profile.
create or replace function app.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    coalesce(nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''), new.email, new.id::text)
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function app.handle_new_user();

-- Refuse approval and CRC-lead changes with 42501 even when RLS hides the row
-- (an RLS-filtered update would silently touch 0 rows). Security invoker on
-- purpose: `current_user` is the caller's role. postgres and service_role pass
-- (fixture, bootstrap of the first CRC lead).
create or replace function app.guard_profile_admin()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') and not app.is_crc_lead() then
    raise exception 'only the CRC lead may change account status or CRC lead'
      using errcode = '42501';
  end if;
  return null;
end;
$$;

create trigger guard_profile_admin
  before update of status, is_crc_lead on public.profiles
  for each statement execute function app.guard_profile_admin();

-- Read: own profile, or the CRC lead (approves sign-ups). Co-member reads come with the Team screen.
create policy profiles_select on public.profiles
  for select to authenticated
  using (id = auth.uid() or app.is_crc_lead());

-- Update: the CRC lead only (column grants limit it to status and is_crc_lead).
create policy profiles_update_crc_lead on public.profiles
  for update to authenticated
  using (app.is_crc_lead())
  with check (app.is_crc_lead());
