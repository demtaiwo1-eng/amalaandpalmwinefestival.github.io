-- Expose only the non-contact details of open event-planning leads to approved vendors.
drop policy if exists "approved vendors read open event plans" on public.event_plans;
create policy "approved vendors read open event plans" on public.event_plans
for select to authenticated
using (
  status in ('submitted','planning')
  and exists(select 1 from public.vendors v where v.owner_user_id=(select auth.uid()) and v.status='approved')
);
create or replace view public.vendor_event_plan_leads
with (security_invoker=true)
as
select id,title,event_type,event_date,venue,guest_count,budget_min_kobo,budget_max_kobo,status,created_at
from public.event_plans
where status in ('submitted','planning');
revoke all on public.vendor_event_plan_leads from public,anon;
grant select on public.vendor_event_plan_leads to authenticated;
