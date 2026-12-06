alter table public.orders add column if not exists central_promotion_id uuid references public.festival_promotions(id) on delete set null;

create or replace function private.create_ticket_order(
  p_user_id uuid,p_ticket_type_id uuid,p_quantity integer,p_promo_code text,p_central_promo_code text
) returns table(order_id uuid,total_kobo bigint,discount_kobo bigint)
language plpgsql security definer set search_path = ''
as $apf$
declare
  v_type public.ticket_types%rowtype;
  v_promo public.promotion_rules%rowtype;
  v_festival_promo public.festival_promotions%rowtype;
  v_subtotal bigint;
  v_discount bigint:=0;
  v_order uuid;
  v_code text:=coalesce(nullif(upper(trim(coalesce(p_central_promo_code,''))),''),nullif(upper(trim(coalesce(p_promo_code,''))),'')); 
begin
  if p_quantity<1 or p_quantity>20 then raise exception 'invalid_quantity'; end if;
  select * into v_type from public.ticket_types where id=p_ticket_type_id and is_active=true for update;
  if not found then raise exception 'ticket_type_unavailable'; end if;
  if not exists(select 1 from public.events e where e.id=v_type.event_id and e.status='published') then raise exception 'event_not_published'; end if;
  if v_type.sales_start is not null and now()<v_type.sales_start then raise exception 'sales_not_started'; end if;
  if v_type.sales_end is not null and now()>v_type.sales_end then raise exception 'sales_ended'; end if;
  if v_type.quantity_sold+v_type.quantity_reserved+p_quantity>v_type.quantity_total then raise exception 'sold_out'; end if;
  v_subtotal:=v_type.price_kobo*p_quantity;
  if v_code is not null then
    select * into v_festival_promo from public.festival_promotions
    where code=v_code and is_active=true and applies_to in ('tickets','both')
      and scope='festival'
      and (starts_at is null or starts_at<=now())
      and (ends_at is null or ends_at>now())
      and (max_redemptions is null or redemption_count<max_redemptions)
    for update;
    if found then
      if v_subtotal<v_festival_promo.min_order_kobo then raise exception 'promotion_minimum_order_not_met'; end if;
      if v_festival_promo.discount_type='percent' then
        v_discount:=floor(v_subtotal*v_festival_promo.discount_value/100)::bigint;
      else
        v_discount:=round(v_festival_promo.discount_value*100)::bigint;
      end if;
      if v_festival_promo.max_discount_kobo is not null then v_discount:=least(v_discount,v_festival_promo.max_discount_kobo); end if;
      v_discount:=least(v_discount,v_subtotal);
      update public.festival_promotions set redemption_count=redemption_count+1 where id=v_festival_promo.id;
    else
      select * into v_promo from public.promotion_rules
      where code=v_code and is_active=true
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
      v_discount:=floor(v_subtotal*v_promo.discount_percent/100)::bigint;
    end if;
  end if;
  update public.ticket_types set quantity_reserved=quantity_reserved+p_quantity where id=v_type.id;
  insert into public.orders(user_id,event_id,subtotal_kobo,discount_kobo,total_kobo,promotion_id,central_promotion_id)
  values(p_user_id,v_type.event_id,v_subtotal,v_discount,v_subtotal-v_discount,
    case when v_promo.id is null then null else v_promo.id end,
    case when v_festival_promo.id is null then null else v_festival_promo.id end)
  returning id into v_order;
  insert into public.order_items(order_id,ticket_type_id,quantity,unit_price_kobo,line_total_kobo)
  values(v_order,v_type.id,p_quantity,v_type.price_kobo,v_subtotal);
  return query select v_order,v_subtotal-v_discount,v_discount;
end
$apf$;
revoke all on function private.create_ticket_order(uuid,uuid,integer,text,text) from public,anon,authenticated;
grant execute on function private.create_ticket_order(uuid,uuid,integer,text,text) to service_role;

create or replace function public.create_ticket_order(
  p_user_id uuid,p_ticket_type_id uuid,p_quantity integer,p_promo_code text,p_central_promo_code text
) returns table(order_id uuid,total_kobo bigint,discount_kobo bigint)
language sql security definer set search_path = ''
as $apf$
  select * from private.create_ticket_order(p_user_id,p_ticket_type_id,p_quantity,p_promo_code,p_central_promo_code)
$apf$;
revoke all on function public.create_ticket_order(uuid,uuid,integer,text,text) from public,anon,authenticated;
grant execute on function public.create_ticket_order(uuid,uuid,integer,text,text) to service_role;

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
  update public.festival_promotions set redemption_count=greatest(0,redemption_count-1) where id=v_order.central_promotion_id;
end
$apf$;
revoke all on function private.cancel_ticket_order(uuid) from public,anon,authenticated;
grant execute on function private.cancel_ticket_order(uuid) to service_role;
