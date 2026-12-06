-- Amala & Palmwine Festival production schema
-- Apply to a dedicated Supabase project. Never expose service-role keys in the browser.

create extension if not exists pgcrypto;
create schema if not exists private;

create type public.app_role as enum ('guest','vendor','performer','organizer');
create type public.vendor_status as enum ('pending','approved','rejected','suspended');
create type public.order_status as enum ('pending','paid','cancelled','refunded');
create type public.payment_status as enum ('pending','succeeded','failed','refunded');
create type public.ticket_status as enum ('issued','used','cancelled','refunded');

create table public.events (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null,
  description text,
  venue_name text,
  venue_address text,
  starts_at timestamptz,
  ends_at timestamptz,
  status text not null default 'draft' check (status in ('draft','published','completed','cancelled')),
  capacity integer check (capacity is null or capacity >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  phone text,
  role public.app_role not null default 'guest',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.vendors (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null unique references public.profiles(id) on delete cascade,
  business_name text not null,
  slug text not null unique,
  category text not null,
  description text,
  contact_email text,
  contact_phone text,
  instagram_handle text,
  website_url text,
  status public.vendor_status not null default 'pending',
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.vendor_packages (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  description text,
  fee_kobo bigint not null check (fee_kobo >= 0),
  advance_discount_percent numeric(5,2) not null default 0 check (advance_discount_percent >= 0 and advance_discount_percent <= 100),
  advance_deadline timestamptz,
  quantity_limit integer check (quantity_limit is null or quantity_limit >= 0),
  sold_count integer not null default 0 check (sold_count >= 0),
  reserved_count integer not null default 0 check (reserved_count >= 0),
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  check (quantity_limit is null or sold_count + reserved_count <= quantity_limit)
);

create table public.vendor_enrollments (
  id uuid primary key default gen_random_uuid(),
  vendor_id uuid not null references public.vendors(id),
  package_id uuid not null references public.vendor_packages(id),
  user_id uuid not null references public.profiles(id),
  status public.order_status not null default 'pending',
  base_fee_kobo bigint not null check (base_fee_kobo >= 0),
  discount_kobo bigint not null default 0 check (discount_kobo >= 0),
  total_kobo bigint not null check (total_kobo >= 0),
  currency text not null default 'NGN',
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  check (discount_kobo <= base_fee_kobo),
  check (total_kobo = base_fee_kobo - discount_kobo)
);

create table public.vendor_products (
  id uuid primary key default gen_random_uuid(),
  vendor_id uuid not null references public.vendors(id) on delete cascade,
  name text not null,
  description text,
  price_kobo bigint not null default 0 check (price_kobo >= 0),
  currency text not null default 'NGN',
  image_url text,
  is_available boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.vendor_media (
  id uuid primary key default gen_random_uuid(),
  vendor_id uuid not null references public.vendors(id) on delete cascade,
  media_type text not null check (media_type in ('image','video','social_post')),
  storage_path text,
  source_url text,
  permalink text,
  thumbnail_url text,
  caption text,
  provider text check (provider is null or provider in ('instagram','facebook','tiktok','youtube','manual')),
  moderation_status text not null default 'pending' check (moderation_status in ('pending','approved','rejected')),
  created_at timestamptz not null default now()
);

create table public.ticket_types (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete cascade,
  name text not null,
  description text,
  price_kobo bigint not null check (price_kobo >= 0),
  currency text not null default 'NGN',
  quantity_total integer not null check (quantity_total >= 0),
  quantity_sold integer not null default 0 check (quantity_sold >= 0),
  quantity_reserved integer not null default 0 check (quantity_reserved >= 0),
  sales_start timestamptz,
  sales_end timestamptz,
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  unique(event_id,name),
  check (quantity_sold + quantity_reserved <= quantity_total)
);

create table public.promotion_rules (
  id uuid primary key default gen_random_uuid(),
  event_id uuid references public.events(id) on delete cascade,
  code text not null unique,
  name text not null,
  discount_percent numeric(5,2) not null check (discount_percent > 0 and discount_percent <= 100),
  requires_interest boolean not null default true,
  max_redemptions integer,
  redemptions integer not null default 0,
  reserved_redemptions integer not null default 0,
  starts_at timestamptz,
  ends_at timestamptz,
  is_active boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.guest_interests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  event_id uuid references public.events(id) on delete cascade,
  category text,
  group_size integer not null default 1 check (group_size between 1 and 30),
  notes text,
  created_at timestamptz not null default now(),
  unique(user_id,event_id,category)
);

create table public.vendor_interests (
  id uuid primary key default gen_random_uuid(),
  vendor_id uuid not null references public.vendors(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  event_id uuid references public.events(id) on delete cascade,
  interest_type text not null default 'shop' check (interest_type in ('shop','product','enquiry')),
  product_id uuid references public.vendor_products(id) on delete set null,
  created_at timestamptz not null default now(),
  unique(vendor_id,user_id,event_id,interest_type,product_id)
);

create table public.orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id),
  event_id uuid not null references public.events(id),
  status public.order_status not null default 'pending',
  subtotal_kobo bigint not null check (subtotal_kobo >= 0),
  discount_kobo bigint not null default 0 check (discount_kobo >= 0),
  total_kobo bigint not null check (total_kobo >= 0),
  currency text not null default 'NGN',
  promotion_id uuid references public.promotion_rules(id),
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  check (discount_kobo <= subtotal_kobo),
  check (total_kobo = subtotal_kobo - discount_kobo)
);

create table public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  ticket_type_id uuid not null references public.ticket_types(id),
  quantity integer not null check (quantity between 1 and 20),
  unit_price_kobo bigint not null check (unit_price_kobo >= 0),
  line_total_kobo bigint not null check (line_total_kobo = quantity * unit_price_kobo)
);

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid references public.orders(id) on delete cascade,
  vendor_enrollment_id uuid references public.vendor_enrollments(id) on delete cascade,
  user_id uuid not null references public.profiles(id),
  provider text not null default 'paystack',
  provider_reference text unique,
  status public.payment_status not null default 'pending',
  amount_kobo bigint not null check (amount_kobo >= 0),
  currency text not null default 'NGN',
  authorization_url text,
  paid_at timestamptz,
  provider_payload jsonb,
  created_at timestamptz not null default now(),
  check ((order_id is not null)::integer + (vendor_enrollment_id is not null)::integer = 1)
);

create table public.tickets (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id),
  order_item_id uuid not null references public.order_items(id),
  user_id uuid not null references public.profiles(id),
  event_id uuid not null references public.events(id),
  ticket_type_id uuid not null references public.ticket_types(id),
  ticket_number text not null unique,
  status public.ticket_status not null default 'issued',
  scanned_at timestamptz,
  scanned_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  unique(order_item_id,ticket_number)
);

create table public.vendor_orders (
  id uuid primary key default gen_random_uuid(),
  vendor_id uuid not null references public.vendors(id),
  customer_user_id uuid not null references public.profiles(id),
  status public.order_status not null default 'pending',
  total_kobo bigint not null check (total_kobo >= 0),
  currency text not null default 'NGN',
  created_at timestamptz not null default now(),
  paid_at timestamptz
);
create table public.vendor_order_items (
  id uuid primary key default gen_random_uuid(),
  vendor_order_id uuid not null references public.vendor_orders(id) on delete cascade,
  product_id uuid not null references public.vendor_products(id),
  quantity integer not null check (quantity between 1 and 100),
  unit_price_kobo bigint not null check (unit_price_kobo >= 0),
  line_total_kobo bigint not null check (line_total_kobo = quantity * unit_price_kobo)
);
alter table public.vendor_orders add column fulfillment_status text not null default 'awaiting_fulfillment'
  check (fulfillment_status in ('awaiting_fulfillment','preparing','ready_for_pickup','dispatched','completed'));
alter table public.vendor_orders add column delivery_notes text;


-- Extend payments only after the vendor order tables exist.
alter table public.payments add column vendor_order_id uuid references public.vendor_orders(id) on delete cascade;
alter table public.payments drop constraint if exists payments_check;
alter table public.payments add constraint payments_one_target_check
  check ((order_id is not null)::integer + (vendor_enrollment_id is not null)::integer + (vendor_order_id is not null)::integer = 1);
create table public.social_connections (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references public.profiles(id) on delete cascade,
  vendor_id uuid references public.vendors(id) on delete cascade,
  provider text not null check (provider in ('instagram','facebook','tiktok','youtube')),
  external_account_id text,
  handle text,
  scopes text[] not null default '{}',
  credential_ref text,
  status text not null default 'pending' check (status in ('pending','connected','expired','revoked')),
  connected_at timestamptz,
  created_at timestamptz not null default now()
);

create table private.social_tokens (
  connection_id uuid primary key references public.social_connections(id) on delete cascade,
  access_token_ciphertext text not null,
  refresh_token_ciphertext text,
  expires_at timestamptz,
  updated_at timestamptz not null default now()
);

create table private.oauth_states (
  state_hash text primary key,
  owner_user_id uuid not null references public.profiles(id) on delete cascade,
  vendor_id uuid references public.vendors(id) on delete cascade,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

create table public.performer_applications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  act_name text not null,
  contact_email text not null,
  description text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now()
);

