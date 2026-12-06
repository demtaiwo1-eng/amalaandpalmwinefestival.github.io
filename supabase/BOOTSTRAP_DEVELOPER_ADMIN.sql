-- Developer administrator bootstrap for the dedicated Amala & Palmwine Festival project.
-- Run in Supabase SQL Editor only after demtaiwo1@gmail.com has registered
-- and completed email verification. Never put this script in browser code.
-- This script does not create an auth user, set credentials, or grant the owner role.

begin;

do $apf$
declare
  v_user_id uuid;
  v_confirmed_at timestamptz;
  v_existing_role text;
  v_email constant text := 'demtaiwo1@gmail.com';
begin
  select u.id, u.email_confirmed_at
    into v_user_id, v_confirmed_at
  from auth.users u
  where lower(u.email) = v_email;

  if v_user_id is null then
    raise exception 'Developer account % does not exist. Register it on the festival site first.', v_email;
  end if;

  if v_confirmed_at is null then
    raise exception 'Developer account % is not email-verified. Verify it before running this script.', v_email;
  end if;

  select m.team_role into v_existing_role
  from public.festival_team_members m
  where m.user_id = v_user_id
  for update;

  if v_existing_role = 'owner' then
    raise exception 'Refusing to change an existing Festival Owner membership.';
  end if;

  -- The auth trigger normally creates this row. This guarded insert repairs
  -- a missing profile without changing any existing profile role.
  insert into public.profiles(id, display_name)
  select u.id, coalesce(nullif(u.raw_user_meta_data->>'display_name',''), v_email)
  from auth.users u
  where u.id = v_user_id
  on conflict (id) do nothing;

  -- Administrators receive broad operational permissions through
  -- private.has_permission(). team.manage is intentionally not delegated:
  -- privileged owner-only checks still prevent administrator promotion
  -- and owner assignment from the staff-management interface.
  insert into public.festival_team_members(
    user_id, email, display_name, team_role, permissions, status, joined_at
  )
  select
    v_user_id,
    v_email,
    p.display_name,
    'administrator',
    array[
      'vendors.review',
      'vendors.manage',
      'promotions.manage',
      'finance.read',
      'events.manage',
      'programme.manage',
      'content.manage',
      'marketing.manage',
      'tickets.checkin',
      'audit.read'
    ]::text[],
    'active',
    now()
  from public.profiles p
  where p.id = v_user_id
  on conflict (user_id) do update set
    email = excluded.email,
    display_name = excluded.display_name,
    team_role = 'administrator',
    permissions = excluded.permissions,
    status = 'active',
    updated_at = now();

  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, details)
  values (
    v_user_id,
    'festival_developer_admin_bootstrapped',
    'team_member',
    v_user_id::text,
    jsonb_build_object(
      'email', v_email,
      'team_role', 'administrator',
      'owner_role_granted', false,
      'profile_role_changed', false
    )
  );
end
$apf$;

commit;

-- Verify the resulting membership. The account should show administrator,
-- active=true, and no owner role.
select
  m.email,
  m.team_role,
  m.status,
  m.permissions,
  (u.email_confirmed_at is not null) as email_verified,
  (m.team_role = 'owner') as is_owner
from public.festival_team_members m
join auth.users u on u.id = m.user_id
where lower(m.email) = 'demtaiwo1@gmail.com';
