alter table public.vendor_orders
  add column if not exists subtotal_kobo bigint not null default 0 check (subtotal_kobo>=0),
  add column if not exists discount_kobo bigint not null default 0 check (discount_kobo>=0),
  add column if not exists promotion_id uuid references public.festival_promotions(id) on delete set null,
  add column if not exists promotion_code text;
alter table public.vendor_orders add constraint vendor_orders_discount_valid check (discount_kobo<=subtotal_kobo) not valid;

create or replace function private.create_vendor_product_order(
  p_user_id uuid,p_vendor_id uuid,p_items jsonb,p_promo_code text default null
) returns table(order_id uuid,total_kobo bigint,subtotal_kobo bigint,discount_kobo bigint)
language plpgsql security definer set search_path = ''
as $apf$
declare
  v_vendor public.vendors%rowtype;
  v_product public.vendor_products%rowtype;
  v_item jsonb;
  v_product_id uuid;
  v_quantity integer;
  v_unit bigint;
  v_subtotal bigint:=0;
  v_discount bigint:=0;
  v_total bigint:=0;
  v_order uuid;
  v_promo public.festival_promotions%rowtype;
  v_has_product_scope boolean:=false;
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
    v_subtotal:=v_subtotal+(v_unit*v_quantity);
    if v_promo.product_id=v_product.id then v_has_product_scope:=true; end if;
  end loop;
  if v_subtotal<1 then raise exception 'invalid_order_total'; end if;
  if nullif(trim(coalesce(p_promo_code,'')),'') is not null then
    select * into v_promo from public.festival_promotions
    where code=upper(trim(p_promo_code)) and is_active=true
      and applies_to in ('vendor_orders','both')
      and (starts_at is null or starts_at<=now())
      and (ends_at is null or ends_at>now())
      and (max_redemptions is null or redemption_count<max_redemptions)
    for update;
    if not found then raise exception 'promotion_invalid_expired_or_exhausted'; end if;
    if v_subtotal<v_promo.min_order_kobo then raise exception 'promotion_minimum_order_not_met'; end if;
    if v_promo.scope='vendor' and v_promo.vendor_id<>p_vendor_id then raise exception 'promotion_not_valid_for_vendor'; end if;
    if v_promo.scope='category' and lower(coalesce(v_promo.category,''))<>lower(coalesce(v_vendor.category,'')) then raise exception 'promotion_not_valid_for_category'; end if;
    if v_promo.scope='product' and not exists(
      select 1 from jsonb_array_elements(p_items) x
      where (x->>'product_id')::uuid=v_promo.product_id
    ) then raise exception 'promotion_not_valid_for_product'; end if;
    if v_promo.discount_type='percent' then
      v_discount:=floor(v_subtotal*v_promo.discount_value/100)::bigint;
    else
      v_discount:=round(v_promo.discount_value*100)::bigint;
    end if;
    if v_promo.max_discount_kobo is not null then v_discount:=least(v_discount,v_promo.max_discount_kobo); end if;
    v_discount:=least(v_discount,v_subtotal);
    update public.festival_promotions set redemption_count=redemption_count+1 where id=v_promo.id;
  end if;
  v_total:=v_subtotal-v_discount;
  insert into public.vendor_orders(vendor_id,customer_user_id,status,total_kobo,subtotal_kobo,discount_kobo,promotion_id,promotion_code,currency)
  values(p_vendor_id,p_user_id,'pending',v_total,v_subtotal,v_discount,v_promo.id,nullif(upper(trim(coalesce(p_promo_code,''))),''),'NGN')
  returning id into v_order;
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_product_id:=(v_item->>'product_id')::uuid; v_quantity:=(v_item->>'quantity')::integer;
    select * into v_product from public.vendor_products where id=v_product_id and vendor_id=p_vendor_id and is_available=true;
    v_unit:=coalesce(v_product.sale_price_kobo,v_product.price_kobo);
    insert into public.vendor_order_items(vendor_order_id,product_id,quantity,unit_price_kobo,line_total_kobo)
    values(v_order,v_product.id,v_quantity,v_unit,v_unit*v_quantity);
  end loop;
  return query select v_order,v_total,v_subtotal,v_discount;
end
$apf$;
revoke all on function private.create_vendor_product_order(uuid,uuid,jsonb,text) from public,anon,authenticated;
grant execute on function private.create_vendor_product_order(uuid,uuid,jsonb,text) to service_role;

create or replace function public.create_vendor_product_order(
  p_user_id uuid,p_vendor_id uuid,p_items jsonb,p_promo_code text default null
) returns table(order_id uuid,total_kobo bigint,subtotal_kobo bigint,discount_kobo bigint)
language sql security definer set search_path = ''
as $apf$
  select * from private.create_vendor_product_order(p_user_id,p_vendor_id,p_items,p_promo_code)
$apf$;
revoke all on function public.create_vendor_product_order(uuid,uuid,jsonb,text) from public,anon,authenticated;
grant execute on function public.create_vendor_product_order(uuid,uuid,jsonb,text) to service_role;

create or replace function private.cancel_vendor_product_order(p_order_id uuid)
returns void language plpgsql security definer set search_path = ''
as $apf$
declare v_promotion uuid;
begin
  update public.vendor_orders set status='cancelled'
  where id=p_order_id and status='pending'
  returning promotion_id into v_promotion;
  if v_promotion is not null then
    update public.festival_promotions set redemption_count=greatest(0,redemption_count-1) where id=v_promotion;
  end if;
  update public.payments set status='failed' where vendor_order_id=p_order_id and status='pending';
end
$apf$;
revoke all on function private.cancel_vendor_product_order(uuid) from public,anon,authenticated;
grant execute on function private.cancel_vendor_product_order(uuid) to service_role;
