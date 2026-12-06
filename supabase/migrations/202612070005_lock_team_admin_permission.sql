create or replace function private.has_permission(p_permission text)
returns boolean language sql stable security definer set search_path = ''
as $apf$
  select
    exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='organizer')
    or exists(
      select 1 from public.festival_team_members m
      where m.user_id=auth.uid() and m.status='active'
        and (
          m.team_role in ('owner','administrator')
          or (p_permission <> 'team.manage' and p_permission = any(m.permissions))
        )
    )
$apf$;
revoke all on function private.has_permission(text) from public,anon;
grant execute on function private.has_permission(text) to authenticated;

create or replace function public.create_festival_team_invite(
  p_email text, p_display_name text, p_team_role text, p_permissions text[] default '{}'
) returns table(invite_id uuid, invite_token text, expires_at timestamptz)
language plpgsql security definer set search_path = ''
as $apf$
declare v_token text; v_id uuid; v_expiry timestamptz;
begin
  if not private.has_permission('team.manage') then raise exception 'not_authorized'; end if;
  if p_team_role not in ('administrator','vendor_manager','finance_officer','marketing_officer','programme_manager','checkin_staff','auditor') then raise exception 'invalid_team_role'; end if;
  if coalesce(array_position(p_permissions,'team.manage'),0)>0 then raise exception 'team_management_permission_is_not_delegatable'; end if;
  if p_email is null or length(trim(p_email)) < 5 or position('@' in p_email)=0 then raise exception 'valid_email_required'; end if;
  v_token := encode(extensions.gen_random_bytes(32),'hex');
  v_expiry := now() + interval '7 days';
  update public.festival_team_invites set status='revoked'
    where lower(email)=lower(trim(p_email)) and status='pending';
  insert into public.festival_team_invites(email,display_name,team_role,permissions,token_hash,invited_by,expires_at)
  values(lower(trim(p_email)),nullif(trim(p_display_name),''),p_team_role,
    coalesce(p_permissions,'{}'),encode(extensions.digest(v_token,'sha256'),'hex'),auth.uid(),v_expiry)
  returning id into v_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,details)
  values(auth.uid(),'team_invite_created','team_invite',v_id::text,jsonb_build_object('email',lower(trim(p_email)),'role',p_team_role));
  return query select v_id,v_token,v_expiry;
end
$apf$;
revoke all on function public.create_festival_team_invite(text,text,text,text[]) from public,anon;
grant execute on function public.create_festival_team_invite(text,text,text,text[]) to authenticated;