create table public.programme_items (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete cascade,
  title text not null,
  description text,
  stage_name text,
  category text not null default 'performance',
  starts_at timestamptz,
  ends_at timestamptz,
  sort_order integer not null default 0,
  is_published boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.audit_logs (
  id bigint generated always as identity primary key,
  actor_user_id uuid references public.profiles(id),
  action text not null,
  entity_type text not null,
  entity_id text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index vendors_owner_idx on public.vendors(owner_user_id);
create index products_vendor_idx on public.vendor_products(vendor_id);
create index interests_vendor_created_idx on public.vendor_interests(vendor_id,created_at desc);
create index orders_user_created_idx on public.orders(user_id,created_at desc);
create index payments_order_idx on public.payments(order_id);
create index tickets_user_event_idx on public.tickets(user_id,event_id);
create index tickets_status_idx on public.tickets(status);

-- Profiles are always created as guests. Client-supplied user metadata cannot grant privileged roles.
create or replace function private.handle_new_user()
returns trigger language plpgsql security definer set search_path = ''
as $apf$
begin
  insert into public.profiles(id,display_name)
  values (new.id, coalesce(new.raw_user_meta_data->>'display_name',''))
  on conflict (id) do nothing;
  return new;
end;
$apf$;
revoke all on function private.handle_new_user() from public, anon, authenticated;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute function private.handle_new_user();

create or replace function private.current_role()
returns public.app_role language sql stable security definer set search_path = ''
as $apf$
  select p.role from public.profiles p where p.id = auth.uid()
$apf$;
revoke all on function private.current_role() from public;
grant usage on schema private to anon, authenticated;
grant execute on function private.current_role() to anon, authenticated;

-- A paid order is finalized only by the payment webhook using the service role.
create or replace function private.finalize_paystack_order(p_order_id uuid,p_reference text,p_amount_kobo bigint,p_payload jsonb)
returns void language plpgsql security definer set search_path = ''
as $apf$
declare v_order public.orders%rowtype;
begin
  select * into v_order from public.orders where id=p_order_id for update;
  if not found then raise exception 'order_not_found'; end if;
  if v_order.status='paid' then return; end if;
  if v_order.status <> 'pending' or v_order.total_kobo <> p_amount_kobo then
    raise exception 'order_amount_or_status_mismatch';
  end if;

  update public.payments
    set status='succeeded', paid_at=now(), provider_payload=p_payload
    where order_id=p_order_id and provider_reference=p_reference and status='pending';
  if not found then raise exception 'payment_reference_not_found'; end if;

  update public.orders set status='paid',paid_at=now() where id=p_order_id;

  insert into public.tickets(order_id,order_item_id,user_id,event_id,ticket_type_id,ticket_number)
  select oi.order_id,oi.id,v_order.user_id,v_order.event_id,oi.ticket_type_id,
         'APF-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,12))
  from public.order_items oi
  where oi.order_id=p_order_id
  on conflict do nothing;

  update public.ticket_types tt
  set quantity_sold=tt.quantity_sold+x.qty
  from (select ticket_type_id,sum(quantity)::integer qty from public.order_items where order_id=p_order_id group by ticket_type_id) x
  where tt.id=x.ticket_type_id;
end;
$apf$;
revoke all on function private.finalize_paystack_order(uuid,text,bigint,jsonb) from public, anon, authenticated;
grant usage on schema private to service_role;
grant execute on function private.finalize_paystack_order(uuid,text,bigint,jsonb) to service_role;


-- Server-only ticket order creation. Prices, discounts and inventory are never trusted from the browser.
create or replace function private.create_ticket_order(p_user_id uuid,p_ticket_type_id uuid,p_quantity integer,p_promo_code text default null)
returns table(order_id uuid,total_kobo bigint,discount_kobo bigint)
language plpgsql security definer set search_path = ''
as $apf$
declare v_type public.ticket_types%rowtype; v_promo public.promotion_rules%rowtype; v_subtotal bigint; v_discount bigint:=0; v_order uuid;
begin
  if p_quantity < 1 or p_quantity > 20 then raise exception 'invalid_quantity'; end if;
  select * into v_type from public.ticket_types where id=p_ticket_type_id and is_active=true for update;
  if not found then raise exception 'ticket_type_unavailable'; end if;
  if not exists(select 1 from public.events e where e.id=v_type.event_id and e.status='published') then raise exception 'event_not_published'; end if;
  if v_type.sales_start is not null and now()<v_type.sales_start then raise exception 'sales_not_started'; end if;
  if v_type.sales_end is not null and now()>v_type.sales_end then raise exception 'sales_ended'; end if;
  if v_type.quantity_sold+v_type.quantity_reserved+p_quantity>v_type.quantity_total then raise exception 'sold_out'; end if;
  v_subtotal:=v_type.price_kobo*p_quantity;
  if p_promo_code is not null and length(trim(p_promo_code))>0 then
    select * into v_promo from public.promotion_rules
    where code=upper(trim(p_promo_code)) and is_active=true
      and (event_id is null or event_id=v_type.event_id)
      and (starts_at is null or now()>=starts_at)
      and (ends_at is null or now()<=ends_at)
      and (max_redemptions is null or redemptions+reserved_redemptions<max_redemptions)
    for update;
    if not found then raise exception 'promotion_invalid'; end if;
    if v_promo.requires_interest and not exists(select 1 from public.guest_interests gi where gi.user_id=p_user_id and gi.event_id=v_type.event_id) then
      raise exception 'interest_registration_required';
    end if;
    update public.promotion_rules set reserved_redemptions=reserved_redemptions+1 where id=v_promo.id;
    v_discount:=floor(v_subtotal*v_promo.discount_percent/100);
  end if;
  update public.ticket_types set quantity_reserved=quantity_reserved+p_quantity where id=v_type.id;
  insert into public.orders(user_id,event_id,subtotal_kobo,discount_kobo,total_kobo,promotion_id)
  values(p_user_id,v_type.event_id,v_subtotal,v_discount,v_subtotal-v_discount,case when p_promo_code is null then null else v_promo.id end)
  returning id into v_order;
  insert into public.order_items(order_id,ticket_type_id,quantity,unit_price_kobo,line_total_kobo)
  values(v_order,v_type.id,p_quantity,v_type.price_kobo,v_subtotal);
  return query select v_order,v_subtotal-v_discount,v_discount;
end;
$apf$;
revoke all on function private.create_ticket_order(uuid,uuid,integer,text) from public,anon,authenticated;
grant execute on function private.create_ticket_order(uuid,uuid,integer,text) to service_role;


create or replace function private.create_vendor_enrollment(p_user_id uuid,p_vendor_id uuid,p_package_id uuid)
returns table(enrollment_id uuid,total_kobo bigint,discount_kobo bigint)
language plpgsql security definer set search_path=''
as $apf$
declare v_vendor public.vendors%rowtype; v_package public.vendor_packages%rowtype; v_discount bigint:=0; v_enrollment uuid;
begin
  select * into v_vendor from public.vendors where id=p_vendor_id and owner_user_id=p_user_id for update;
  if not found or v_vendor.status not in ('pending','approved') then raise exception 'vendor_application_required'; end if;
  select * into v_package from public.vendor_packages where id=p_package_id and is_active=true for update;
  if not found then raise exception 'vendor_package_unavailable'; end if;
  if v_package.quantity_limit is not null and v_package.sold_count+v_package.reserved_count>=v_package.quantity_limit then raise exception 'vendor_package_sold_out'; end if;
  if v_package.advance_deadline is not null and now()<=v_package.advance_deadline then
    v_discount:=floor(v_package.fee_kobo*v_package.advance_discount_percent/100);
  end if;
  update public.vendor_packages set reserved_count=reserved_count+1 where id=v_package.id;
  insert into public.vendor_enrollments(vendor_id,package_id,user_id,base_fee_kobo,discount_kobo,total_kobo)
  values(v_vendor.id,v_package.id,p_user_id,v_package.fee_kobo,v_discount,v_package.fee_kobo-v_discount)
  returning id into v_enrollment;
  return query select v_enrollment,v_package.fee_kobo-v_discount,v_discount;
end;
$apf$;
revoke all on function private.create_vendor_enrollment(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function private.create_vendor_enrollment(uuid,uuid,uuid) to service_role;
create or replace function public.create_vendor_enrollment(p_user_id uuid,p_vendor_id uuid,p_package_id uuid)
returns table(enrollment_id uuid,total_kobo bigint,discount_kobo bigint)
language sql security invoker set search_path=''
as $apf$ select * from private.create_vendor_enrollment(p_user_id,p_vendor_id,p_package_id) $apf$;
revoke all on function public.create_vendor_enrollment(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.create_vendor_enrollment(uuid,uuid,uuid) to service_role;

create or replace function private.finalize_vendor_enrollment(p_enrollment_id uuid,p_reference text,p_amount_kobo bigint,p_payload jsonb)
returns void language plpgsql security definer set search_path=''
as $apf$
declare v_enrollment public.vendor_enrollments%rowtype;
begin
  select * into v_enrollment from public.vendor_enrollments where id=p_enrollment_id for update;
  if not found then raise exception 'vendor_enrollment_not_found'; end if;
  if v_enrollment.status='paid' then return; end if;
  if v_enrollment.status<>'pending' or v_enrollment.total_kobo<>p_amount_kobo then raise exception 'vendor_enrollment_amount_mismatch'; end if;
  update public.payments set status='succeeded',paid_at=now(),provider_payload=p_payload
  where vendor_enrollment_id=p_enrollment_id and provider_reference=p_reference and status='pending';
  if not found then raise exception 'vendor_payment_reference_not_found'; end if;
  update public.vendor_enrollments set status='paid',paid_at=now() where id=p_enrollment_id;
  update public.vendor_packages set reserved_count=greatest(0,reserved_count-1),sold_count=sold_count+1 where id=v_enrollment.package_id;
end;
$apf$;
revoke all on function private.finalize_vendor_enrollment(uuid,text,bigint,jsonb) from public,anon,authenticated;
grant execute on function private.finalize_vendor_enrollment(uuid,text,bigint,jsonb) to service_role;
create or replace function public.finalize_vendor_enrollment(p_enrollment_id uuid,p_reference text,p_amount_kobo bigint,p_payload jsonb)
returns void language sql security invoker set search_path=''
as $apf$ select private.finalize_vendor_enrollment(p_enrollment_id,p_reference,p_amount_kobo,p_payload) $apf$;
revoke all on function public.finalize_vendor_enrollment(uuid,text,bigint,jsonb) from public,anon,authenticated;
grant execute on function public.finalize_vendor_enrollment(uuid,text,bigint,jsonb) to service_role;

create or replace function private.cancel_vendor_enrollment(p_enrollment_id uuid)
returns void language plpgsql security definer set search_path=''
as $apf$
declare v_enrollment public.vendor_enrollments%rowtype;
begin
  select * into v_enrollment from public.vendor_enrollments where id=p_enrollment_id for update;
  if not found or v_enrollment.status<>'pending' then return; end if;
  update public.vendor_enrollments set status='cancelled' where id=p_enrollment_id;
  update public.vendor_packages set reserved_count=greatest(0,reserved_count-1) where id=v_enrollment.package_id;
  update public.payments set status='failed' where vendor_enrollment_id=p_enrollment_id and status='pending';
end;
$apf$;
revoke all on function private.cancel_vendor_enrollment(uuid) from public,anon,authenticated;
grant execute on function private.cancel_vendor_enrollment(uuid) to service_role;
create or replace function public.cancel_vendor_enrollment(p_enrollment_id uuid)
returns void language sql security invoker set search_path=''
as $apf$ select private.cancel_vendor_enrollment(p_enrollment_id) $apf$;
revoke all on function public.cancel_vendor_enrollment(uuid) from public,anon,authenticated;
grant execute on function public.cancel_vendor_enrollment(uuid) to service_role;

-- PostgREST-visible wrappers are invoker functions, callable only by the server service role.
create or replace function public.create_ticket_order(p_user_id uuid,p_ticket_type_id uuid,p_quantity integer,p_promo_code text default null)
returns table(order_id uuid,total_kobo bigint,discount_kobo bigint)
language sql security invoker set search_path = ''
as $apf$ select * from private.create_ticket_order(p_user_id,p_ticket_type_id,p_quantity,p_promo_code) $apf$;
revoke all on function public.create_ticket_order(uuid,uuid,integer,text) from public,anon,authenticated;
grant execute on function public.create_ticket_order(uuid,uuid,integer,text) to service_role;


create or replace function private.cancel_ticket_order(p_order_id uuid)
returns void language plpgsql security definer set search_path = ''
as $apf$
declare v_order public.orders%rowtype;
begin
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or v_order.status<>'pending' then return; end if;
  update public.orders set status='cancelled' where id=p_order_id;
  update public.ticket_types tt set quantity_reserved=greatest(0,tt.quantity_reserved-x.qty)
  from (select ticket_type_id,sum(quantity)::integer qty from public.order_items where order_id=p_order_id group by ticket_type_id) x
  where tt.id=x.ticket_type_id;
  update public.payments set status='failed' where order_id=p_order_id and status='pending';
  update public.promotion_rules set reserved_redemptions=greatest(0,reserved_redemptions-1) where id=v_order.promotion_id;
end;
$apf$;
revoke all on function private.cancel_ticket_order(uuid) from public,anon,authenticated;
grant execute on function private.cancel_ticket_order(uuid) to service_role;

create or replace function public.cancel_ticket_order(p_order_id uuid)
returns void language sql security invoker set search_path = ''
as $apf$ select private.cancel_ticket_order(p_order_id) $apf$;
revoke all on function public.cancel_ticket_order(uuid) from public,anon,authenticated;
grant execute on function public.cancel_ticket_order(uuid) to service_role;

create or replace function public.finalize_paystack_order(p_order_id uuid,p_reference text,p_amount_kobo bigint,p_payload jsonb)
returns void language sql security invoker set search_path = ''
as $apf$ select private.finalize_paystack_order(p_order_id,p_reference,p_amount_kobo,p_payload) $apf$;
revoke all on function public.finalize_paystack_order(uuid,text,bigint,jsonb) from public,anon,authenticated;
grant execute on function public.finalize_paystack_order(uuid,text,bigint,jsonb) to service_role;


create or replace function private.save_oauth_state(p_hash text,p_owner uuid,p_vendor uuid,p_expiry timestamptz)
returns void language sql security definer set search_path=''
as $apf$ insert into private.oauth_states(state_hash,owner_user_id,vendor_id,expires_at) values(p_hash,p_owner,p_vendor,p_expiry) $apf$;
revoke all on function private.save_oauth_state(text,uuid,uuid,timestamptz) from public,anon,authenticated;
grant execute on function private.save_oauth_state(text,uuid,uuid,timestamptz) to service_role;
create or replace function public.save_oauth_state(p_hash text,p_owner uuid,p_vendor uuid,p_expiry timestamptz)
returns void language sql security invoker set search_path=''
as $apf$ select private.save_oauth_state(p_hash,p_owner,p_vendor,p_expiry) $apf$;
revoke all on function public.save_oauth_state(text,uuid,uuid,timestamptz) from public,anon,authenticated;
grant execute on function public.save_oauth_state(text,uuid,uuid,timestamptz) to service_role;

create or replace function private.consume_oauth_state(p_hash text)
returns table(owner_user_id uuid,vendor_id uuid) language plpgsql security definer set search_path=''
as $apf$
begin
  return query delete from private.oauth_states s where s.state_hash=p_hash and s.expires_at>now() returning s.owner_user_id,s.vendor_id;
end;
$apf$;
revoke all on function private.consume_oauth_state(text) from public,anon,authenticated;
grant execute on function private.consume_oauth_state(text) to service_role;
create or replace function public.consume_oauth_state(p_hash text)
returns table(owner_user_id uuid,vendor_id uuid) language sql security invoker set search_path=''
as $apf$ select * from private.consume_oauth_state(p_hash) $apf$;
revoke all on function public.consume_oauth_state(text) from public,anon,authenticated;
grant execute on function public.consume_oauth_state(text) to service_role;

create or replace function private.store_social_token(p_connection_id uuid,p_access text,p_refresh text,p_expiry timestamptz)
returns void language sql security definer set search_path=''
as $apf$
  insert into private.social_tokens(connection_id,access_token_ciphertext,refresh_token_ciphertext,expires_at)
  values(p_connection_id,p_access,p_refresh,p_expiry)
  on conflict(connection_id) do update set access_token_ciphertext=excluded.access_token_ciphertext,refresh_token_ciphertext=excluded.refresh_token_ciphertext,expires_at=excluded.expires_at,updated_at=now()
$apf$;
revoke all on function private.store_social_token(uuid,text,text,timestamptz) from public,anon,authenticated;
grant execute on function private.store_social_token(uuid,text,text,timestamptz) to service_role;
create or replace function public.store_social_token(p_connection_id uuid,p_access text,p_refresh text,p_expiry timestamptz)
returns void language sql security invoker set search_path=''
as $apf$ select private.store_social_token(p_connection_id,p_access,p_refresh,p_expiry) $apf$;
revoke all on function public.store_social_token(uuid,text,text,timestamptz) from public,anon,authenticated;
grant execute on function public.store_social_token(uuid,text,text,timestamptz) to service_role;

create or replace function private.read_social_token(p_connection_id uuid)
returns table(access_token_ciphertext text,refresh_token_ciphertext text,expires_at timestamptz)
language sql security definer set search_path=''
as $apf$ select t.access_token_ciphertext,t.refresh_token_ciphertext,t.expires_at from private.social_tokens t where t.connection_id=p_connection_id $apf$;
revoke all on function private.read_social_token(uuid) from public,anon,authenticated;
grant execute on function private.read_social_token(uuid) to service_role;
create or replace function public.read_social_token(p_connection_id uuid)
returns table(access_token_ciphertext text,refresh_token_ciphertext text,expires_at timestamptz)
language sql security invoker set search_path=''
as $apf$ select * from private.read_social_token(p_connection_id) $apf$;
revoke all on function public.read_social_token(uuid) from public,anon,authenticated;
grant execute on function public.read_social_token(uuid) to service_role;

-- Authorization helpers are private; exposed tables all use RLS.
alter table public.events enable row level security;
alter table public.profiles enable row level security;
alter table public.vendors enable row level security;
alter table public.vendor_products enable row level security;
alter table public.vendor_media enable row level security;
alter table public.ticket_types enable row level security;
alter table public.promotion_rules enable row level security;
alter table public.guest_interests enable row level security;
alter table public.vendor_interests enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.payments enable row level security;
alter table public.tickets enable row level security;
alter table public.social_connections enable row level security;
alter table public.vendor_orders enable row level security;
alter table public.vendor_order_items enable row level security;
alter table public.vendor_packages enable row level security;
alter table public.vendor_enrollments enable row level security;
alter table public.audit_logs enable row level security;
alter table public.performer_applications enable row level security;
alter table public.programme_items enable row level security;

create policy "published events are visible" on public.events for select to anon,authenticated using (status='published' or private.current_role()='organizer');
create policy "organizers manage events" on public.events for all to authenticated using (private.current_role()='organizer') with check (private.current_role()='organizer');

create policy "users read own profile" on public.profiles for select to authenticated using (id=auth.uid() or private.current_role()='organizer');
create policy "users update own contact details" on public.profiles for update to authenticated using (id=auth.uid()) with check (id=auth.uid() and role=private.current_role());

create policy "approved vendors public" on public.vendors for select to anon,authenticated using (status='approved' or owner_user_id=auth.uid() or private.current_role()='organizer');
create policy "vendor owner applies" on public.vendors for insert to authenticated with check (owner_user_id=auth.uid() and status='pending');
create policy "organizer manages vendors" on public.vendors for all to authenticated using (private.current_role()='organizer') with check (private.current_role()='organizer');

create policy "active vendor packages public" on public.vendor_packages for select to anon,authenticated using (is_active=true or private.current_role()='organizer');
create policy "organizers manage vendor packages" on public.vendor_packages for all to authenticated using (private.current_role()='organizer') with check (private.current_role()='organizer');
create policy "vendor owners read enrollments" on public.vendor_enrollments for select to authenticated using (user_id=auth.uid() or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()) or private.current_role()='organizer');

create policy "approved products are public" on public.vendor_products for select to anon,authenticated using (exists(select 1 from public.vendors v where v.id=vendor_id and v.status='approved') or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()) or private.current_role()='organizer');
create policy "vendor owner manages products" on public.vendor_products for all to authenticated using (exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid() and v.status='approved')) with check (exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid() and v.status='approved'));

