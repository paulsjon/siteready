-- AC4 readiness board: items with all states and weights, one summary for everyone in the
-- study, and the data rules the board relies on (docs/spec.md, docs/data-model.md).

-- ---------------------------------------------------------------------------
-- Data rules on records. Check constraints and after triggers run after the insert
-- policies, so callers without write access get 42501 and learn nothing from them.
-- ---------------------------------------------------------------------------

-- Trainings and ethics approvals cover one protocol version; other types have no link.
alter table public.records
  add constraint records_protocol_link
  check ((record_type in ('ethics_approval', 'protocol_training')) = (protocol_record_id is not null));

-- Excursions are open or closed; other types have no state. `coalesce`, because a check
-- that evaluates to null passes.
alter table public.records
  add constraint records_state
  check (
    case when record_type = 'ip_excursion'
      then coalesce(state in ('open', 'closed'), false)
      else state is null
    end
  );

-- The linked record is a protocol of the same study.
create or replace function app.check_protocol_link()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.records p
    where p.id = new.protocol_record_id
      and p.study_id = new.study_id
      and p.record_type = 'protocol'
  ) then
    raise exception 'the protocol link must point to a protocol of the same study'
      using errcode = '23514';
  end if;
  return null;
end;
$$;

create trigger check_protocol_link
  after insert on public.records
  for each row when (new.protocol_record_id is not null)
  execute function app.check_protocol_link();

-- ---------------------------------------------------------------------------
-- Sign-offs: whoever can read the record can read its sign-offs. The subquery runs with
-- the caller's rights, so records_select decides. Writes come with AC5.
-- ---------------------------------------------------------------------------
create policy signoffs_select on public.signoffs
  for select to authenticated
  using (exists (select 1 from public.records r where r.id = record_id));

-- ---------------------------------------------------------------------------
-- Items
-- ---------------------------------------------------------------------------

