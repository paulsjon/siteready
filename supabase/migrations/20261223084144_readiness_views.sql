-- Readiness board views, first version. Security invoker: the caller's RLS applies.
-- For now: one row per rule required for the study's current status, state missing
-- (no current record) or ok. Outdated, unsigned, expiring, per-member personal
-- records and open excursions come with AC4 (docs/spec.md, risk weighting).

create view public.readiness_items
with (security_invoker = true)
as
select
  s.id           as study_id,
  vr.record_type,
  cur.id         as record_id,
  vr.tier,
  case when cur.id is null then 'missing' else 'ok' end as state,
  case when cur.id is null then vr.tier else 0 end      as lost_weight
from public.studies s
join public.validity_rules vr
  on vr.study_id = s.id and s.status = any (vr.required_in)
left join lateral (
  select r.id
  from public.records r
  where r.study_id = s.id and r.record_type = vr.record_type and r.is_current
  order by r.created_at desc
  limit 1
) cur on true;

-- Readiness = 1 - lost weight / required weight; critical-gap flag on any tier-3 gap.
create view public.readiness_summary
with (security_invoker = true)
as
select
  i.study_id,
  round(100 * (1 - sum(i.lost_weight)::numeric / nullif(sum(i.tier), 0)), 1) as readiness_pct,
  count(*) filter (where i.state in ('missing', 'outdated', 'unsigned'))      as gap_count,
  coalesce(bool_or(i.tier = 3 and i.state in ('missing', 'outdated', 'unsigned')), false) as critical_gap
from public.readiness_items i
group by i.study_id;
