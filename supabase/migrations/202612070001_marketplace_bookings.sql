-- 202612070001: festival marketplace discounts and advance booking
-- Apply after the base supabase/schema.sql has been installed.
alter table public.vendor_products
  add column if not exists sale_price_kobo bigint,
  add column if not exists promotion_label text;
alter table public.vendor_products drop constraint if exists vendor_products_sale_price_check;
alter table public.vendor_products add constraint vendor_products_sale_price_check
  check (sale_price_kobo is null or (sale_price_kobo > 0 and sale_price_kobo < price_kobo));
create table if not exists public.vendor_booking_enquiries (
  id uuid primary key default gen_random_uuid(),
  vendor_id uuid not null references public.vendors(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  customer_name text not null,
  phone text not null,
  event_date date not null,
  event_type text not null,
  guest_count integer not null check (guest_count between 1 and 10000),
  service_request text,
  status text not null default 'new' check (status in ('new','contacted','quoted','accepted','declined','completed')),
  created_at timestamptz not null default now()
);
alter table public.vendor_booking_enquiries enable row level security;
drop policy if exists "customers create own booking enquiries" on public.vendor_booking_enquiries;
create policy "customers create own booking enquiries" on public.vendor_booking_enquiries for insert to authenticated with check (user_id=auth.uid());
drop policy if exists "customers and assigned vendors read booking enquiries" on public.vendor_booking_enquiries;
create policy "customers and assigned vendors read booking enquiries" on public.vendor_booking_enquiries for select to authenticated using (user_id=auth.uid() or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()) or private.current_role()='organizer');
drop policy if exists "vendors update own booking enquiry status" on public.vendor_booking_enquiries;
create policy "vendors update own booking enquiry status" on public.vendor_booking_enquiries for update to authenticated using (exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()) or private.current_role()='organizer') with check (exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()) or private.current_role()='organizer');
create or replace function private.create_vendor_product_order(p_user_id uuid,p_vendor_id uuid,p_items jsonb)
returns table(order_id uuid,total_kobo bigint) language plpgsql security definer set search_path=''
as $fn$
declare v_vendor public.vendors%rowtype; v_product public.vendor_products%rowtype; v_item jsonb; v_product_id uuid; v_quantity integer; v_unit bigint; v_total bigint:=0; v_order uuid;
begin
  if jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>20 then raise exception 'invalid_cart'; end if;
  select * into v_vendor from public.vendors where id=p_vendor_id and status='approved' for update;
  if not found then raise exception 'vendor_unavailable'; end if;
  for v_item in select value from jsonb_array_elements(p_items) loop
    begin v_product_id:=(v_item->>'product_id')::uuid; v_quantity:=(v_item->>'quantity')::integer;
    exception when others then raise exception 'invalid_cart_item'; end;
    if v_quantity<1 or v_quantity>100 then raise exception 'invalid_quantity'; end if;
    select * into v_product from public.vendor_products where id=v_product_id and vendor_id=p_vendor_id and is_available=true for update;
    if not found then raise exception 'product_unavailable'; end if;
    v_unit:=coalesce(v_product.sale_price_kobo,v_product.price_kobo);
    v_total:=v_total+(v_unit*v_quantity);
  end loop;
  if v_total<1 then raise exception 'invalid_order_total'; end if;
  insert into public.vendor_orders(vendor_id,customer_user_id,status,total_kobo,currency) values(p_vendor_id,p_user_id,'pending',v_total,'NGN') returning id into v_order;
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_product_id:=(v_item->>'product_id')::uuid; v_quantity:=(v_item->>'quantity')::integer;
    select * into v_product from public.vendor_products where id=v_product_id and vendor_id=p_vendor_id and is_available=true;
    v_unit:=coalesce(v_product.sale_price_kobo,v_product.price_kobo);
    insert into public.vendor_order_items(vendor_order_id,product_id,quantity,unit_price_kobo,line_total_kobo) values(v_order,v_product.id,v_quantity,v_unit,v_unit*v_quantity);
  end loop;
  return query select v_order,v_total;
end;
$fn$;
revoke all on function private.create_vendor_product_order(uuid,uuid,jsonb) from public,anon,authenticated;
grant execute on function private.create_vendor_product_order(uuid,uuid,jsonb) to service_role;
create or replace function public.create_vendor_product_order(p_user_id uuid,p_vendor_id uuid,p_items jsonb)
returns table(order_id uuid,total_kobo bigint) language sql security invoker set search_path=''
as $fn$ select * from private.create_vendor_product_order(p_user_id,p_vendor_id,p_items) $fn$;
revoke all on function public.create_vendor_product_order(uuid,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.create_vendor_product_order(uuid,uuid,jsonb) to service_role;
