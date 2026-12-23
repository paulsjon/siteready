-- Member names: who reads whose profile (docs/access-matrix.md, decision 11). Read rights
-- only; profiles_select (own profile, CRC lead) stays as it is.
--
-- A policy opens whole rows: status, is_crc_lead and created_at are readable with the name
-- (accepted by Jon, 2026-12-23). Before adding a column to profiles, decide whether
-- co-members may read it; team_names.test.sql fails until then.

-- ---------------------------------------------------------------------------
-- Helpers. Definer: most roles read only their own membership row. They answer yes or no
-- for the caller, so memberships and roles stay hidden.
-- ---------------------------------------------------------------------------

-- The caller is active and shares at least one study with this person. The person's own
-- account status does not matter: signatures of former members stay attributable.
create or replace function app.shares_study(member uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select app.is_active() and exists (
    select 1
    from public.memberships mine
    join public.memberships theirs on theirs.study_id = mine.study_id
    where mine.user_id = auth.uid() and theirs.user_id = member
  );
$$;

-- The caller is active and CRC of at least one study.
create or replace function app.is_any_study_crc()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select app.is_active() and exists (
    select 1 from public.memberships m
    where m.user_id = auth.uid() and m.role = 'crc'
  );
$$;

revoke execute on function app.shares_study(uuid), app.is_any_study_crc() from public, anon;
grant execute on function app.shares_study(uuid), app.is_any_study_crc() to authenticated;

-- ---------------------------------------------------------------------------
-- Policies
-- ---------------------------------------------------------------------------

-- Members of the caller's studies, whatever their account status.
create policy profiles_select_co_members on public.profiles
  for select to authenticated
  using (app.shares_study(id));

-- Directory for study CRCs, who add the members of their studies (T24): active users only.
create policy profiles_select_directory on public.profiles
  for select to authenticated
  using (status = 'active' and app.is_any_study_crc());

-- ---------------------------------------------------------------------------
-- Sign-up without a name: a neutral name instead of the email address, which others could
-- now read. Existing profiles are corrected too.
-- ---------------------------------------------------------------------------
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
    coalesce(
      nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''),
      'Unnamed user ' || left(new.id::text, 8)
    )
  );
  return new;
end;
$$;

update public.profiles p
set display_name = 'Unnamed user ' || left(p.id::text, 8)
from auth.users u
where u.id = p.id and p.display_name = u.email;