create policy "approved vendor media is public" on public.vendor_media for select to anon,authenticated using ((moderation_status='approved' and exists(select 1 from public.vendors v where v.id=vendor_id and v.status='approved')) or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()) or private.current_role()='organizer');
create policy "vendor owner adds pending media" on public.vendor_media for insert to authenticated with check (moderation_status='pending' and exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()));
create policy "organizer moderates media" on public.vendor_media for all to authenticated using (private.current_role()='organizer') with check (private.current_role()='organizer');

create policy "active ticket types visible" on public.ticket_types for select to anon,authenticated using (is_active=true or private.current_role()='organizer');
create policy "organizer manages ticket types" on public.ticket_types for all to authenticated using (private.current_role()='organizer') with check (private.current_role()='organizer');
create policy "active promotions visible" on public.promotion_rules for select to anon,authenticated using (is_active=true or private.current_role()='organizer');
create policy "organizer manages promotions" on public.promotion_rules for all to authenticated using (private.current_role()='organizer') with check (private.current_role()='organizer');

create policy "guests manage own interests" on public.guest_interests for all to authenticated using (user_id=auth.uid() or private.current_role()='organizer') with check (user_id=auth.uid() or private.current_role()='organizer');
create policy "guest and vendor interest visibility" on public.vendor_interests for select to authenticated using (user_id=auth.uid() or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()) or private.current_role()='organizer');
create policy "guests create own vendor interest" on public.vendor_interests for insert to authenticated with check (user_id=auth.uid());
create policy "guests manage own orders" on public.orders for select to authenticated using (user_id=auth.uid() or private.current_role()='organizer');
create policy "guests create own orders" on public.orders for insert to authenticated with check (user_id=auth.uid() and status='pending');
create policy "organizers read all orders" on public.orders for all to authenticated using (private.current_role()='organizer') with check (private.current_role()='organizer');
create policy "users read own order items" on public.order_items for select to authenticated using (exists(select 1 from public.orders o where o.id=order_id and (o.user_id=auth.uid() or private.current_role()='organizer')));
create policy "users add items to own pending orders" on public.order_items for insert to authenticated with check (exists(select 1 from public.orders o where o.id=order_id and o.user_id=auth.uid() and o.status='pending'));
create policy "users read own payments" on public.payments for select to authenticated using (user_id=auth.uid() or private.current_role()='organizer');
create policy "ticket owners and organizers read tickets" on public.tickets for select to authenticated using (user_id=auth.uid() or private.current_role()='organizer');
create policy "owners manage social connections" on public.social_connections for select to authenticated using (owner_user_id=auth.uid() or private.current_role()='organizer');
create policy "owners request social connection" on public.social_connections for insert to authenticated with check (owner_user_id=auth.uid() and status='pending');
create policy "vendor owners see shop orders" on public.vendor_orders for select to authenticated using (customer_user_id=auth.uid() or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()) or private.current_role()='organizer');
create policy "customers create vendor orders" on public.vendor_orders for insert to authenticated with check (customer_user_id=auth.uid() and status='pending');
create policy "vendor order items visible to parties" on public.vendor_order_items for select to authenticated using (exists(select 1 from public.vendor_orders o where o.id=vendor_order_id and (o.customer_user_id=auth.uid() or exists(select 1 from public.vendors v where v.id=o.vendor_id and v.owner_user_id=auth.uid()) or private.current_role()='organizer')));
create policy "performers read own applications" on public.performer_applications for select to authenticated using (user_id=auth.uid() or private.current_role()='organizer');
create policy "performers submit own applications" on public.performer_applications for insert to authenticated with check (user_id=auth.uid() and status='pending');
create policy "organizers manage performer applications" on public.performer_applications for all to authenticated using (private.current_role()='organizer') with check (private.current_role()='organizer');
create policy "published programme visible" on public.programme_items for select to anon,authenticated using (is_published=true or private.current_role()='organizer');
create policy "organizers manage programme" on public.programme_items for all to authenticated using (private.current_role()='organizer') with check (private.current_role()='organizer');
create policy "organizers read audit logs" on public.audit_logs for select to authenticated using (private.current_role()='organizer');

-- Vendor analytics are derived from explicit, opted-in interests and completed payments, never invented forecasts.
create or replace view public.vendor_analytics with (security_invoker=true) as
select v.id as vendor_id,
       v.owner_user_id,
       v.business_name,
       coalesce(i.interested_customers,0) as interested_customers,
       coalesce(i.enquiries,0) as enquiries,
       coalesce(s.paid_orders,0) as paid_orders,
       coalesce(s.shop_gross_kobo,0)::bigint as shop_gross_kobo
from public.vendors v
left join (
  select vendor_id,count(distinct user_id) as interested_customers,
         count(*) filter (where interest_type='enquiry') as enquiries
  from public.vendor_interests group by vendor_id
) i on i.vendor_id=v.id
left join (
  select so.vendor_id,count(distinct so.id) as paid_orders,
         coalesce(sum(soi.line_total_kobo),0)::bigint as shop_gross_kobo
  from public.vendor_orders so
  left join public.vendor_order_items soi on soi.vendor_order_id=so.id
  where so.status='paid' group by so.vendor_id
) s on s.vendor_id=v.id;

grant select on public.events,public.vendors,public.vendor_products,public.vendor_media,public.vendor_packages,public.ticket_types,public.promotion_rules,public.programme_items to anon,authenticated;
grant insert,update,delete on public.events,public.vendor_packages,public.ticket_types,public.promotion_rules,public.programme_items to authenticated;
grant select on public.profiles to authenticated;
grant update(display_name,phone) on public.profiles to authenticated;
grant select,insert,update on public.vendors to authenticated;
grant select,insert,update,delete on public.vendor_products,public.vendor_media to authenticated;
grant select,insert on public.guest_interests,public.vendor_interests to authenticated;
grant select on public.orders,public.order_items to authenticated;
grant select on public.vendor_orders,public.vendor_order_items to authenticated;
grant select on public.payments,public.tickets,public.social_connections,public.audit_logs,public.vendor_enrollments to authenticated;
grant select,insert on public.performer_applications to authenticated;
grant select,insert,update,delete on public.programme_items to authenticated;
grant select on public.vendor_analytics to authenticated;
grant usage on schema private to service_role;

