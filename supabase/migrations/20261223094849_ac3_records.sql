-- AC3 records (T11, T12, T13, T19): who reads and creates records, versioning by new
-- rows, one current record per single-instance type (docs/access-matrix.md, docs/data-model.md).
--
-- Order of checks on insert, set by Postgres:
--   1. before trigger prepare_record    copies type settings, supersedes the old version
--   2. insert policies                  42501
--   3. check constraint                 23514
--   4. unique index                     23505
--   5. after trigger check_record_owner 23514
-- The owner rules run after the policies on purpose: a caller who may not write must not
-- learn from the error code who is a member of the study.

-- ---------------------------------------------------------------------------
-- Columns
-- ---------------------------------------------------------------------------

alter table public.record_types
  add column multi_instance boolean not null default false;

update public.record_types
set multi_instance = true
where code in ('ip_shipment_receipt', 'ip_excursion', 'ip_return', 'ip_destruction');

-- Copied from record_types by app.prepare_record, never supplied by the client: policies,
-- check and index then need no lookup (an index cannot do one).
alter table public.records
  add column record_class   public.record_class,
  add column multi_instance boolean;

update public.records r
set record_class = rt.class, multi_instance = rt.multi_instance
from public.record_types rt
where rt.code = r.record_type;

alter table public.records
  alter column record_class   set not null,
  alter column multi_instance set not null;

-- Personal records have an owner, shared study and IP records have none.
alter table public.records
  add constraint records_owner_matches_class
  check ((record_class = 'personal') = (owner_id is not null));

-- `nulls not distinct`: shared records have no owner, and two of them must still collide.
create unique index records_one_current_idx
  on public.records (study_id, record_type, owner_id) nulls not distinct
  where is_current and not multi_instance;

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------

-- Copies the type settings and supersedes the old version. Definer: nobody has update
-- rights on records, this trigger is the only way `is_current` changes.
--
-- It runs before the insert policies and sees every row, so an API caller must first be
-- the role that writes the old row's class in its study; everyone else gets the same
-- 42501, whether the row exists or not. The caller is recognised by the `role` setting:
-- current_user is the function owner here. Other roles (postgres: fixture, bootstrap) pass.
-- If a policy refuses the new row afterwards, the change to the old row rolls back with it.
create or replace function app.prepare_record()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_row public.records;
begin
  select rt.class, rt.multi_instance
  into new.record_class, new.multi_instance
  from public.record_types rt
  where rt.code = new.record_type;

  if new.supersedes_id is null then
    return new;
  end if;

  select r.* into old_row from public.records r where r.id = new.supersedes_id;

  if current_setting('role', true) in ('anon', 'authenticated')
     and app.my_role(old_row.study_id) is distinct from
         (case when old_row.record_class = 'shared_ip' then 'pharmacist' else 'crc' end)::public.study_role
  then
    raise exception 'not allowed to supersede this record' using errcode = '42501';
  end if;

  if old_row.id is null
     or new.study_id is distinct from old_row.study_id
     or new.record_type is distinct from old_row.record_type
     or new.owner_id is distinct from old_row.owner_id
  then
    raise exception 'a new version must have the same study, record type and owner as the record it supersedes'
      using errcode = '42501';
  end if;

  -- One statement, so two simultaneous new versions cannot both supersede the same row.
  update public.records r set is_current = false where r.id = old_row.id and r.is_current;
  if not found then
    raise exception 'only the current version of a record can be superseded' using errcode = '23514';
  end if;

  return new;
end;
$$;

create trigger prepare_record
  before insert on public.records
  for each row execute function app.prepare_record();

-- The owner of a personal record is a site member of the study; the sponsor CRA is external
-- and has no personal records. After insert: runs only once the policies have passed.
create or replace function app.check_record_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if coalesce(app.member_role(new.study_id, new.owner_id), 'sponsor_cra') = 'sponsor_cra' then
    raise exception 'the owner of a personal record must be a site member of the study'
      using errcode = '23514';
  end if;
  return null;
end;
$$;

create trigger check_record_owner
  after insert on public.records
  for each row when (new.owner_id is not null)
  execute function app.check_record_owner();

-- ---------------------------------------------------------------------------
-- Policies and grants. No update or delete, for anyone (T13).
-- ---------------------------------------------------------------------------

-- Read: study staff and pharmacist see personal records only if they own them; the other
-- roles of the study see all its records; the CRC lead sees all studies (T23).
create policy records_select on public.records
  for select to authenticated
  using (
    app.is_active()
    and (
      app.is_crc_lead()
      or app.my_role(study_id) in ('crc', 'pi', 'site_monitor', 'site_qm', 'sponsor_cra')
      or (
        app.my_role(study_id) in ('study_staff', 'pharmacist')
        and (record_class <> 'personal' or owner_id = auth.uid())
      )
    )
  );

-- Not granted: id, created_by, created_at, is_current, record_class, multi_instance.
grant insert (
  study_id, record_type, owner_id, version_label, protocol_record_id,
  effective_on, expires_on, storage_location, state, supersedes_id
) on public.records to authenticated;

-- The CRC: shared study records and personal records, their own included (T12, T19).
create policy records_insert_crc on public.records
  for insert to authenticated
  with check (
    created_by = auth.uid()
    and app.my_role(study_id) = 'crc'
    and record_class in ('shared_study', 'personal')
    and not app.is_archived(study_id)
  );

-- The pharmacist: IP records only (T11).
create policy records_insert_pharmacist on public.records
  for insert to authenticated
  with check (
    created_by = auth.uid()
    and app.my_role(study_id) = 'pharmacist'
    and record_class = 'shared_ip'
    and not app.is_archived(study_id)
  );
