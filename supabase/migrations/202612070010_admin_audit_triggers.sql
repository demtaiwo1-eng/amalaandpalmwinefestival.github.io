create or replace function private.log_festival_admin_change()
returns trigger language plpgsql security definer set search_path = ''
as $apf$
declare
  v_old jsonb:='{}'::jsonb;
  v_new jsonb:='{}'::jsonb;
  v_id text;
  v_changed text[];
begin
  if tg_op='INSERT' then v_new:=to_jsonb(new); v_id:=coalesce(v_new->>'id',v_new->>'user_id');
  elsif tg_op='UPDATE' then
    v_old:=to_jsonb(old);v_new:=to_jsonb(new);v_id:=coalesce(v_new->>'id',v_new->>'user_id');
    select coalesce(array_agg(e.key order by e.key),'{}') into v_changed
    from jsonb_each(v_new) e where v_old->e.key is distinct from e.value;
  else
    v_old:=to_jsonb(old);v_id:=coalesce(v_old->>'id',v_old->>'user_id');
    v_changed:='{}';
  end if;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,details)
  values(auth.uid(),lower(tg_op)||'_'||tg_table_name,tg_table_name,v_id,
    jsonb_build_object('operation',tg_op,'changed_fields',coalesce(to_jsonb(v_changed),'[]'::jsonb)));
  if tg_op='DELETE' then return old; end if;
  return new;
end
$apf$;
revoke all on function private.log_festival_admin_change() from public,anon,authenticated;

do $apf$
declare t text;
begin
  foreach t in array array['vendors','festival_promotions','events','ticket_types','vendor_packages','programme_items','performer_applications','vendor_media','festival_team_members'] loop
    execute format('drop trigger if exists apf_audit_%I on public.%I',t,t);
    execute format('create trigger apf_audit_%I after insert or update or delete on public.%I for each row execute function private.log_festival_admin_change()',t,t);
  end loop;
end
$apf$;
