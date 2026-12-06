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
