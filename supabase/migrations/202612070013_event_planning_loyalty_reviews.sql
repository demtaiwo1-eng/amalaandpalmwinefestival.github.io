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
