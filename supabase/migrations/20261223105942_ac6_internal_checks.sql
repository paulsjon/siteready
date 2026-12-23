-- AC6 internal checks (T08, T16, T17): the site monitor's checks before a CRA visit, seen
-- by site roles only (docs/access-matrix.md, docs/data-model.md). Append-only: no update
-- or delete grant or policy.

-- ---------------------------------------------------------------------------
-- Read: CRC, PI, site monitor, site QM and the CRC lead. Never study staff, pharmacist or
-- sponsor CRA, not even checks on their own records (T04, T08).
-- ---------------------------------------------------------------------------
create policy internal_checks_select on public.internal_checks
  for select to authenticated
  using (
    exists (
      select 1 from public.records r
      where r.id = internal_checks.record_id and app.can_see_internal(r.study_id)
    )
  );

-- ---------------------------------------------------------------------------
-- Record a check
-- ---------------------------------------------------------------------------

-- Not granted: checked_by, checked_at. Nobody checks for others or backdates.
grant insert (record_id, note) on public.internal_checks to authenticated;

-- Nobody checks their own records (T17): the site monitor checks all others (shared records
-- have no owner), the site QM only those of the study's site monitors. app.member_role,
-- because the site QM reads only their own membership row.
create policy internal_checks_insert on public.internal_checks
  for insert to authenticated
  with check (
    checked_by = auth.uid()
    and exists (
      select 1 from public.records r
      where r.id = internal_checks.record_id
        and not app.is_archived(r.study_id)
        and (
          (app.my_role(r.study_id) = 'site_monitor' and r.owner_id is distinct from auth.uid())
          or (app.my_role(r.study_id) = 'site_qm' and app.member_role(r.study_id, r.owner_id) = 'site_monitor')
        )
    )
  );

-- Only the current version. After insert: callers without the right to check get 42501
-- from the policy first. `for share` waits for a new version being saved at the same
-- moment, as in app.check_signoff.
create or replace function app.check_internal_check()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_version boolean;
begin
  select r.is_current into current_version
  from public.records r
  where r.id = new.record_id
  for share;

  if not current_version then
    raise exception 'only the current version of a record can be checked' using errcode = '23514';
  end if;
  return null;
end;
$$;

revoke execute on function app.check_internal_check() from public, anon;

create trigger check_internal_check
  after insert on public.internal_checks
  for each row execute function app.check_internal_check();

-- ---------------------------------------------------------------------------
-- Panel on the readiness board: every current record with the latest check on this version.
-- The view needs its own filter: study staff, pharmacist and sponsor CRA read the records
-- and would otherwise get rows without a check.
-- ---------------------------------------------------------------------------
create view public.internal_check_panel
with (security_invoker = true)
as
select
  r.study_id,
  r.id as record_id,
  r.record_type,
  r.owner_id,
  r.version_label,
  latest.checked_by,
  latest.checked_at,
  latest.note
from public.records r
left join lateral (
  select c.checked_by, c.checked_at, c.note
  from public.internal_checks c
  where c.record_id = r.id
  order by c.checked_at desc, c.id
  limit 1
) latest on true
where r.is_current and app.can_see_internal(r.study_id);

revoke all on public.internal_check_panel from anon, authenticated;
grant select on public.internal_check_panel to authenticated;
