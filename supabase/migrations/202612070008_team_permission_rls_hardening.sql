-- Ensure every staff read/write path is permission-specific; membership alone is not blanket admin access.
drop policy if exists "published events are visible" on public.events;
create policy "published events are visible" on public.events for select to anon,authenticated using (status='published' or private.has_permission('events.manage'));
drop policy if exists "published festival stories are public" on public.festival_stories;
create policy "published festival stories are public" on public.festival_stories for select to anon,authenticated using (is_published=true or private.has_permission('content.manage'));

drop policy if exists "guests manage own interests" on public.guest_interests;
create policy "guests read own interests" on public.guest_interests for select to authenticated using (user_id=auth.uid() or private.has_permission('analytics.read'));
create policy "guests create own interests" on public.guest_interests for insert to authenticated with check (user_id=auth.uid());
create policy "guests update own interests" on public.guest_interests for update to authenticated using (user_id=auth.uid()) with check (user_id=auth.uid());
create policy "guests delete own interests" on public.guest_interests for delete to authenticated using (user_id=auth.uid());

drop policy if exists "users read own order items" on public.order_items;
create policy "users read own order items" on public.order_items for select to authenticated using (
  exists(select 1 from public.orders o where o.id=order_items.order_id and (o.user_id=auth.uid() or private.has_permission('finance.read')))
);
drop policy if exists "guests manage own orders" on public.orders;
create policy "guests read own orders" on public.orders for select to authenticated using (user_id=auth.uid() or private.has_permission('finance.read'));

drop policy if exists "users read own profile" on public.profiles;
create policy "users read own profile" on public.profiles for select to authenticated using (id=auth.uid() or private.has_permission('team.manage'));
drop policy if exists "users update own contact details" on public.profiles;
create policy "users update own contact details" on public.profiles for update to authenticated using (id=auth.uid()) with check (id=auth.uid());
revoke update on public.profiles from authenticated;
grant update(display_name,phone) on public.profiles to authenticated;

drop policy if exists "performers read own applications" on public.performer_applications;
create policy "performers read own applications" on public.performer_applications for select to authenticated using (user_id=auth.uid() or private.has_permission('programme.manage'));

drop policy if exists "published programme visible" on public.programme_items;
create policy "published programme visible" on public.programme_items for select to anon,authenticated using (is_published=true or private.has_permission('programme.manage'));

drop policy if exists "active promotions visible" on public.promotion_rules;
create policy "active promotions visible" on public.promotion_rules for select to anon,authenticated using (is_active=true or private.has_permission('promotions.manage'));

drop policy if exists "owners manage social connections" on public.social_connections;
create policy "owners and marketing staff read social connections" on public.social_connections for select to authenticated using (owner_user_id=auth.uid() or private.has_permission('marketing.manage'));

drop policy if exists "active ticket types visible" on public.ticket_types;
create policy "active ticket types visible" on public.ticket_types for select to anon,authenticated using (is_active=true or private.has_permission('events.manage'));
drop policy if exists "organizer manages ticket types" on public.ticket_types;
create policy "permitted staff manage ticket types" on public.ticket_types for all to authenticated using (private.has_permission('events.manage')) with check (private.has_permission('events.manage'));

drop policy if exists "customers and assigned vendors read booking enquiries" on public.vendor_booking_enquiries;
create policy "customers vendors and reviewers read booking enquiries" on public.vendor_booking_enquiries for select to authenticated using (
  user_id=auth.uid()
  or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid())
  or private.has_permission('vendors.review')
);
drop policy if exists "vendors update own booking enquiry status" on public.vendor_booking_enquiries;
create policy "vendors and reviewers update booking enquiry status" on public.vendor_booking_enquiries for update to authenticated using (
  exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid())
  or private.has_permission('vendors.review')
) with check (
  exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid())
  or private.has_permission('vendors.review')
);

drop policy if exists "vendor owners read enrollments" on public.vendor_enrollments;
create policy "vendor owners and finance read enrollments" on public.vendor_enrollments for select to authenticated using (
  user_id=auth.uid() or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid())
  or private.has_permission('finance.read')
);
drop policy if exists "guest and vendor interest visibility" on public.vendor_interests;
create policy "guest vendor and analytics interest visibility" on public.vendor_interests for select to authenticated using (
  user_id=auth.uid() or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid())
  or private.has_permission('analytics.read')
);
drop policy if exists "approved vendor media is public" on public.vendor_media;
create policy "approved vendor media is public" on public.vendor_media for select to anon,authenticated using (
  (moderation_status='approved' and exists(select 1 from public.vendors v where v.id=vendor_id and v.status='approved'))
  or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid())
  or private.has_permission('content.manage')
);
drop policy if exists "vendor order items visible to parties" on public.vendor_order_items;
create policy "vendor order items visible to parties" on public.vendor_order_items for select to authenticated using (
  exists(select 1 from public.vendor_orders o where o.id=vendor_order_id and (
    o.customer_user_id=auth.uid()
    or exists(select 1 from public.vendors v where v.id=o.vendor_id and v.owner_user_id=auth.uid())
    or private.has_permission('finance.read')
  ))
);
drop policy if exists "vendor owners see shop orders" on public.vendor_orders;
create policy "vendor owners customers and finance read shop orders" on public.vendor_orders for select to authenticated using (
  customer_user_id=auth.uid()
  or exists(select 1 from public.vendors v where v.id=vendor_orders.vendor_id and v.owner_user_id=auth.uid())
  or private.has_permission('finance.read')
);
drop policy if exists "active vendor packages public" on public.vendor_packages;
create policy "active vendor packages public" on public.vendor_packages for select to anon,authenticated using (is_active=true or private.has_permission('vendors.manage'));
drop policy if exists "approved products are public" on public.vendor_products;
create policy "approved products are public" on public.vendor_products for select to anon,authenticated using (
  exists(select 1 from public.vendors v where v.id=vendor_id and v.status='approved')
  or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid())
  or private.has_permission('vendors.review')
);
drop policy if exists "approved vendors public" on public.vendors;
create policy "approved vendors public" on public.vendors for select to anon,authenticated using (
  status='approved' or owner_user_id=auth.uid() or private.has_permission('vendors.review')
);
