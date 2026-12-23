-- AC5 sign-offs (T09, T10, T14, T20, T21, T22): who signs what, in which order, and what
-- voids a sign-off (docs/access-matrix.md, docs/data-model.md).
--
-- Order of checks on insert, set by Postgres: policy (42501, wrong person), unique index
-- (23505, signed already), after trigger (23514, wrong order, kind or version). A caller
-- without the right to sign therefore learns nothing about the record.

-- ---------------------------------------------------------------------------
-- signoffs: signing records
-- ---------------------------------------------------------------------------

create unique index signoffs_one_active_idx
  on public.signoffs (record_id, kind, signer_id)
  where voided_at is null;

-- Not granted: signer_id, signed_at, voided_at. Nobody signs for others or backdates.
grant insert (record_id, kind) on public.signoffs to authenticated;

-- The person who may give this kind of signature. The subquery runs with the caller's
-- rights, so only readable records can be signed; app.my_role is null for non-members
-- and inactive accounts.
create policy signoffs_insert on public.signoffs
  for insert to authenticated
  with check (
    signer_id = auth.uid()
    and exists (
      select 1
      from public.records r
      where r.id = signoffs.record_id
        and not app.is_archived(r.study_id)
        and app.my_role(r.study_id) is not null
        and case signoffs.kind
              when 'owner'               then r.owner_id = auth.uid()
              when 'delegation_member'   then r.owner_id = auth.uid()
              when 'delegation_creator'  then app.my_role(r.study_id) = 'crc'
              when 'delegation_approver' then app.my_role(r.study_id) = 'pi'
              when 'ip_closure'          then app.my_role(r.study_id) = 'pharmacist'
            end
    )
  );

-- Version, kind and delegation order. `for share` waits for a new version being saved at
-- the same moment, so a version that is just being superseded cannot be signed.
create or replace function app.check_signoff()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  rec public.records;
begin
  select r.* into rec from public.records r where r.id = new.record_id for share;

  if not rec.is_current then
    raise exception 'only the current version of a record can be signed' using errcode = '23514';
  end if;

  if not (
    case
      when rec.record_type = 'delegation_entry'
        then new.kind in ('delegation_creator', 'delegation_member', 'delegation_approver')
      when rec.record_class = 'personal'  then new.kind = 'owner'
      when rec.record_class = 'shared_ip' then new.kind = 'ip_closure'
      else false
    end
  ) then
    raise exception 'this kind of sign-off does not fit the record' using errcode = '23514';
  end if;

  if new.kind in ('delegation_member', 'delegation_approver') and not exists (
    select 1 from public.signoffs s
    where s.record_id = new.record_id and s.kind = 'delegation_creator' and s.voided_at is null
  ) then
    raise exception 'the CRC must sign the delegation entry as creator first' using errcode = '23514';
  end if;

  if new.kind = 'delegation_approver' and not exists (
    select 1 from public.signoffs s
    where s.record_id = new.record_id and s.kind = 'delegation_member' and s.voided_at is null
  ) then
    raise exception 'the member must acknowledge the delegation entry before the PI approves it'
      using errcode = '23514';
  end if;

  return null;
end;
$$;

create trigger check_signoff
  after insert on public.signoffs
  for each row execute function app.check_signoff();

-- ---------------------------------------------------------------------------
-- readiness_signoffs: the PI signs study readiness
-- ---------------------------------------------------------------------------

create unique index readiness_signoffs_one_active_idx
  on public.readiness_signoffs (study_id, signed_by)
  where voided_at is null;

create policy readiness_signoffs_select on public.readiness_signoffs
  for select to authenticated
  using (app.is_active() and (app.my_role(study_id) is not null or app.is_crc_lead()));

-- Not granted: signed_by, signed_at, voided_at.
grant insert (study_id) on public.readiness_signoffs to authenticated;

create policy readiness_signoffs_insert_pi on public.readiness_signoffs
  for insert to authenticated
  with check (
    signed_by = auth.uid()
    and app.my_role(study_id) = 'pi'
    and not app.is_archived(study_id)
  );

-- ---------------------------------------------------------------------------
-- Voiding (T14). Definer: nobody has update rights on sign-offs, these triggers are the
-- only way `voided_at` is set. After triggers run once the change has passed its
-- policies, so a refused change voids nothing.
-- ---------------------------------------------------------------------------

-- A new version voids the sign-offs of the version it supersedes.
create or replace function app.void_record_signoffs()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.signoffs
  set voided_at = now()
  where record_id = new.supersedes_id and voided_at is null;
  return null;
end;
$$;

create trigger void_record_signoffs
  after insert on public.records
  for each row when (new.supersedes_id is not null)
  execute function app.void_record_signoffs();

-- Voids the readiness sign-off of the study the changed row belongs to.
create or replace function app.void_readiness()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  study uuid;
begin
  if tg_table_name = 'studies' then
    study := new.id;
  else
    study := new.study_id;
  end if;

  update public.readiness_signoffs
  set voided_at = now()
  where study_id = study and voided_at is null;
  return null;
end;
$$;

create trigger void_readiness_on_record
  after insert on public.records
  for each row execute function app.void_readiness();

-- Only roles that need personal records change what is required (same roles as
-- app.required_owners); a site QM or sponsor CRA does not.
create trigger void_readiness_on_member_added
  after insert on public.memberships
  for each row
  when (new.role in ('crc', 'pi', 'study_staff', 'pharmacist', 'site_monitor'))
  execute function app.void_readiness();

create trigger void_readiness_on_member_changed
  after update on public.memberships
  for each row
  when (
    old.* is distinct from new.*
    and (
      old.role in ('crc', 'pi', 'study_staff', 'pharmacist', 'site_monitor')
      or new.role in ('crc', 'pi', 'study_staff', 'pharmacist', 'site_monitor')
    )
  )
  execute function app.void_readiness();

create trigger void_readiness_on_rule_changed
  after update on public.validity_rules
  for each row
  when (old.* is distinct from new.*)
  execute function app.void_readiness();

-- Archiving keeps the last sign-off active: nobody can sign again in an archived study.
create trigger void_readiness_on_status_changed
  after update on public.studies
  for each row
  when (old.status is distinct from new.status and new.status <> 'archived')
  execute function app.void_readiness();

-- ---------------------------------------------------------------------------
-- validity_rules: nobody can sign a shared study record, so no rule may ask for it.
-- ---------------------------------------------------------------------------
create or replace function app.check_needs_signoff()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (
    select 1 from public.record_types rt
    where rt.code = new.record_type and rt.class = 'shared_study'
  ) then
    raise exception 'shared study records cannot need a sign-off' using errcode = '23514';
  end if;
  return null;
end;
$$;

create trigger check_needs_signoff
  after insert or update on public.validity_rules
  for each row when (new.needs_signoff)
  execute function app.check_needs_signoff();

-- Trigger functions are never called directly.
revoke execute on function
  app.check_signoff(), app.void_record_signoffs(), app.void_readiness(), app.check_needs_signoff()
from public, anon;
