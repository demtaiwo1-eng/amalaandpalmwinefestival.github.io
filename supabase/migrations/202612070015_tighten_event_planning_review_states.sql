-- Tighten write-state constraints for event plans and customer-submitted reviews.
drop policy if exists "customers create own event plans" on public.event_plans;
create policy "customers create own event plans" on public.event_plans
for insert to authenticated
with check ((select auth.uid())=user_id and status in ('draft','submitted'));
drop policy if exists "customers update own draft event plans" on public.event_plans;
create policy "customers update own draft event plans" on public.event_plans
for update to authenticated
using (((select auth.uid())=user_id and status in ('draft','submitted')) or private.current_role()='organizer')
with check (((select auth.uid())=user_id and status in ('draft','submitted','planning')) or private.current_role()='organizer');
drop policy if exists "customers review own completed orders" on public.vendor_reviews;
create policy "customers review own completed orders" on public.vendor_reviews
for insert to authenticated
with check (
  user_id=(select auth.uid()) and status='pending'
  and exists(select 1 from public.vendor_orders o where o.id=vendor_order_id and o.vendor_id=vendor_id and o.customer_user_id=(select auth.uid()) and o.status='paid' and o.fulfillment_status='completed')
);
drop policy if exists "vendors update own quotes" on public.event_vendor_quotes;
create policy "vendors update own quotes" on public.event_vendor_quotes
for update to authenticated
using (exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=(select auth.uid())) or private.current_role()='organizer')
with check (
  (exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=(select auth.uid())) and status in ('quoted','withdrawn'))
  or private.current_role()='organizer'
);