-- Private vendor storage bucket. Object policies keep uploads in each vendor's own folder.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('festival-vendor-media','festival-vendor-media',false,52428800,array['image/jpeg','image/png','image/webp','video/mp4','video/webm'])
on conflict (id) do nothing;

create policy "vendors upload own media" on storage.objects for insert to authenticated
with check (bucket_id='festival-vendor-media' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "vendors read own media" on storage.objects for select to authenticated
using (bucket_id='festival-vendor-media' and ((storage.foldername(name))[1]=auth.uid()::text or private.current_role()='organizer'));
create policy "public can view approved vendor media" on storage.objects for select to anon,authenticated
using (bucket_id='festival-vendor-media' and exists(
  select 1 from public.vendor_media m join public.vendors v on v.id=m.vendor_id
  where m.storage_path=name and m.moderation_status='approved' and v.status='approved'
));


-- Server-only vendor product checkout. Prices are read from approved products under row locks.
create or replace function private.create_vendor_product_order(p_user_id uuid,p_vendor_id uuid,p_items jsonb)
returns table(order_id uuid,total_kobo bigint)
language plpgsql security definer set search_path=''
as $fn$
declare v_vendor public.vendors%rowtype; v_product public.vendor_products%rowtype; v_item jsonb; v_product_id uuid; v_quantity integer; v_total bigint:=0; v_order uuid;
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
    v_total:=v_total+(v_product.price_kobo*v_quantity);
  end loop;
  if v_total<1 then raise exception 'invalid_order_total'; end if;
  insert into public.vendor_orders(vendor_id,customer_user_id,status,total_kobo,currency)
  values(p_vendor_id,p_user_id,'pending',v_total,'NGN') returning id into v_order;
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_product_id:=(v_item->>'product_id')::uuid; v_quantity:=(v_item->>'quantity')::integer;
    select * into v_product from public.vendor_products where id=v_product_id and vendor_id=p_vendor_id and is_available=true;
    insert into public.vendor_order_items(vendor_order_id,product_id,quantity,unit_price_kobo,line_total_kobo)
    values(v_order,v_product.id,v_quantity,v_product.price_kobo,v_product.price_kobo*v_quantity);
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

create or replace function private.finalize_vendor_product_order(p_order_id uuid,p_reference text,p_amount_kobo bigint,p_payload jsonb)
returns void language plpgsql security definer set search_path=''
as $fn$
declare v_order public.vendor_orders%rowtype;
begin
  select * into v_order from public.vendor_orders where id=p_order_id for update;
  if not found then raise exception 'vendor_order_not_found'; end if;
  if v_order.status='paid' then return; end if;
  if v_order.status<>'pending' or v_order.total_kobo<>p_amount_kobo then raise exception 'vendor_order_amount_mismatch'; end if;
  update public.payments set status='succeeded',paid_at=now(),provider_payload=p_payload
  where vendor_order_id=p_order_id and provider_reference=p_reference and status='pending';
  if not found then raise exception 'vendor_order_payment_reference_not_found'; end if;
  update public.vendor_orders set status='paid',paid_at=now() where id=p_order_id;
end;
$fn$;
revoke all on function private.finalize_vendor_product_order(uuid,text,bigint,jsonb) from public,anon,authenticated;
grant execute on function private.finalize_vendor_product_order(uuid,text,bigint,jsonb) to service_role;
create or replace function public.finalize_vendor_product_order(p_order_id uuid,p_reference text,p_amount_kobo bigint,p_payload jsonb)
returns void language sql security invoker set search_path=''
as $fn$ select private.finalize_vendor_product_order(p_order_id,p_reference,p_amount_kobo,p_payload) $fn$;
revoke all on function public.finalize_vendor_product_order(uuid,text,bigint,jsonb) from public,anon,authenticated;
grant execute on function public.finalize_vendor_product_order(uuid,text,bigint,jsonb) to service_role;

create or replace function private.cancel_vendor_product_order(p_order_id uuid)
returns void language plpgsql security definer set search_path=''
as $fn$
begin
  update public.vendor_orders set status='cancelled' where id=p_order_id and status='pending';
  update public.payments set status='failed' where vendor_order_id=p_order_id and status='pending';
end;
$fn$;
revoke all on function private.cancel_vendor_product_order(uuid) from public,anon,authenticated;
grant execute on function private.cancel_vendor_product_order(uuid) to service_role;
create or replace function public.cancel_vendor_product_order(p_order_id uuid)
returns void language sql security invoker set search_path=''
as $fn$ select private.cancel_vendor_product_order(p_order_id) $fn$;
revoke all on function public.cancel_vendor_product_order(uuid) from public,anon,authenticated;
grant execute on function public.cancel_vendor_product_order(uuid) to service_role;


-- Vendors can update fulfilment progress only for their own verified paid orders.
create or replace function public.update_vendor_order_fulfillment(p_order_id uuid,p_status text,p_notes text default null)
returns void language plpgsql security definer set search_path=''
as $fn$
begin
  if p_status not in ('preparing','ready_for_pickup','dispatched','completed') then raise exception 'invalid_fulfillment_status'; end if;
  update public.vendor_orders o set fulfillment_status=p_status,delivery_notes=left(coalesce(p_notes,''),1000)
  from public.vendors v
  where o.id=p_order_id and o.vendor_id=v.id and v.owner_user_id=auth.uid() and o.status='paid';
  if not found then raise exception 'paid_vendor_order_not_found_or_not_owned'; end if;
end;
$fn$;
revoke all on function public.update_vendor_order_fulfillment(uuid,text,text) from public,anon;
grant execute on function public.update_vendor_order_fulfillment(uuid,text,text) to authenticated;


-- Instagram-only editorial and marketing stories. Public visitors can read published
-- stories; only the organizer can create, edit, publish or remove them.
create table public.festival_stories (
  id uuid primary key default gen_random_uuid(),
  headline text not null check (char_length(headline) between 8 and 140),
  summary text not null check (char_length(summary) between 20 and 360),
  story_body text not null check (char_length(story_body) between 30 and 6000),
  subject text not null check (char_length(subject) between 2 and 120),
  category text not null default 'highlight' check (category in ('news','food','people','culture','music','vendor','highlight')),
  instagram_permalink text not null check (instagram_permalink ~* '^https?://(www\.)?instagram\.com/'),
  instagram_handle text,
  cover_image_url text,
  image_rights_confirmed boolean not null default false,
  related_section text not null default 'experience' check (related_section in ('experience','cuisines','program','vendors','tickets','portals')),
  is_published boolean not null default false,
  published_at timestamptz,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (cover_image_url is null or image_rights_confirmed = true)
);
create index festival_stories_public_idx on public.festival_stories(is_published,published_at desc);
alter table public.festival_stories enable row level security;
create policy "published festival stories are public" on public.festival_stories
  for select to anon,authenticated using (is_published=true or private.current_role()='organizer');
create policy "organizers manage festival stories" on public.festival_stories
  for all to authenticated using (private.current_role()='organizer')
  with check (private.current_role()='organizer' and created_by=auth.uid());


-- Private creative dissections are retained for organizers only, never exposed in the public story feed.
create table public.instagram_creative_reviews (
  id uuid primary key default gen_random_uuid(),
  story_id uuid references public.festival_stories(id) on delete set null,
  source_permalink text not null check (source_permalink ~* '^https?://(www\.)?instagram\.com/'),
  subject text not null check (char_length(subject) between 2 and 120),
  visual_analysis text not null check (char_length(visual_analysis) between 20 and 3000),
  marketing_angle text not null check (char_length(marketing_angle) between 20 and 2000),
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);
alter table public.instagram_creative_reviews enable row level security;
create policy "organizers manage Instagram creative reviews" on public.instagram_creative_reviews
  for all to authenticated using (private.current_role()='organizer')
  with check (private.current_role()='organizer' and created_by=auth.uid());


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
create policy "customers create own booking enquiries" on public.vendor_booking_enquiries for insert to authenticated with check (user_id=auth.uid());
create policy "customers and assigned vendors read booking enquiries" on public.vendor_booking_enquiries for select to authenticated using (user_id=auth.uid() or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()) or private.current_role()='organizer');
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


-- Fresh-install equivalents of migrations 202612070013 and 202612070014.
-- 202612070013: event planning, vendor quotes, verified reviews and loyalty
-- Additive migration. Every exposed table has RLS and explicit Data API grants.

create table if not exists public.event_plans (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  title text not null check (length(trim(title)) between 3 and 140),
  event_type text not null,
  event_date date,
  venue text,
  guest_count integer not null default 1 check (guest_count between 1 and 10000),
  budget_min_kobo bigint check (budget_min_kobo is null or budget_min_kobo >= 0),
  budget_max_kobo bigint check (budget_max_kobo is null or budget_max_kobo >= 0),
  notes text,
  status text not null default 'submitted' check (status in ('draft','submitted','planning','booked','completed','cancelled')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (budget_min_kobo is null or budget_max_kobo is null or budget_max_kobo >= budget_min_kobo)
);
create index if not exists event_plans_user_created_idx on public.event_plans(user_id,created_at desc);
alter table public.event_plans enable row level security;
drop policy if exists "customers read own event plans" on public.event_plans;
create policy "customers read own event plans" on public.event_plans for select to authenticated using ((select auth.uid())=user_id or private.current_role()='organizer');
drop policy if exists "customers create own event plans" on public.event_plans;
create policy "customers create own event plans" on public.event_plans for insert to authenticated with check ((select auth.uid())=user_id);
drop policy if exists "customers update own draft event plans" on public.event_plans;
create policy "customers update own draft event plans" on public.event_plans for update to authenticated using (((select auth.uid())=user_id and status in ('draft','submitted')) or private.current_role()='organizer') with check ((select auth.uid())=user_id or private.current_role()='organizer');

create table if not exists public.event_plan_tasks (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.event_plans(id) on delete cascade,
  title text not null check (length(trim(title)) between 2 and 180),
  due_date date,
  is_complete boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.event_plan_tasks enable row level security;
drop policy if exists "plan owners and organizers manage event tasks" on public.event_plan_tasks;
create policy "plan owners and organizers manage event tasks" on public.event_plan_tasks for all to authenticated
using (exists(select 1 from public.event_plans p where p.id=plan_id and (p.user_id=(select auth.uid()) or private.current_role()='organizer')))
with check (exists(select 1 from public.event_plans p where p.id=plan_id and (p.user_id=(select auth.uid()) or private.current_role()='organizer')));

create table if not exists public.event_vendor_quotes (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.event_plans(id) on delete cascade,
  vendor_id uuid not null references public.vendors(id) on delete cascade,
  amount_kobo bigint not null check (amount_kobo >= 0),
  inclusions text not null,
  expires_at timestamptz,
  status text not null default 'quoted' check (status in ('quoted','accepted','declined','withdrawn','expired')),
  vendor_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(plan_id,vendor_id)
);
create index if not exists event_vendor_quotes_plan_idx on public.event_vendor_quotes(plan_id,created_at desc);
alter table public.event_vendor_quotes enable row level security;
drop policy if exists "planners vendors and organizers read quotes" on public.event_vendor_quotes;
create policy "planners vendors and organizers read quotes" on public.event_vendor_quotes for select to authenticated
using (exists(select 1 from public.event_plans p where p.id=plan_id and p.user_id=(select auth.uid())) or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=(select auth.uid())) or private.current_role()='organizer');
drop policy if exists "approved vendors create own quotes" on public.event_vendor_quotes;
create policy "approved vendors create own quotes" on public.event_vendor_quotes for insert to authenticated
with check (exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=(select auth.uid()) and v.status='approved') and exists(select 1 from public.event_plans p where p.id=plan_id and p.status in ('submitted','planning')));
drop policy if exists "vendors update own quotes" on public.event_vendor_quotes;
create policy "vendors update own quotes" on public.event_vendor_quotes for update to authenticated
using (exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=(select auth.uid())) or private.current_role()='organizer')
with check (exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=(select auth.uid())) or private.current_role()='organizer');

