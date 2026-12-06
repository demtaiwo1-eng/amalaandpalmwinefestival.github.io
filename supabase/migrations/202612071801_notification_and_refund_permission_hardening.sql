-- Restrict guest notification edits and require a dedicated refund-approval permission.
revoke update on public.festival_notifications from authenticated;
grant update(read_at) on public.festival_notifications to authenticated;
create or replace function private.reject_festival_refund_request(p_refund_request_id uuid,p_note text default null)
returns void language plpgsql security definer set search_path=''
as $$
begin
 if not private.has_permission('finance.refund') then raise exception 'finance_refund_permission_required'; end if;
 update public.refund_requests set status='rejected',reviewed_by=auth.uid(),provider_payload=jsonb_build_object('review_note',left(coalesce(p_note,''),1000)),updated_at=now() where id=p_refund_request_id and status='pending';
 if not found then raise exception 'refund_request_not_pending'; end if;
end $$;
revoke all on function private.reject_festival_refund_request(uuid,text) from public,anon,authenticated;