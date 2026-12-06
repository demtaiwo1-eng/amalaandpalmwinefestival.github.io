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
