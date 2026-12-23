-- AC8 lifecycle: the study status only moves forward, and IP return or destruction is one
-- item on the board (docs/spec.md, docs/data-model.md).

-- ---------------------------------------------------------------------------
-- Study status: feasibility, start_up, active, close_out, archived, one step at a time;
-- feasibility may also go straight to archived (not pursued). After update: callers
-- without the right to change the status, and everyone in an archived study, get 42501
-- from the policy first. Applies to every caller.
-- ---------------------------------------------------------------------------
create or replace function app.check_study_status()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (old.status::text, new.status::text) not in (
    ('feasibility', 'start_up'),
    ('feasibility', 'archived'),
    ('start_up',    'active'),
    ('active',      'close_out'),
    ('close_out',   'archived')
  ) then
    raise exception 'the study status cannot change from % to %', old.status, new.status
      using errcode = '23514';
  end if;
  return null;
end;
$$;

revoke execute on function app.check_study_status() from public, anon;

create trigger check_study_status
  after update on public.studies
  for each row when (old.status is distinct from new.status)
  execute function app.check_study_status();

-- ---------------------------------------------------------------------------
-- Items: as in ac4_readiness, plus the last step (`ranked` and the final where). Same
-- columns, so the view is replaced in place and keeps its grants.
-- ---------------------------------------------------------------------------
create or replace view public.readiness_items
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
),
ranked as (
  -- IP return or destruction: 1 is the type in the better state, ip_return if equal.
  -- Only types the study requires are here. Other items are not compared.
  select i.*,
         case when i.record_type in ('ip_return', 'ip_destruction') then
           row_number() over (
             partition by i.study_id, i.record_type in ('ip_return', 'ip_destruction')
             order by array_position(array['ok', 'expiring', 'unsigned', 'outdated', 'missing'], i.state),
                      i.record_type = 'ip_return' desc
           )
         end as alternative
  from items i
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
from ranked i
where i.alternative is null or i.alternative = 1;