create or replace function private.accept_event_vendor_quote(p_quote_id uuid)
returns void language plpgsql security definer set search_path=''
as $fn$
declare v_quote public.event_vendor_quotes%rowtype;
begin
  if auth.uid() is null then raise exception 'authentication_required'; end if;
  select q.* into v_quote from public.event_vendor_quotes q join public.event_plans p on p.id=q.plan_id
  where q.id=p_quote_id and p.user_id=auth.uid() for update of q;
  if not found then raise exception 'quote_not_found'; end if;
  if v_quote.status<>'quoted' or (v_quote.expires_at is not null and v_quote.expires_at<now()) then raise exception 'quote_not_available'; end if;
  update public.event_vendor_quotes set status='accepted',updated_at=now() where id=p_quote_id;
  update public.event_vendor_quotes set status='declined',updated_at=now() where plan_id=v_quote.plan_id and id<>p_quote_id and status='quoted';
  update public.event_plans set status='planning',updated_at=now() where id=v_quote.plan_id;
end;
$fn$;
revoke all on function private.accept_event_vendor_quote(uuid) from public,anon,authenticated;
grant usage on schema private to authenticated;
grant execute on function private.accept_event_vendor_quote(uuid) to authenticated;
create or replace function public.accept_event_vendor_quote(p_quote_id uuid)
returns void language sql security invoker set search_path=''
as $fn$ select private.accept_event_vendor_quote(p_quote_id) $fn$;
revoke all on function public.accept_event_vendor_quote(uuid) from public,anon,authenticated;
grant execute on function public.accept_event_vendor_quote(uuid) to authenticated;

create table if not exists public.vendor_reviews (
  id uuid primary key default gen_random_uuid(),
  vendor_order_id uuid not null references public.vendor_orders(id) on delete cascade,
  vendor_id uuid not null references public.vendors(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  rating integer not null check (rating between 1 and 5),
  review_text text check (review_text is null or length(review_text)<=1200),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  unique(vendor_order_id,user_id)
);
create index if not exists vendor_reviews_vendor_status_idx on public.vendor_reviews(vendor_id,status,created_at desc);
alter table public.vendor_reviews enable row level security;
drop policy if exists "public read approved vendor reviews" on public.vendor_reviews;
create policy "public read approved vendor reviews" on public.vendor_reviews for select to anon,authenticated
using (status='approved' or user_id=(select auth.uid()) or exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=(select auth.uid())) or private.current_role()='organizer');
drop policy if exists "customers review own completed orders" on public.vendor_reviews;
create policy "customers review own completed orders" on public.vendor_reviews for insert to authenticated
with check (user_id=(select auth.uid()) and exists(select 1 from public.vendor_orders o where o.id=vendor_order_id and o.vendor_id=vendor_id and o.customer_user_id=(select auth.uid()) and o.status='paid' and o.fulfillment_status='completed'));
drop policy if exists "review moderators update status" on public.vendor_reviews;
create policy "review moderators update status" on public.vendor_reviews for update to authenticated
using (private.current_role()='organizer') with check (private.current_role()='organizer');

create table if not exists public.loyalty_wallets (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  points_balance bigint not null default 0 check (points_balance>=0),
  updated_at timestamptz not null default now()
);
create table if not exists public.loyalty_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  points_delta bigint not null check (points_delta<>0),
  reason text not null,
  source_type text not null check (source_type in ('ticket_order','vendor_order','admin_adjustment')),
  source_id uuid,
  created_at timestamptz not null default now(),
  unique(source_type,source_id)
);
create index if not exists loyalty_transactions_user_created_idx on public.loyalty_transactions(user_id,created_at desc);
alter table public.loyalty_wallets enable row level security;
alter table public.loyalty_transactions enable row level security;
drop policy if exists "users read own loyalty wallet" on public.loyalty_wallets;
create policy "users read own loyalty wallet" on public.loyalty_wallets for select to authenticated using (user_id=(select auth.uid()) or private.current_role()='organizer');
drop policy if exists "users read own loyalty transactions" on public.loyalty_transactions;
create policy "users read own loyalty transactions" on public.loyalty_transactions for select to authenticated using (user_id=(select auth.uid()) or private.current_role()='organizer');

create or replace function private.award_festival_loyalty_points()
returns trigger language plpgsql security definer set search_path=''
as $fn$
declare v_user_id uuid; v_amount bigint; v_points bigint; v_source text; v_inserted uuid;
begin
  if tg_table_name='orders' then
    if new.status<>'paid' or (tg_op='UPDATE' and old.status='paid') then return new; end if;
    v_user_id:=new.user_id; v_amount:=new.total_kobo; v_source:='ticket_order';
  else
    if new.status<>'paid' or (tg_op='UPDATE' and old.status='paid') then return new; end if;
    v_user_id:=new.customer_user_id; v_amount:=new.total_kobo; v_source:='vendor_order';
  end if;
  v_points:=floor(v_amount::numeric/100000)::bigint;
  if v_points<1 then return new; end if;
  insert into public.loyalty_transactions(user_id,points_delta,reason,source_type,source_id)
  values(v_user_id,v_points,'Festival purchase reward',v_source,new.id)
  on conflict(source_type,source_id) do nothing returning id into v_inserted;
  if v_inserted is not null then
    insert into public.loyalty_wallets(user_id,points_balance) values(v_user_id,v_points)
    on conflict(user_id) do update set points_balance=public.loyalty_wallets.points_balance+excluded.points_balance,updated_at=now();
  end if;
  return new;
end;
$fn$;
revoke all on function private.award_festival_loyalty_points() from public,anon,authenticated;
drop trigger if exists award_loyalty_after_ticket_payment on public.orders;
create trigger award_loyalty_after_ticket_payment after insert or update of status on public.orders for each row execute function private.award_festival_loyalty_points();
drop trigger if exists award_loyalty_after_vendor_payment on public.vendor_orders;
create trigger award_loyalty_after_vendor_payment after insert or update of status on public.vendor_orders for each row execute function private.award_festival_loyalty_points();

grant select,insert,update,delete on public.event_plans,public.event_plan_tasks,public.event_vendor_quotes,public.vendor_reviews,public.loyalty_wallets,public.loyalty_transactions to authenticated;
grant select on public.vendor_reviews to anon;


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


-- Fresh-install equivalent of migration 202612070015.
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


-- Fresh-install equivalent of migration 202612070016.
-- Referral invitations with purchase-qualified, one-time points rewards.
create table if not exists public.referral_codes (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  code text not null unique check (code ~ '^APF-[A-F0-9]{8}$'),
  created_at timestamptz not null default now()
);
create table if not exists public.referral_uses (
  id uuid primary key default gen_random_uuid(),
  referrer_user_id uuid not null references public.profiles(id) on delete cascade,
  referred_user_id uuid not null references public.profiles(id) on delete cascade,
  referral_code text not null,
  status text not null default 'pending' check (status in ('pending','rewarded','expired')),
  created_at timestamptz not null default now(),
  rewarded_at timestamptz,
  unique(referred_user_id),
  check (referrer_user_id<>referred_user_id)
);
alter table public.referral_codes enable row level security;
alter table public.referral_uses enable row level security;
drop policy if exists "users read own referral code" on public.referral_codes;
create policy "users read own referral code" on public.referral_codes for select to authenticated using (user_id=(select auth.uid()));
drop policy if exists "users read their referral activity" on public.referral_uses;
create policy "users read their referral activity" on public.referral_uses for select to authenticated using (referrer_user_id=(select auth.uid()) or referred_user_id=(select auth.uid()));
grant select on public.referral_codes,public.referral_uses to authenticated;
revoke insert,update,delete on public.referral_codes,public.referral_uses from authenticated;

