-- The demo world as sorted text, one line per fact, without ids and timestamps. Read-only.
-- Compares supabase/seed.sql with scripts/seed-demo.mjs on the local stack:
--   supabase db query --agent no --file scripts/demo-snapshot.sql > snapshot.txt
-- Not included, because the script cannot set them: when a check was made or a sign-off given.
with people as (
  select u.id, split_part(u.email, '@', 1) as handle, u.email,
         u.email_confirmed_at is not null as confirmed
  from auth.users u
),
lines as (
  select concat_ws(' | ', 'user', h.email, p.display_name, p.status, 'lead=' || p.is_crc_lead, 'confirmed=' || h.confirmed) as line
  from public.profiles p
  join people h on h.id = p.id

  union all
  select concat_ws(' | ', 'study', s.code, s.title, s.status, 'by ' || h.handle)
  from public.studies s
  join people h on h.id = s.created_by

  union all
  select concat_ws(' | ', 'member', s.code, h.handle, m.role, 'by ' || a.handle)
  from public.memberships m
  join public.studies s on s.id = m.study_id
  join people h on h.id = m.user_id
  join people a on a.id = m.added_by

  union all
  select concat_ws(' | ', 'rule', s.code, v.record_type, v.required_in::text, 'days=' || coalesce(v.validity_days::text, '-'),
                   'tier=' || v.tier, 'signoff=' || v.needs_signoff)
  from public.validity_rules v
  join public.studies s on s.id = v.study_id

  union all
  select concat_ws(' | ', 'record', s.code, r.record_type, r.version_label, 'owner=' || coalesce(o.handle, '-'),
                   'protocol=' || coalesce(p.version_label, '-'), 'from=' || coalesce(r.effective_on::text, '-'),
                   'to=' || coalesce(r.expires_on::text, '-'), r.storage_location, 'state=' || coalesce(r.state, '-'),
                   'replaces=' || coalesce(old.version_label, '-'), 'current=' || r.is_current, 'by ' || c.handle)
  from public.records r
  join public.studies s on s.id = r.study_id
  join people c on c.id = r.created_by
  left join people o on o.id = r.owner_id
  left join public.records p on p.id = r.protocol_record_id
  left join public.records old on old.id = r.supersedes_id

  union all
  select concat_ws(' | ', 'signoff', r.version_label, g.kind, h.handle, 'void=' || (g.voided_at is not null))
  from public.signoffs g
  join public.records r on r.id = g.record_id
  join people h on h.id = g.signer_id

  union all
  select concat_ws(' | ', 'check', r.version_label, h.handle, coalesce(c.note, '-'))
  from public.internal_checks c
  join public.records r on r.id = c.record_id
  join people h on h.id = c.checked_by

  union all
  select concat_ws(' | ', 'readiness signoff', s.code, h.handle)
  from public.readiness_signoffs g
  join public.studies s on s.id = g.study_id
  join people h on h.id = g.signed_by

  union all
  select concat_ws(' | ', 'board', s.code, i.record_type, 'owner=' || coalesce(o.handle, '-'), 'tier=' || i.tier, i.state,
                   'lost=' || round(i.lost_weight, 1))
  from public.readiness_items i
  join public.studies s on s.id = i.study_id
  left join people o on o.id = i.owner_id

  -- app.study_readiness answers members only; this is the same formula.
  union all
  select concat_ws(' | ', 'board total', s.code, round(100 * (1 - sum(i.lost_weight) / sum(i.tier)), 1) || ' %',
                   count(*) filter (where i.state not in ('ok', 'expiring')) || ' gaps',
                   'critical=' || bool_or(i.tier = 3 and i.state not in ('ok', 'expiring')))
  from public.readiness_items i
  join public.studies s on s.id = i.study_id
  group by s.code
)
select line from lines order by line collate "C";
