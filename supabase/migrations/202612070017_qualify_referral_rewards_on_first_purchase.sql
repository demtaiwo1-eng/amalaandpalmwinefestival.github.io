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
