-- Tighten vendor order fulfillment updates without exposing a SECURITY DEFINER RPC.
revoke update on table public.vendor_orders from authenticated;
grant update (fulfillment_status, delivery_notes) on table public.vendor_orders to authenticated;

drop policy if exists "vendor owners update fulfillment" on public.vendor_orders;
create policy "vendor owners update fulfillment"
on public.vendor_orders for update to authenticated
using (exists (
  select 1 from public.vendors v
  where v.id = vendor_orders.vendor_id and v.owner_user_id = (select auth.uid())
))
with check (exists (
  select 1 from public.vendors v
  where v.id = vendor_orders.vendor_id and v.owner_user_id = (select auth.uid())
));

create or replace function public.update_vendor_order_fulfillment(
  p_order_id uuid,
  p_status text,
  p_notes text default null
)
returns void
language plpgsql
security invoker
set search_path = ''
as $apf$
begin
  if p_status not in ('preparing','ready_for_pickup','dispatched','completed') then
    raise exception 'invalid_fulfillment_status';
  end if;
  update public.vendor_orders o
  set fulfillment_status = p_status,
      delivery_notes = left(coalesce(p_notes,''),1000)
  from public.vendors v
  where o.id = p_order_id
    and o.vendor_id = v.id
    and v.owner_user_id = (select auth.uid())
    and o.status = 'paid';
  if not found then
    raise exception 'paid_vendor_order_not_found_or_not_owned';
  end if;
end;
$apf$;

revoke all on function public.update_vendor_order_fulfillment(uuid,text,text) from public, anon;
grant execute on function public.update_vendor_order_fulfillment(uuid,text,text) to authenticated;
