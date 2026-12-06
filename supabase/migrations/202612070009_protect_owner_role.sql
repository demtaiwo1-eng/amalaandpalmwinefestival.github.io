create or replace function public.create_festival_team_invite(
  p_email text, p_display_name text, p_team_role text, p_permissions text[] default '{}'
) returns table(invite_id uuid, invite_token text, expires_at timestamptz)
language plpgsql security definer set search_path = ''
as $apf$
declare v_token text; v_id uuid; v_expiry timestamptz; v_is_owner boolean;
begin
  if not private.has_permission('team.manage') then raise exception 'not_authorized'; end if;
  select exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='organizer')
    or exists(select 1 from public.festival_team_members m where m.user_id=auth.uid() and m.status='active' and m.team_role='owner')
    into v_is_owner;
  if p_team_role not in ('administrator','vendor_manager','finance_officer','marketing_officer','programme_manager','checkin_staff','auditor') then raise exception 'invalid_team_role'; end if;
  if p_team_role='administrator' and not v_is_owner then raise exception 'only_owner_can_invite_administrators'; end if;
  if coalesce(array_position(p_permissions,'team.manage'),0)>0 then raise exception 'team_management_permission_is_not_delegatable'; end if;
  if p_email is null or length(trim(p_email))<5 or position('@' in p_email)=0 then raise exception 'valid_email_required'; end if;
  v_token:=encode(extensions.gen_random_bytes(32),'hex');
  v_expiry:=now()+interval '7 days';
  update public.festival_team_invites set status='revoked' where lower(email)=lower(trim(p_email)) and status='pending';
  insert into public.festival_team_invites(email,display_name,team_role,permissions,token_hash,invited_by,expires_at)
  values(lower(trim(p_email)),nullif(trim(p_display_name),''),p_team_role,coalesce(p_permissions,'{}'),encode(extensions.digest(v_token,'sha256'),'hex'),auth.uid(),v_expiry)
  returning id into v_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,details)
  values(auth.uid(),'team_invite_created','team_invite',v_id::text,jsonb_build_object('email',lower(trim(p_email)),'role',p_team_role));
  return query select v_id,v_token,v_expiry;
end
$apf$;
revoke all on function public.create_festival_team_invite(text,text,text,text[]) from public,anon;
grant execute on function public.create_festival_team_invite(text,text,text,text[]) to authenticated;

create or replace function public.update_festival_team_member(
  p_user_id uuid,p_status text,p_team_role text default null,p_permissions text[] default null
) returns void language plpgsql security definer set search_path = ''
as $apf$
declare v_target_role text; v_is_owner boolean;
begin
  if not private.has_permission('team.manage') then raise exception 'not_authorized'; end if;
  if p_status not in ('active','suspended') then raise exception 'invalid_status'; end if;
  select team_role into v_target_role from public.festival_team_members where user_id=p_user_id;
  if not found then raise exception 'team_member_not_found'; end if;
  if v_target_role='owner' then raise exception 'owner_membership_is_protected'; end if;
  select exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='organizer')
    or exists(select 1 from public.festival_team_members m where m.user_id=auth.uid() and m.status='active' and m.team_role='owner')
    into v_is_owner;
  if v_target_role='administrator' and not v_is_owner then raise exception 'only_owner_can_manage_administrators'; end if;
  if p_team_role='owner' then raise exception 'owner_role_cannot_be_assigned_from_team_management'; end if;
  if p_team_role='administrator' and not v_is_owner then raise exception 'only_owner_can_promote_administrators'; end if;
  if p_team_role is not null and p_team_role not in ('administrator','vendor_manager','finance_officer','marketing_officer','programme_manager','checkin_staff','auditor') then raise exception 'invalid_team_role'; end if;
  if coalesce(array_position(p_permissions,'team.manage'),0)>0 then raise exception 'team_management_permission_is_not_delegatable'; end if;
  update public.festival_team_members set status=p_status,
    team_role=coalesce(p_team_role,team_role),permissions=coalesce(p_permissions,permissions),updated_at=now()
  where user_id=p_user_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,details)
  values(auth.uid(),'team_member_updated','team_member',p_user_id::text,jsonb_build_object('status',p_status,'role',p_team_role));
end
$apf$;
revoke all on function public.update_festival_team_member(uuid,text,text,text[]) from public,anon;
grant execute on function public.update_festival_team_member(uuid,text,text,text[]) to authenticated;
