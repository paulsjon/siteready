-- AC2 study set-up (T15, T23, T24): who reads and changes memberships, study status
-- and validity rules (docs/access-matrix.md).
--
-- Update policies pair a wide `using` (every row the caller can read) with a strict
-- `with check`: a refused change of a visible row raises 42501 instead of silently
-- touching 0 rows. Rows the caller cannot read stay hidden (0 rows, no error).
--
-- app.my_role, app.member_role and app.is_archived are `stable`: inside a policy they
-- see the data as it was before the statement. Hence the explicit
-- `user_id <> auth.uid()`: a CRC changing their own role is still CRC to app.my_role.

-- A member's stored role in a study, or null. Lets `with check`, which only sees the
-- new row, refuse changes to a row that is a CRC's before the update.
create or replace function app.member_role(study uuid, member uuid)
returns public.study_role
language sql
stable
security definer
set search_path = ''
as $$
  select m.role
  from public.memberships m
  where m.study_id = study and m.user_id = member;
$$;

revoke execute on function app.member_role(uuid, uuid) from public, anon;
grant execute on function app.member_role(uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- memberships
-- ---------------------------------------------------------------------------

-- Read: CRC and PI the whole study, everyone else their own row, the CRC lead all (T23).
create policy memberships_select on public.memberships
  for select to authenticated
  using (
    app.is_active()
    and (
      user_id = auth.uid()
      or app.my_role(study_id) in ('crc', 'pi')
      or app.is_crc_lead()
    )
  );

-- Add: the study CRC adds everyone but a CRC, the CRC lead adds only a CRC (T24);
-- nobody adds themselves (T15). `added_by` is not granted: it always comes from its default.
grant insert (study_id, user_id, role) on public.memberships to authenticated;

create policy memberships_insert on public.memberships
  for insert to authenticated
  with check (
    user_id <> auth.uid()
    and added_by = auth.uid()
    and not app.is_archived(study_id)
    and (
      (app.my_role(study_id) = 'crc' and role <> 'crc')
      or (app.is_crc_lead() and role = 'crc')
    )
  );

-- Change role: the study CRC only, never their own row (T15), never from or to CRC (T24).
grant update (role) on public.memberships to authenticated;

create policy memberships_update_crc on public.memberships
  for update to authenticated
  using (
    app.is_active()
    and (
      user_id = auth.uid()
      or app.my_role(study_id) in ('crc', 'pi')
      or app.is_crc_lead()
    )
  )
  with check (
    user_id <> auth.uid()
    and app.my_role(study_id) = 'crc'
    and app.member_role(study_id, user_id) <> 'crc'
    and role <> 'crc'
    and not app.is_archived(study_id)
  );

-- ---------------------------------------------------------------------------
-- studies: status only; code and title are not granted
-- ---------------------------------------------------------------------------

-- The archive check reads the old status: the CRC can archive a study, nobody can reopen it.
grant update (status) on public.studies to authenticated;

create policy studies_update_crc on public.studies
  for update to authenticated
  using (app.is_active() and (app.my_role(id) is not null or app.is_crc_lead()))
  with check (app.my_role(id) = 'crc' and not app.is_archived(id));

-- ---------------------------------------------------------------------------
-- validity_rules: no insert, app.seed_validity_rules creates one rule per record type
-- ---------------------------------------------------------------------------

create policy validity_rules_select on public.validity_rules
  for select to authenticated
  using (app.is_active() and (app.my_role(study_id) is not null or app.is_crc_lead()));

grant update (required_in, validity_days, tier, needs_signoff) on public.validity_rules to authenticated;

create policy validity_rules_update_crc on public.validity_rules
  for update to authenticated
  using (app.is_active() and (app.my_role(study_id) is not null or app.is_crc_lead()))
  with check (app.my_role(study_id) = 'crc' and not app.is_archived(study_id));
