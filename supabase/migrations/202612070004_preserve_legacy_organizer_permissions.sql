create or replace function private.has_permission(p_permission text)
returns boolean language sql stable security definer set search_path = ''
as $apf$
  select
    exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='organizer')
    or exists(
      select 1 from public.festival_team_members m
      where m.user_id=auth.uid() and m.status='active'
        and (m.team_role in ('owner','administrator') or p_permission = any(m.permissions))
    )
$apf$;
revoke all on function private.has_permission(text) from public,anon;
grant execute on function private.has_permission(text) to authenticated;