create or replace function private.ensure_festival_referral_code()
returns trigger language plpgsql security definer set search_path=''
as $fn$
begin
  insert into public.referral_codes(user_id,code)
  values(new.id,'APF-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8)))
  on conflict(user_id) do nothing;
  return new;
end;
$fn$;
revoke all on function private.ensure_festival_referral_code() from public,anon,authenticated;
drop trigger if exists create_festival_referral_code on public.profiles;
create trigger create_festival_referral_code after insert on public.profiles for each row execute function private.ensure_festival_referral_code();
insert into public.referral_codes(user_id,code)
select p.id,'APF-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8))
from public.profiles p on conflict(user_id) do nothing;

create or replace function private.claim_festival_referral_code(p_code text)
returns void language plpgsql security definer set search_path=''
as $fn$
declare v_referrer uuid;
begin
  if auth.uid() is null then raise exception 'authentication_required'; end if;
  select user_id into v_referrer from public.referral_codes where code=upper(trim(p_code));
  if not found then raise exception 'referral_code_not_found'; end if;
  if v_referrer=auth.uid() then raise exception 'cannot_refer_yourself'; end if;
  if exists(select 1 from public.referral_uses where referred_user_id=auth.uid()) then raise exception 'referral_already_claimed'; end if;
  insert into public.referral_uses(referrer_user_id,referred_user_id,referral_code)
  values(v_referrer,auth.uid(),upper(trim(p_code)));
end;
$fn$;
revoke all on function private.claim_festival_referral_code(text) from public,anon,authenticated;
grant execute on function private.claim_festival_referral_code(text) to authenticated;
create or replace function public.claim_festival_referral_code(p_code text)
returns void language sql security invoker set search_path=''
as $fn$ select private.claim_festival_referral_code(p_code) $fn$;
revoke all on function public.claim_festival_referral_code(text) from public,anon,authenticated;
grant execute on function public.claim_festival_referral_code(text) to authenticated;

alter table public.loyalty_transactions drop constraint if exists loyalty_transactions_source_type_check;
alter table public.loyalty_transactions add constraint loyalty_transactions_source_type_check
check (source_type in ('ticket_order','vendor_order','admin_adjustment','referral_reward'));
alter table public.loyalty_transactions drop constraint if exists loyalty_transactions_source_type_source_id_key;
alter table public.loyalty_transactions add constraint loyalty_transactions_user_source_unique unique(user_id,source_type,source_id);
revoke insert,update,delete on public.loyalty_wallets,public.loyalty_transactions from authenticated;

create or replace function private.award_festival_referral_reward()
returns trigger language plpgsql security definer set search_path=''
as $fn$
declare v_user uuid; v_order_created timestamptz; v_referral public.referral_uses%rowtype; v_reward constant bigint:=100;
begin
  if tg_table_name='orders' then v_user:=new.user_id; else v_user:=new.customer_user_id; end if;
  v_order_created:=new.created_at;
  select * into v_referral from public.referral_uses
  where referred_user_id=v_user and status='pending' and created_at<=v_order_created
  for update;
  if not found then return new; end if;
  update public.referral_uses set status='rewarded',rewarded_at=now() where id=v_referral.id;
  insert into public.loyalty_transactions(user_id,points_delta,reason,source_type,source_id)
  values
    (v_referral.referrer_user_id,v_reward,'Referral reward for a qualifying first purchase','referral_reward',v_referral.id),
    (v_referral.referred_user_id,v_reward,'Welcome reward for a qualifying first purchase','referral_reward',v_referral.id)
  on conflict(user_id,source_type,source_id) do nothing;
  insert into public.loyalty_wallets(user_id,points_balance)
  values(v_referral.referrer_user_id,v_reward),(v_referral.referred_user_id,v_reward)
  on conflict(user_id) do update set points_balance=public.loyalty_wallets.points_balance+excluded.points_balance,updated_at=now();
  return new;
end;
$fn$;
revoke all on function private.award_festival_referral_reward() from public,anon,authenticated;
drop trigger if exists award_referral_after_ticket_payment on public.orders;
create trigger award_referral_after_ticket_payment after update of status on public.orders
for each row when (old.status is distinct from new.status and new.status='paid')
execute function private.award_festival_referral_reward();
drop trigger if exists award_referral_after_vendor_payment on public.vendor_orders;
create trigger award_referral_after_vendor_payment after update of status on public.vendor_orders
for each row when (old.status is distinct from new.status and new.status='paid')
execute function private.award_festival_referral_reward();


-- Fresh-install equivalent of migration 202612070017.
-- Referral bonus eligibility: first paid purchase after claiming, at least NGN 1,000.
create or replace function private.award_festival_referral_reward()
returns trigger language plpgsql security definer set search_path=''
as $fn$
declare
  v_user uuid;
  v_order_created timestamptz;
  v_amount bigint;
  v_referral public.referral_uses%rowtype;
  v_reward constant bigint:=100;
begin
  if tg_table_name='orders' then
    v_user:=new.user_id;
  else
    v_user:=new.customer_user_id;
  end if;
  v_order_created:=new.created_at;
  v_amount:=new.total_kobo;
  if v_amount<100000 then return new; end if;
  select * into v_referral from public.referral_uses
  where referred_user_id=v_user and status='pending' and created_at<=v_order_created
  for update;
  if not found then return new; end if;
  if exists(select 1 from public.orders o where o.user_id=v_user and o.status='paid' and o.created_at<v_referral.created_at)
     or exists(select 1 from public.vendor_orders o where o.customer_user_id=v_user and o.status='paid' and o.created_at<v_referral.created_at) then
    update public.referral_uses set status='expired' where id=v_referral.id;
    return new;
  end if;
  update public.referral_uses set status='rewarded',rewarded_at=now() where id=v_referral.id;
  insert into public.loyalty_transactions(user_id,points_delta,reason,source_type,source_id)
  values
    (v_referral.referrer_user_id,v_reward,'Referral reward for a qualifying first purchase','referral_reward',v_referral.id),
    (v_referral.referred_user_id,v_reward,'Welcome reward for a qualifying first purchase','referral_reward',v_referral.id)
  on conflict(user_id,source_type,source_id) do nothing;
  insert into public.loyalty_wallets(user_id,points_balance)
  values(v_referral.referrer_user_id,v_reward),(v_referral.referred_user_id,v_reward)
  on conflict(user_id) do update set points_balance=public.loyalty_wallets.points_balance+excluded.points_balance,updated_at=now();
  return new;
end;
$fn$;
revoke all on function private.award_festival_referral_reward() from public,anon,authenticated;


-- Fresh-install equivalent of the Food Passport, rewards, refunds and notifications migration.
-- Food Passport, rewards catalogue, refunds and notifications.
create table if not exists public.food_passport_stamps(id uuid primary key default gen_random_uuid(),user_id uuid not null references public.profiles(id) on delete cascade,event_id uuid not null references public.events(id) on delete cascade,stamp_key text not null,stamp_name text not null,vendor_id uuid references public.vendors(id) on delete set null,source text not null check(source in ('ticket_checkin','vendor_scan','organizer_award')),issued_by uuid references public.profiles(id) on delete set null,created_at timestamptz not null default now(),unique(user_id,event_id,stamp_key));
alter table public.food_passport_stamps enable row level security;
revoke all on public.food_passport_stamps from anon,authenticated;
grant select on public.food_passport_stamps to authenticated;
drop policy if exists "guests read own passport stamps" on public.food_passport_stamps;
create policy "guests read own passport stamps" on public.food_passport_stamps for select to authenticated using(user_id=(select auth.uid()) or private.has_permission('passport.manage'));

create table if not exists public.loyalty_rewards(id uuid primary key default gen_random_uuid(),name text not null check(length(name) between 2 and 120),description text,points_cost bigint not null check(points_cost>0),stock_total integer,stock_redeemed integer not null default 0 check(stock_redeemed>=0),is_active boolean not null default false,starts_at timestamptz,ends_at timestamptz,created_at timestamptz not null default now(),check(stock_total is null or (stock_total>=0 and stock_redeemed<=stock_total)));
alter table public.loyalty_rewards enable row level security;
grant select on public.loyalty_rewards to anon,authenticated;
grant insert,update,delete on public.loyalty_rewards to authenticated;
drop policy if exists "public read active loyalty rewards" on public.loyalty_rewards;
create policy "public read active loyalty rewards" on public.loyalty_rewards for select to anon,authenticated using((is_active=true and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>now())) or private.has_permission('loyalty.manage'));
drop policy if exists "organizers manage loyalty rewards" on public.loyalty_rewards;
create policy "organizers manage loyalty rewards" on public.loyalty_rewards for all to authenticated using(private.has_permission('loyalty.manage')) with check(private.has_permission('loyalty.manage'));

create table if not exists public.loyalty_redemptions(id uuid primary key default gen_random_uuid(),user_id uuid not null references public.profiles(id) on delete cascade,reward_id uuid not null references public.loyalty_rewards(id),points_cost bigint not null check(points_cost>0),status text not null default 'pending' check(status in ('pending','approved','fulfilled','rejected','cancelled')),fulfillment_note text,reviewed_by uuid references public.profiles(id) on delete set null,created_at timestamptz not null default now(),reviewed_at timestamptz,fulfilled_at timestamptz);
alter table public.loyalty_redemptions enable row level security;
grant select on public.loyalty_redemptions to authenticated;
drop policy if exists "users read own reward redemptions" on public.loyalty_redemptions;
create policy "users read own reward redemptions" on public.loyalty_redemptions for select to authenticated using(user_id=(select auth.uid()) or private.has_permission('loyalty.manage'));

create table if not exists public.refund_requests(id uuid primary key default gen_random_uuid(),payment_id uuid not null references public.payments(id),user_id uuid not null references public.profiles(id),amount_kobo bigint not null check(amount_kobo>0),reason text not null check(length(reason) between 8 and 1500),status text not null default 'pending' check(status in ('pending','processing','processed','rejected','failed')),provider_refund_reference text,provider_payload jsonb,reviewed_by uuid references public.profiles(id),created_at timestamptz not null default now(),updated_at timestamptz not null default now(),processed_at timestamptz);
alter table public.refund_requests enable row level security;
grant select on public.refund_requests to authenticated;
drop policy if exists "customers and finance read refund requests" on public.refund_requests;
create policy "customers and finance read refund requests" on public.refund_requests for select to authenticated using(user_id=(select auth.uid()) or private.has_permission('finance.read'));

create table if not exists public.festival_notifications(id uuid primary key default gen_random_uuid(),user_id uuid not null references public.profiles(id) on delete cascade,notification_type text not null,title text not null,body text not null,data jsonb not null default '{}'::jsonb,read_at timestamptz,email_status text not null default 'queued' check(email_status in ('queued','sent','failed','skipped')),email_error text,created_at timestamptz not null default now());
alter table public.festival_notifications enable row level security;
grant select,update on public.festival_notifications to authenticated;
drop policy if exists "users read own notifications" on public.festival_notifications;
create policy "users read own notifications" on public.festival_notifications for select to authenticated using(user_id=(select auth.uid()));
drop policy if exists "users mark own notifications read" on public.festival_notifications;
create policy "users mark own notifications read" on public.festival_notifications for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));

alter table public.loyalty_transactions drop constraint if exists loyalty_transactions_source_type_check;
alter table public.loyalty_transactions add constraint loyalty_transactions_source_type_check check(source_type in ('ticket_order','vendor_order','admin_adjustment','referral_reward','passport_redemption','redemption_refund'));

create or replace function private.redeem_festival_reward(p_reward_id uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r public.loyalty_rewards%rowtype; rid uuid;
begin
 if u is null then raise exception 'authentication_required'; end if;
 select * into r from public.loyalty_rewards where id=p_reward_id and is_active and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>now()) for update;
 if not found then raise exception 'reward_not_available'; end if;
 if r.stock_total is not null and r.stock_redeemed>=r.stock_total then raise exception 'reward_out_of_stock'; end if;
 update public.loyalty_wallets set points_balance=points_balance-r.points_cost,updated_at=now() where user_id=u and points_balance>=r.points_cost;
 if not found then raise exception 'insufficient_points'; end if;
 insert into public.loyalty_redemptions(user_id,reward_id,points_cost) values(u,p_reward_id,r.points_cost) returning id into rid;
 insert into public.loyalty_transactions(user_id,points_delta,reason,source_type,source_id) values(u,-r.points_cost,'Redeemed: '||r.name,'passport_redemption',rid);
 update public.loyalty_rewards set stock_redeemed=stock_redeemed+1 where id=p_reward_id; return rid;
end $$;
revoke all on function private.redeem_festival_reward(uuid) from public,anon,authenticated;
create or replace function public.redeem_festival_reward(p_reward_id uuid) returns uuid language sql security invoker set search_path='' as $$ select private.redeem_festival_reward(p_reward_id) $$;
revoke all on function public.redeem_festival_reward(uuid) from public,anon; grant execute on function public.redeem_festival_reward(uuid) to authenticated;

create or replace function private.review_festival_redemption(p_redemption_id uuid,p_decision text,p_note text default null) returns void language plpgsql security definer set search_path='' as $$
declare r public.loyalty_redemptions%rowtype;
begin
 if not private.has_permission('loyalty.manage') then raise exception 'loyalty_manage_permission_required'; end if;
 if p_decision not in ('fulfilled','rejected') then raise exception 'invalid_redemption_decision'; end if;
 select * into r from public.loyalty_redemptions where id=p_redemption_id for update;
 if not found or r.status<>'pending' then raise exception 'redemption_not_pending'; end if;
 update public.loyalty_redemptions set status=p_decision,fulfillment_note=left(coalesce(p_note,''),1000),reviewed_by=auth.uid(),reviewed_at=now(),fulfilled_at=case when p_decision='fulfilled' then now() else null end where id=p_redemption_id;
 if p_decision='rejected' then
  update public.loyalty_wallets set points_balance=points_balance+r.points_cost,updated_at=now() where user_id=r.user_id;
  insert into public.loyalty_transactions(user_id,points_delta,reason,source_type,source_id) values(r.user_id,r.points_cost,'Points returned for rejected reward redemption','redemption_refund',r.id);
  update public.loyalty_rewards set stock_redeemed=greatest(0,stock_redeemed-1) where id=r.reward_id;
 end if;
 insert into public.festival_notifications(user_id,notification_type,title,body,data) values(r.user_id,'reward_redemption','Reward redemption update',case when p_decision='fulfilled' then 'Your reward is ready.' else 'Your reward was rejected and your points have been returned.' end,jsonb_build_object('redemption_id',r.id,'status',p_decision));
end $$;
revoke all on function private.review_festival_redemption(uuid,text,text) from public,anon,authenticated;
create or replace function public.review_festival_redemption(p_redemption_id uuid,p_decision text,p_note text default null) returns void language sql security invoker set search_path='' as $$ select private.review_festival_redemption(p_redemption_id,p_decision,p_note) $$;
revoke all on function public.review_festival_redemption(uuid,text,text) from public,anon; grant execute on function public.review_festival_redemption(uuid,text,text) to authenticated;

create or replace function private.request_festival_refund(p_payment_id uuid,p_amount_kobo bigint,p_reason text) returns uuid language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); p public.payments%rowtype; used bigint; rid uuid;
begin
 if u is null then raise exception 'authentication_required'; end if;
 if p_amount_kobo<=0 or length(trim(p_reason))<8 or length(p_reason)>1500 then raise exception 'invalid_refund_request'; end if;
 select * into p from public.payments where id=p_payment_id and user_id=u and status='succeeded' for update;
 if not found then raise exception 'paid_payment_not_found'; end if;
 select coalesce(sum(amount_kobo),0) into used from public.refund_requests where payment_id=p_payment_id and status in ('pending','processing','processed');
 if p_amount_kobo+used>p.amount_kobo then raise exception 'refund_exceeds_remaining_paid_amount'; end if;
 insert into public.refund_requests(payment_id,user_id,amount_kobo,reason) values(p_payment_id,u,p_amount_kobo,trim(p_reason)) returning id into rid;
 insert into public.festival_notifications(user_id,notification_type,title,body,data) values(u,'refund_request','Refund request received','Your refund request has been received and is awaiting review.',jsonb_build_object('refund_request_id',rid));
 return rid;