-- Members who need personal records. Definer: site monitor, site QM and sponsor CRA read
-- all personal records but only their own membership row. readiness_items decides which
-- owners the caller sees; schema `app` is not exposed through the Data API.
create or replace function app.required_owners(study uuid)
returns table (user_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select m.user_id
  from public.memberships m
  where m.study_id = study
    and m.role in ('crc', 'pi', 'study_staff', 'pharmacist', 'site_monitor');
$$;

-- Dropped and recreated: a view cannot change column types or order in place.
drop view public.readiness_summary;
drop view public.readiness_items;

-- Security invoker: the caller's RLS decides which studies, rules, records and sign-offs
-- are read. Personal items, missing ones included, follow the read rights on personal
-- records (same roles as records_select). app.study_readiness reads this view as its
-- owner and then gets every item: current_user is not an API role there.
create view public.readiness_items
with (security_invoker = true)
as
with rules as (
  select s.id as study_id, vr.record_type, rt.class as record_class,
         vr.tier, vr.validity_days, vr.needs_signoff
  from public.studies s
  join public.validity_rules vr on vr.study_id = s.id and s.status = any (vr.required_in)
  join public.record_types rt on rt.code = vr.record_type
  where vr.record_type <> 'ip_excursion'
),
required as (
  select ru.*, null::uuid as owner_id
  from rules ru
  where ru.record_class <> 'personal'
  union all
  select ru.*, o.user_id
  from rules ru
  cross join lateral app.required_owners(ru.study_id) o
  where ru.record_class = 'personal'
    and (
      current_user not in ('anon', 'authenticated')
      or o.user_id = auth.uid()
      or app.is_crc_lead()
      or app.my_role(ru.study_id) in ('crc', 'pi', 'site_monitor', 'site_qm', 'sponsor_cra')
    )
),
items as (
  select q.study_id, q.record_type, q.owner_id, worst.record_id, q.tier,
         coalesce(worst.state, 'missing') as state
  from required q
  left join lateral (
    -- One row per current record; several only for multi-instance types, then the worst.
    select c.record_id, c.state
    from (
      select
        r.id as record_id,
        r.created_at,
        case
          when v.valid_until < current_date then 'outdated'
          when q.validity_days is not null and r.effective_on is null then 'outdated'
          when r.protocol_record_id is not null and not exists (
            select 1 from public.records p where p.id = r.protocol_record_id and p.is_current
          ) then 'outdated'
          when q.needs_signoff and not (
            case when r.record_type = 'delegation_entry'
              then (
                select count(distinct g.kind) = 3
                from public.signoffs g
                where g.record_id = r.id and g.voided_at is null
                  and g.kind in ('delegation_creator', 'delegation_member', 'delegation_approver')
              )
              else exists (
                select 1 from public.signoffs g
                where g.record_id = r.id and g.voided_at is null
                  and g.kind = (case when q.record_class = 'shared_ip' then 'ip_closure' else 'owner' end)::public.signoff_kind
              )
            end
          ) then 'unsigned'
          when v.valid_until <= current_date + 30 then 'expiring'
          else 'ok'
        end as state
      from public.records r
      -- Last valid day: the earlier of the two; `least` ignores nulls.
      cross join lateral (
        select least(r.expires_on, r.effective_on + q.validity_days) as valid_until
      ) v
      where r.study_id = q.study_id
        and r.record_type = q.record_type
        and r.owner_id is not distinct from q.owner_id
        and r.is_current
    ) c
    order by array_position(array['outdated', 'unsigned', 'expiring', 'ok'], c.state), c.created_at desc
    limit 1
  ) worst on true

  union all

  -- Open excursions are gaps in any study status, one item each.
  select r.study_id, r.record_type, null::uuid, r.id, vr.tier, 'open'
  from public.records r
  join public.validity_rules vr on vr.study_id = r.study_id and vr.record_type = r.record_type
  where r.record_type = 'ip_excursion' and r.is_current and r.state = 'open'
)
select
  i.study_id,
  i.record_type,
  i.owner_id,
  i.record_id,
  i.tier,
  i.state,
  case
    when i.state in ('missing', 'outdated', 'open') then i.tier::numeric
    when i.state = 'unsigned' then i.tier / 2.0
    else 0::numeric
  end as lost_weight
from items i;

-- ---------------------------------------------------------------------------
-- Summary: the same figure for every member of the study and the CRC lead
-- ---------------------------------------------------------------------------

-- Definer: counts all items, also those the caller may not see one by one. Hence the
-- check on the caller first (app.my_role is null for non-members and inactive accounts).
-- Readiness = 1 - lost weight / required weight. No required items: no row.
create or replace function app.study_readiness(study uuid)
returns table (readiness_pct numeric, gap_count bigint, critical_gap boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select
    round(100 * (1 - sum(i.lost_weight) / sum(i.tier)), 1),
    count(*) filter (where i.state not in ('ok', 'expiring')),
    bool_or(i.tier = 3 and i.state not in ('ok', 'expiring'))
  from public.readiness_items i
  where i.study_id = study
    and (app.my_role(study) is not null or app.is_crc_lead())
  having count(*) > 0;
$$;

create view public.readiness_summary
with (security_invoker = true)
as
select s.id as study_id, r.readiness_pct, r.gap_count, r.critical_gap
from public.studies s
cross join lateral app.study_readiness(s.id) r;

-- ---------------------------------------------------------------------------
-- Grants. anon gets nothing (T01).
-- ---------------------------------------------------------------------------
revoke execute on function
  app.check_protocol_link(), app.required_owners(uuid), app.study_readiness(uuid)
from public, anon;
grant execute on function app.required_owners(uuid), app.study_readiness(uuid) to authenticated;

revoke all on public.readiness_items, public.readiness_summary from anon, authenticated;
grant select on public.readiness_items, public.readiness_summary to authenticated;
