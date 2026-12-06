-- Run once in the festival project's SQL editor after the owner has registered
-- and verified the exact email address supplied to the project team.
-- Replace the placeholder with the exact verified email before running.
-- This is a privileged setup action. Never expose it in browser code.

do $apf$
declare
  v_owner_id uuid;
  v_email text := lower(trim('REPLACE_WITH_OWNER_EMAIL'));
begin
  if v_email = 'replace_with_owner_email' or position('@' in v_email)=0 then
    raise exception 'Replace the owner email placeholder with the verified festival owner email.';
  end if;

  select id into v_owner_id from auth.users where lower(email)=v_email;
  if v_owner_id is null then
    raise exception 'No registered account found for the supplied email. Register and verify it first.';
  end if;

  update public.profiles set role='organizer' where id=v_owner_id;

  insert into public.festival_team_members(
    user_id,email,display_name,team_role,permissions,status,joined_at
  )
  select v_owner_id,v_email,p.display_name,'owner',
    array[
      'vendors.review','vendors.manage','promotions.manage','finance.read',
      'events.manage','programme.manage','content.manage','marketing.manage',
      'tickets.checkin','audit.read'
    ],
    'active',now()
  from public.profiles p where p.id=v_owner_id
  on conflict(user_id) do update set
    email=excluded.email,display_name=excluded.display_name,team_role='owner',
    permissions=excluded.permissions,status='active',updated_at=now();

  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,details)
  values(v_owner_id,'festival_owner_bootstrapped','team_member',v_owner_id::text,
    jsonb_build_object('email',v_email));
end
$apf$;