end $$;
revoke all on function private.request_festival_refund(uuid,bigint,text) from public,anon,authenticated;
create or replace function public.request_festival_refund(p_payment_id uuid,p_amount_kobo bigint,p_reason text) returns uuid language sql security invoker set search_path='' as $$ select private.request_festival_refund(p_payment_id,p_amount_kobo,p_reason) $$;
revoke all on function public.request_festival_refund(uuid,bigint,text) from public,anon; grant execute on function public.request_festival_refund(uuid,bigint,text) to authenticated;

create or replace function private.reject_festival_refund_request(p_refund_request_id uuid,p_note text default null) returns void language plpgsql security definer set search_path='' as $$
begin
 if not private.has_permission('finance.read') then raise exception 'finance_permission_required'; end if;
 update public.refund_requests set status='rejected',reviewed_by=auth.uid(),provider_payload=jsonb_build_object('review_note',left(coalesce(p_note,''),1000)),updated_at=now() where id=p_refund_request_id and status='pending';
 if not found then raise exception 'refund_request_not_pending'; end if;
end $$;
revoke all on function private.reject_festival_refund_request(uuid,text) from public,anon,authenticated;
create or replace function public.reject_festival_refund_request(p_refund_request_id uuid,p_note text default null) returns void language sql security invoker set search_path='' as $$ select private.reject_festival_refund_request(p_refund_request_id,p_note) $$;
revoke all on function public.reject_festival_refund_request(uuid,text) from public,anon; grant execute on function public.reject_festival_refund_request(uuid,text) to authenticated;

create or replace function private.notify_successful_payment() returns trigger language plpgsql security definer set search_path='' as $$
declare t text:='Festival payment confirmed'; b text:='Your payment has been verified successfully.';
begin
 if new.status='succeeded' and old.status is distinct from new.status then
  if new.vendor_order_id is not null then t:='Marketplace order confirmed'; b:='Your marketplace payment is verified. The vendor can prepare your order.';
  elsif new.vendor_enrollment_id is not null then t:='Vendor booking payment confirmed'; b:='Your vendor participation payment is verified.';
  else t:='Festival ticket payment confirmed'; b:='Your ticket payment is verified. Open your guest portal to view your ticket and QR code.'; end if;
  insert into public.festival_notifications(user_id,notification_type,title,body,data) values(new.user_id,'payment_success',t,b,jsonb_build_object('payment_id',new.id,'order_id',new.order_id,'vendor_order_id',new.vendor_order_id));
 end if; return new;
end $$;
revoke all on function private.notify_successful_payment() from public,anon,authenticated;
drop trigger if exists notify_successful_payment on public.payments;
drop trigger if exists notify_successful_payment on public.payments;
create trigger notify_successful_payment after update of status on public.payments for each row execute function private.notify_successful_payment();

create or replace function private.notify_refund_status() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.status is distinct from old.status and new.status in ('processing','processed','rejected','failed') then
  insert into public.festival_notifications(user_id,notification_type,title,body,data) values(new.user_id,'refund_update','Refund status updated',case new.status when 'processing' then 'Your refund has been sent to Paystack for processing.' when 'processed' then 'Your refund has been confirmed.' when 'rejected' then 'Your refund request was not approved.' else 'Your refund could not be completed. Finance will review it.' end,jsonb_build_object('refund_request_id',new.id,'status',new.status));
 end if; return new;
end $$;
revoke all on function private.notify_refund_status() from public,anon,authenticated;
drop trigger if exists notify_refund_status on public.refund_requests;
create trigger notify_refund_status after update of status on public.refund_requests for each row execute function private.notify_refund_status();


-- Fresh-install equivalent of notification and refund permission hardening.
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

-- Fresh-install equivalent of Food Passport stamp notifications.
create or replace function private.notify_food_passport_stamp()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
 insert into public.festival_notifications(user_id,notification_type,title,body,data)
 values(new.user_id,'food_passport_stamp','New Food Passport stamp collected','You collected a new festival passport stamp: '||new.stamp_name,jsonb_build_object('stamp_id',new.id,'event_id',new.event_id,'vendor_id',new.vendor_id));
 return new;
end $$;
revoke all on function private.notify_food_passport_stamp() from public,anon,authenticated;
drop trigger if exists notify_food_passport_stamp on public.food_passport_stamps;
create trigger notify_food_passport_stamp after insert on public.food_passport_stamps for each row execute function private.notify_food_passport_stamp();

-- Fresh-install equivalent of public reward listing policy hardening.
drop policy if exists "public read active loyalty rewards" on public.loyalty_rewards;
create policy "public read active loyalty rewards" on public.loyalty_rewards
for select to anon,authenticated
using(is_active=true and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>now()));

-- Remove legacy duplicate notification read policy on fresh installs.
drop policy if exists "users read and mark own notifications" on public.festival_notifications;

