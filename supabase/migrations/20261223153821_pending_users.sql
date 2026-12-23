-- Pending sign-ups with their email address, so that the CRC lead can verify who asks for
-- access before approving (AC1, T18; docs/access-matrix.md).
--
-- Email addresses live in auth.users only. This function is the one way to read them in the
-- app: for the active CRC lead, and for pending accounts only. The profiles policies and
-- columns stay as they are. Everyone else gets no rows.
--
-- In schema public, unlike the other helpers, because the app calls it through the Data API.
-- Definer: authenticated has no rights on auth.users.
create or replace function public.pending_users()
returns table (id uuid, display_name text, email text, created_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.display_name, u.email::text, p.created_at
  from public.profiles p
  join auth.users u on u.id = p.id
  where p.status = 'pending' and app.is_crc_lead()
  order by p.created_at, p.id;
$$;

revoke execute on function public.pending_users() from public, anon;
grant execute on function public.pending_users() to authenticated;
