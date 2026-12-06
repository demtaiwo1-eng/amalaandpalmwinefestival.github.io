-- Keep privileged SECURITY DEFINER implementations outside the exposed public API schema.
alter function public.accept_festival_team_invite(text) set schema private;
alter function public.create_festival_team_invite(text,text,text,text[]) set schema private;
alter function public.revoke_festival_team_invite(uuid) set schema private;
alter function public.update_festival_team_member(uuid,text,text,text[]) set schema private;

revoke all on function private.accept_festival_team_invite(text) from public,anon;
revoke all on function private.create_festival_team_invite(text,text,text,text[]) from public,anon;
revoke all on function private.revoke_festival_team_invite(uuid) from public,anon;
revoke all on function private.update_festival_team_member(uuid,text,text,text[]) from public,anon;
grant execute on function private.accept_festival_team_invite(text) to authenticated;
grant execute on function private.create_festival_team_invite(text,text,text,text[]) to authenticated;
grant execute on function private.revoke_festival_team_invite(uuid) to authenticated;
grant execute on function private.update_festival_team_member(uuid,text,text,text[]) to authenticated;

create or replace function public.accept_festival_team_invite(p_token text)
returns boolean language sql security invoker set search_path=''
as $apf$ select private.accept_festival_team_invite(p_token) $apf$;
revoke all on function public.accept_festival_team_invite(text) from public,anon;
grant execute on function public.accept_festival_team_invite(text) to authenticated;

create or replace function public.create_festival_team_invite(
  p_email text,p_display_name text,p_team_role text,p_permissions text[] default '{}'
) returns table(invite_id uuid,invite_token text,expires_at timestamptz)
language sql security invoker set search_path=''
as $apf$ select * from private.create_festival_team_invite(p_email,p_display_name,p_team_role,p_permissions) $apf$;
revoke all on function public.create_festival_team_invite(text,text,text,text[]) from public,anon;
grant execute on function public.create_festival_team_invite(text,text,text,text[]) to authenticated;

create or replace function public.revoke_festival_team_invite(p_invite_id uuid)
returns void language sql security invoker set search_path=''
as $apf$ select private.revoke_festival_team_invite(p_invite_id) $apf$;
revoke all on function public.revoke_festival_team_invite(uuid) from public,anon;
grant execute on function public.revoke_festival_team_invite(uuid) to authenticated;

create or replace function public.update_festival_team_member(
  p_user_id uuid,p_status text,p_team_role text default null,p_permissions text[] default null
) returns void language sql security invoker set search_path=''
as $apf$ select private.update_festival_team_member(p_user_id,p_status,p_team_role,p_permissions) $apf$;
revoke all on function public.update_festival_team_member(uuid,text,text,text[]) from public,anon;
grant execute on function public.update_festival_team_member(uuid,text,text,text[]) to authenticated;