-- Fresh-install equivalent of migration 202612071805: festival wallet manual top-ups.
-- Receipt-verified festival stored-value wallet. No provider or live transfer is activated.
create table if not exists public.festival_wallets(user_id uuid primary key references public.profiles(id) on delete cascade,wallet_number text not null unique default ('APF-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,12))),balance_kobo bigint not null default 0 check(balance_kobo>=0),created_at timestamptz not null default now(),updated_at timestamptz not null default now());
create table if not exists public.festival_wallet_receiving_accounts(id uuid primary key default gen_random_uuid(),bank_name text not null,account_name text not null,account_number text not null check(length(regexp_replace(account_number,'[^0-9]','','g')) between 8 and 20),is_virtual_account boolean not null default false,instructions text,is_active boolean not null default false,created_by uuid references public.profiles(id),created_at timestamptz not null default now(),updated_at timestamptz not null default now());
create unique index if not exists festival_wallet_receiving_active_idx on public.festival_wallet_receiving_accounts(account_number) where is_active;
create table if not exists public.festival_wallet_topups(id uuid primary key default gen_random_uuid(),user_id uuid not null references public.profiles(id) on delete cascade,wallet_number text not null,receiving_account_id uuid not null references public.festival_wallet_receiving_accounts(id),requested_amount_kobo bigint not null check(requested_amount_kobo>0),credited_amount_kobo bigint check(credited_amount_kobo is null or credited_amount_kobo>0),payer_name text not null,bank_reference text not null,receipt_path text not null,status text not null default 'pending' check(status in('pending','approved','rejected')),review_note text,reviewed_by uuid references public.profiles(id),reviewed_at timestamptz,created_at timestamptz not null default now(),check((status='approved')=(credited_amount_kobo is not null)));
create index if not exists festival_wallet_topups_user_idx on public.festival_wallet_topups(user_id,created_at desc);
create table if not exists public.festival_wallet_ledger(id uuid primary key default gen_random_uuid(),user_id uuid not null references public.profiles(id) on delete cascade,wallet_number text not null,entry_type text not null check(entry_type in('topup_credit','festival_spend','artist_tip','reversal','adjustment')),amount_kobo bigint not null check(amount_kobo<>0),balance_after_kobo bigint not null check(balance_after_kobo>=0),topup_id uuid unique references public.festival_wallet_topups(id),reference text not null unique,description text not null,created_at timestamptz not null default now());
create index if not exists festival_wallet_ledger_user_idx on public.festival_wallet_ledger(user_id,created_at desc);
create or replace function private.ensure_festival_wallet() returns trigger language plpgsql security definer set search_path='' as $$ begin insert into public.festival_wallets(user_id) values(new.id) on conflict do nothing; return new; end $$;
revoke all on function private.ensure_festival_wallet() from public,anon,authenticated;
drop trigger if exists create_festival_wallet on public.profiles;
create trigger create_festival_wallet after insert on public.profiles for each row execute function private.ensure_festival_wallet();
insert into public.festival_wallets(user_id) select id from public.profiles on conflict do nothing;
alter table public.festival_wallets enable row level security;
alter table public.festival_wallet_receiving_accounts enable row level security;
alter table public.festival_wallet_topups enable row level security;
alter table public.festival_wallet_ledger enable row level security;
grant select on public.festival_wallets,public.festival_wallet_ledger to authenticated;
grant select,insert,update on public.festival_wallet_receiving_accounts to authenticated;
grant select,insert on public.festival_wallet_topups to authenticated;
create policy "wallet owner or finance reads wallet" on public.festival_wallets for select to authenticated using(user_id=auth.uid() or private.has_permission('finance.read') or private.has_permission('finance.refund'));
create policy "active receiving accounts visible" on public.festival_wallet_receiving_accounts for select to authenticated using(is_active or private.has_permission('finance.read') or private.has_permission('finance.refund'));
create policy "finance manages receiving accounts" on public.festival_wallet_receiving_accounts for all to authenticated using(private.has_permission('finance.refund')) with check(private.has_permission('finance.refund'));
create policy "wallet owner or finance reads topups" on public.festival_wallet_topups for select to authenticated using(user_id=auth.uid() or private.has_permission('finance.read') or private.has_permission('finance.refund'));
create policy "wallet owner submits pending topup" on public.festival_wallet_topups for insert to authenticated with check(user_id=auth.uid() and status='pending' and credited_amount_kobo is null and reviewed_by is null and reviewed_at is null);
create policy "wallet owner or finance reads ledger" on public.festival_wallet_ledger for select to authenticated using(user_id=auth.uid() or private.has_permission('finance.read') or private.has_permission('finance.refund'));
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('festival-wallet-receipts','festival-wallet-receipts',false,10485760,array['image/jpeg','image/png','image/webp','application/pdf']) on conflict(id) do nothing;
create policy "upload own wallet receipt" on storage.objects for insert to authenticated with check(bucket_id='festival-wallet-receipts' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "read own or finance wallet receipts" on storage.objects for select to authenticated using(bucket_id='festival-wallet-receipts' and ((storage.foldername(name))[1]=auth.uid()::text or private.has_permission('finance.read') or private.has_permission('finance.refund')));
create or replace function private.review_festival_wallet_topup(p_topup_id uuid,p_decision text,p_receiving_account_id uuid,p_received_amount_kobo bigint,p_note text default null) returns void language plpgsql security definer set search_path='' as $$
declare t public.festival_wallet_topups%rowtype; w public.festival_wallets%rowtype; a public.festival_wallet_receiving_accounts%rowtype; bal bigint;
begin
 if not private.has_permission('finance.refund') then raise exception 'wallet_review_permission_required'; end if;
 if p_decision not in('approved','rejected') then raise exception 'invalid_decision'; end if;
 select * into t from public.festival_wallet_topups where id=p_topup_id for update;
 if not found or t.status<>'pending' then raise exception 'topup_not_pending'; end if;
 if p_decision='approved' then
  if p_received_amount_kobo is null or p_received_amount_kobo<=0 then raise exception 'invalid_received_amount'; end if;
  select * into a from public.festival_wallet_receiving_accounts where id=p_receiving_account_id and is_active for share;
  if not found or a.id<>t.receiving_account_id then raise exception 'beneficiary_account_mismatch'; end if;
  select * into w from public.festival_wallets where user_id=t.user_id for update;
  if not found or w.wallet_number<>t.wallet_number then raise exception 'wallet_mismatch'; end if;
  bal:=w.balance_kobo+p_received_amount_kobo;
  update public.festival_wallets set balance_kobo=bal,updated_at=now() where user_id=t.user_id;
  update public.festival_wallet_topups set status='approved',credited_amount_kobo=p_received_amount_kobo,review_note=left(coalesce(p_note,''),1000),reviewed_by=auth.uid(),reviewed_at=now() where id=t.id;
  insert into public.festival_wallet_ledger(user_id,wallet_number,entry_type,amount_kobo,balance_after_kobo,topup_id,reference,description) values(t.user_id,t.wallet_number,'topup_credit',p_received_amount_kobo,bal,t.id,'WLT-'||replace(t.id::text,'-',''),'Verified bank receipt top-up');
  insert into public.festival_notifications(user_id,notification_type,title,body,data) values(t.user_id,'wallet_topup_approved','Festival wallet funded','Your bank payment was verified and festival credits have been added.',jsonb_build_object('topup_id',t.id,'amount_kobo',p_received_amount_kobo));
 else
  update public.festival_wallet_topups set status='rejected',review_note=left(coalesce(p_note,'Payment could not be verified.'),1000),reviewed_by=auth.uid(),reviewed_at=now() where id=t.id;
  insert into public.festival_notifications(user_id,notification_type,title,body,data) values(t.user_id,'wallet_topup_rejected','Wallet top-up needs attention',coalesce(nullif(left(trim(p_note),500),''),'Your payment could not be verified. Contact the festival finance team.'),jsonb_build_object('topup_id',t.id));
 end if;
end $$;
revoke all on function private.review_festival_wallet_topup(uuid,text,uuid,bigint,text) from public,anon,authenticated;
create or replace function public.review_festival_wallet_topup(p_topup_id uuid,p_decision text,p_receiving_account_id uuid default null,p_received_amount_kobo bigint default null,p_note text default null) returns void language sql security invoker set search_path='' as $$ select private.review_festival_wallet_topup(p_topup_id,p_decision,p_receiving_account_id,p_received_amount_kobo,p_note) $$;
revoke all on function public.review_festival_wallet_topup(uuid,text,uuid,bigint,text) from public,anon;
grant execute on function public.review_festival_wallet_topup(uuid,text,uuid,bigint,text) to authenticated;


-- Fresh-install equivalent: vendor wallet token payments.
-- One-time, guest-authorised wallet tokens for participating vendor purchases.
create table if not exists public.festival_wallet_vendor_balances(vendor_id uuid primary key references public.vendors(id) on delete cascade,balance_kobo bigint not null default 0 check(balance_kobo>=0),updated_at timestamptz not null default now());
create table if not exists public.festival_wallet_payments(id uuid primary key default gen_random_uuid(),user_id uuid not null references public.profiles(id) on delete cascade,vendor_id uuid not null references public.vendors(id),amount_kobo bigint not null check(amount_kobo>0),token_hash text not null unique,status text not null default 'pending' check(status in('pending','paid','expired','cancelled')),expires_at timestamptz not null,redeemed_at timestamptz,created_at timestamptz not null default now());
alter table public.festival_wallet_vendor_balances enable row level security;
alter table public.festival_wallet_payments enable row level security;
grant select on public.festival_wallet_vendor_balances to authenticated;
create policy "vendor owners read settlement balance" on public.festival_wallet_vendor_balances for select to authenticated using(exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()) or private.has_permission('finance.read') or private.has_permission('finance.refund'));
create or replace function private.create_festival_wallet_payment(p_vendor_id uuid,p_amount_kobo bigint)
returns text language plpgsql security definer set search_path=''
as $$
declare u uuid:=auth.uid(); v public.vendors%rowtype; w public.festival_wallets%rowtype; token text:=replace(gen_random_uuid()::text,'-','');
begin
 if u is null then raise exception 'authentication_required'; end if;
 if p_amount_kobo is null or p_amount_kobo<100 then raise exception 'invalid_payment_amount'; end if;
 select * into v from public.vendors where id=p_vendor_id and status='approved';
 if not found then raise exception 'vendor_not_available'; end if;
 select * into w from public.festival_wallets where user_id=u;
 if not found or w.balance_kobo<p_amount_kobo then raise exception 'insufficient_festival_wallet_balance'; end if;
 insert into public.festival_wallet_payments(user_id,vendor_id,amount_kobo,token_hash,expires_at)
 values(u,p_vendor_id,p_amount_kobo,encode(digest(token,'sha256'),'hex'),now()+interval '5 minutes');
 return token;
end $$;
revoke all on function private.create_festival_wallet_payment(uuid,bigint) from public,anon,authenticated;
create or replace function public.create_festival_wallet_payment(p_vendor_id uuid,p_amount_kobo bigint)
returns text language sql security invoker set search_path='' as $$ select private.create_festival_wallet_payment(p_vendor_id,p_amount_kobo) $$;
revoke all on function public.create_festival_wallet_payment(uuid,bigint) from public,anon;
grant execute on function public.create_festival_wallet_payment(uuid,bigint) to authenticated;

create or replace function private.redeem_festival_wallet_payment(p_token text)
returns void language plpgsql security definer set search_path=''
as $$
declare u uuid:=auth.uid(); v public.vendors%rowtype; p public.festival_wallet_payments%rowtype; w public.festival_wallets%rowtype; vb bigint;
begin
 if u is null then raise exception 'authentication_required'; end if;
 select * into v from public.vendors where owner_user_id=u and status='approved';
 if not found then raise exception 'approved_vendor_required'; end if;
 select * into p from public.festival_wallet_payments where token_hash=encode(digest(trim(p_token),'sha256'),'hex') for update;
 if not found or p.status<>'pending' then raise exception 'wallet_payment_token_invalid_or_used'; end if;
 if p.expires_at<=now() then update public.festival_wallet_payments set status='expired' where id=p.id; raise exception 'wallet_payment_token_expired'; end if;
 if p.vendor_id<>v.id then raise exception 'wallet_payment_wrong_vendor'; end if;
 select * into w from public.festival_wallets where user_id=p.user_id for update;
 if not found or w.balance_kobo<p.amount_kobo then raise exception 'insufficient_festival_wallet_balance'; end if;
 update public.festival_wallets set balance_kobo=balance_kobo-p.amount_kobo,updated_at=now() where user_id=p.user_id returning balance_kobo into vb;
 insert into public.festival_wallet_ledger(user_id,wallet_number,entry_type,amount_kobo,balance_after_kobo,reference,description)
 values(p.user_id,w.wallet_number,'festival_spend',-p.amount_kobo,vb,'SPEND-'||replace(p.id::text,'-',''),'Festival purchase at '||v.business_name);
 insert into public.festival_wallet_vendor_balances(vendor_id,balance_kobo) values(v.id,p.amount_kobo)
 on conflict(vendor_id) do update set balance_kobo=public.festival_wallet_vendor_balances.balance_kobo+excluded.balance_kobo,updated_at=now();
 update public.festival_wallet_payments set status='paid',redeemed_at=now() where id=p.id;
 insert into public.festival_notifications(user_id,notification_type,title,body,data)
 values(p.user_id,'wallet_purchase','Festival wallet payment completed','Your festival wallet payment at '||v.business_name||' was successful.',jsonb_build_object('vendor_id',v.id,'amount_kobo',p.amount_kobo,'wallet_payment_id',p.id));
end $$;
revoke all on function private.redeem_festival_wallet_payment(text) from public,anon,authenticated;
create or replace function public.redeem_festival_wallet_payment(p_token text)
returns void language sql security invoker set search_path='' as $$ select private.redeem_festival_wallet_payment(p_token) $$;
revoke all on function public.redeem_festival_wallet_payment(text) from public,anon;
grant execute on function public.redeem_festival_wallet_payment(text) to authenticated;


-- Fresh-install festival wallet circulation
-- Festival wallet circulation: artist tips, account-to-account ledger visibility and settlement reporting
create table if not exists public.festival_wallet_artist_balances(
  performer_application_id uuid primary key references public.performer_applications(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  balance_kobo bigint not null default 0 check(balance_kobo>=0),
  updated_at timestamptz not null default now()
);
create table if not exists public.festival_wallet_artist_tips(
  id uuid primary key default gen_random_uuid(),
  guest_user_id uuid not null references public.profiles(id),
  performer_application_id uuid not null references public.performer_applications(id),
  amount_kobo bigint not null check(amount_kobo>=100),
  message text,
  reference text not null unique,
  created_at timestamptz not null default now()
);
alter table public.festival_wallet_artist_balances enable row level security;
alter table public.festival_wallet_artist_tips enable row level security;
grant select on public.festival_wallet_artist_balances,public.festival_wallet_artist_tips to authenticated;
create policy "performers and finance read artist balances" on public.festival_wallet_artist_balances for select to authenticated using(user_id=auth.uid() or private.has_permission('finance.read') or private.has_permission('finance.refund'));
create policy "guest and performer read tips" on public.festival_wallet_artist_tips for select to authenticated using(guest_user_id=auth.uid() or exists(select 1 from public.festival_wallet_artist_balances b where b.performer_application_id=festival_wallet_artist_tips.performer_application_id and b.user_id=auth.uid()) or private.has_permission('finance.read') or private.has_permission('finance.refund'));

create or replace function private.tip_festival_performer(p_performer_application_id uuid,p_amount_kobo bigint,p_message text default null)
returns text language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); a public.performer_applications%rowtype; w public.festival_wallets%rowtype; after_balance bigint; ref text:='TIP-'||replace(gen_random_uuid()::text,'-','');
begin
 if u is null then raise exception 'authentication_required'; end if;
 if p_amount_kobo is null or p_amount_kobo<100 then raise exception 'invalid_tip_amount'; end if;
 select * into a from public.performer_applications where id=p_performer_application_id and status='approved' for share;
 if not found then raise exception 'performer_not_available'; end if;
 if a.user_id=u then raise exception 'cannot_tip_own_act'; end if;
 select * into w from public.festival_wallets where user_id=u for update;
 if not found or w.balance_kobo<p_amount_kobo then raise exception 'insufficient_festival_wallet_balance'; end if;
 update public.festival_wallets set balance_kobo=balance_kobo-p_amount_kobo,updated_at=now() where user_id=u returning balance_kobo into after_balance;
 insert into public.festival_wallet_ledger(user_id,wallet_number,entry_type,amount_kobo,balance_after_kobo,reference,description)
 values(u,w.wallet_number,'artist_tip',-p_amount_kobo,after_balance,ref,'Tip to performer '||a.act_name);
 insert into public.festival_wallet_artist_balances(performer_application_id,user_id,balance_kobo) values(a.id,a.user_id,p_amount_kobo)
 on conflict(performer_application_id) do update set balance_kobo=public.festival_wallet_artist_balances.balance_kobo+excluded.balance_kobo,updated_at=now();
 insert into public.festival_wallet_artist_tips(guest_user_id,performer_application_id,amount_kobo,message,reference)
 values(u,a.id,p_amount_kobo,left(coalesce(p_message,''),300),ref);
 insert into public.festival_notifications(user_id,notification_type,title,body,data)
 values(a.user_id,'artist_tip_received','You received a festival tip','A festival guest sent you a tip of NGN '||(p_amount_kobo::numeric/100)::text,jsonb_build_object('amount_kobo',p_amount_kobo,'reference',ref,'performer_application_id',a.id));
 return ref;
end $$;
revoke all on function private.tip_festival_performer(uuid,bigint,text) from public,anon,authenticated;
create or replace function public.tip_festival_performer(p_performer_application_id uuid,p_amount_kobo bigint,p_message text default null)
returns text language sql security invoker set search_path='' as $$ select private.tip_festival_performer(p_performer_application_id,p_amount_kobo,p_message) $$;
revoke all on function public.tip_festival_performer(uuid,bigint,text) from public,anon;
grant execute on function public.tip_festival_performer(uuid,bigint,text) to authenticated;

create policy "vendor owners read their wallet payments" on public.festival_wallet_payments for select to authenticated using(exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()) or private.has_permission('finance.read') or private.has_permission('finance.refund'));

-- Keep encrypted social credentials and short-lived OAuth state server-only.
-- The SECURITY DEFINER RPCs owned by postgres remain the only intended access path.
alter table private.social_tokens enable row level security;
alter table private.oauth_states enable row level security;

revoke all on table private.social_tokens from public, anon, authenticated, service_role;
revoke all on table private.oauth_states from public, anon, authenticated, service_role;
