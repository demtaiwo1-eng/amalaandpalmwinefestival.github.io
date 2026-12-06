-- Festival staff, delegated permissions, invitation claims and central promotion framework.
create table if not exists public.festival_team_members (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  display_name text,
  team_role text not null check (team_role in ('owner','administrator','vendor_manager','finance_officer','marketing_officer','programme_manager','checkin_staff','auditor')),
  permissions text[] not null default '{}',
  status text not null default 'active' check (status in ('active','suspended')),
  invited_by uuid references auth.users(id) on delete set null,
  joined_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists festival_team_members_email_uidx on public.festival_team_members(lower(email));
create table if not exists public.festival_team_invites (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  display_name text,
  team_role text not null check (team_role in ('administrator','vendor_manager','finance_officer','marketing_officer','programme_manager','checkin_staff','auditor')),
  permissions text[] not null default '{}',
  token_hash text not null unique,
  status text not null default 'pending' check (status in ('pending','accepted','revoked','expired')),
  invited_by uuid not null references auth.users(id),
  expires_at timestamptz not null default (now() + interval '7 days'),
  accepted_by uuid references auth.users(id),
  accepted_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists festival_team_invites_email_idx on public.festival_team_invites(lower(email),status);
create index if not exists festival_team_members_status_idx on public.festival_team_members(status,team_role);

alter table public.promotion_rules
  add column if not exists scope text not null default 'festival' check (scope in ('festival','category','vendor','product')),
  add column if not exists vendor_id uuid references public.vendors(id) on delete cascade,
  add column if not exists category text,
  add column if not exists product_id uuid references public.vendor_products(id) on delete cascade,
  add column if not exists discount_type text not null default 'percent' check (discount_type in ('percent','fixed')),
  add column if not exists fixed_discount_kobo bigint check (fixed_discount_kobo is null or fixed_discount_kobo >= 0),
  add column if not exists min_order_kobo bigint not null default 0 check (min_order_kobo >= 0),
  add column if not exists max_discount_kobo bigint check (max_discount_kobo is null or max_discount_kobo >= 0),
  add column if not exists per_user_limit integer check (per_user_limit is null or per_user_limit > 0),
  add column if not exists applies_to text not null default 'tickets' check (applies_to in ('tickets','vendor_orders','both'));

create or replace function private.is_festival_team_member()
returns boolean language sql stable security definer set search_path = ''
as $apf$
  select exists(select 1 from public.festival_team_members m where m.user_id=auth.uid() and m.status='active')
$apf$;
revoke all on function private.is_festival_team_member() from public,anon;
grant execute on function private.is_festival_team_member() to authenticated;

create or replace function private.has_permission(p_permission text)
returns boolean language sql stable security definer set search_path = ''
as $apf$
  select exists(
    select 1 from public.festival_team_members m
    where m.user_id=auth.uid() and m.status='active'
      and (m.team_role in ('owner','administrator') or p_permission = any(m.permissions))
  )
$apf$;
revoke all on function private.has_permission(text) from public,anon;
grant execute on function private.has_permission(text) to authenticated;

create or replace function private.current_role()
returns public.app_role language sql stable security definer set search_path = ''
as $apf$
  select case
    when exists(select 1 from public.festival_team_members m where m.user_id=auth.uid() and m.status='active') then 'organizer'::public.app_role
    else (select p.role from public.profiles p where p.id=auth.uid())
  end
$apf$;
revoke all on function private.current_role() from public;
grant execute on function private.current_role() to anon, authenticated;

alter table public.festival_team_members enable row level security;
alter table public.festival_team_invites enable row level security;
drop policy if exists "team members read own membership" on public.festival_team_members;
create policy "team members read own membership" on public.festival_team_members for select to authenticated using (user_id=auth.uid() or private.has_permission('team.manage'));
drop policy if exists "team managers manage memberships" on public.festival_team_members;
create policy "team managers manage memberships" on public.festival_team_members for all to authenticated using (private.has_permission('team.manage')) with check (private.has_permission('team.manage'));
drop policy if exists "team managers manage invitations" on public.festival_team_invites;
create policy "team managers manage invitations" on public.festival_team_invites for all to authenticated using (private.has_permission('team.manage')) with check (private.has_permission('team.manage'));
grant select,insert,update,delete on public.festival_team_members,public.festival_team_invites to authenticated;

create or replace function public.create_festival_team_invite(
  p_email text, p_display_name text, p_team_role text, p_permissions text[] default '{}'
) returns table(invite_id uuid, invite_token text, expires_at timestamptz)
language plpgsql security definer set search_path = ''
as $apf$
declare v_token text; v_id uuid; v_expiry timestamptz;
begin
  if not private.has_permission('team.manage') then raise exception 'not_authorized'; end if;
  if p_team_role not in ('administrator','vendor_manager','finance_officer','marketing_officer','programme_manager','checkin_staff','auditor') then raise exception 'invalid_team_role'; end if;
  if p_email is null or length(trim(p_email)) < 5 or position('@' in p_email)=0 then raise exception 'valid_email_required'; end if;
  v_token := encode(extensions.gen_random_bytes(32),'hex');
  v_expiry := now() + interval '7 days';
  update public.festival_team_invites set status='revoked'
    where lower(email)=lower(trim(p_email)) and status='pending';
  insert into public.festival_team_invites(email,display_name,team_role,permissions,token_hash,invited_by,expires_at)
  values(lower(trim(p_email)),nullif(trim(p_display_name),''),p_team_role,
    coalesce(p_permissions,'{}'),encode(extensions.digest(v_token,'sha256'),'hex'),auth.uid(),v_expiry)
  returning id into v_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,details)
  values(auth.uid(),'team_invite_created','team_invite',v_id::text,jsonb_build_object('email',lower(trim(p_email)),'role',p_team_role));
  return query select v_id,v_token,v_expiry;
end
$apf$;
revoke all on function public.create_festival_team_invite(text,text,text,text[]) from public,anon;
grant execute on function public.create_festival_team_invite(text,text,text,text[]) to authenticated;

create or replace function public.accept_festival_team_invite(p_token text)
returns boolean language plpgsql security definer set search_path = ''
as $apf$
declare v_inv public.festival_team_invites%rowtype; v_email text;
begin
  if auth.uid() is null then raise exception 'sign_in_required'; end if;
  v_email := lower(coalesce(auth.jwt()->>'email',''));
  select * into v_inv from public.festival_team_invites
  where token_hash=encode(extensions.digest(coalesce(p_token,''),'sha256'),'hex')
    and status='pending' and expires_at>now() and lower(email)=v_email
  for update;
  if not found then raise exception 'invite_invalid_expired_or_email_mismatch'; end if;
  insert into public.festival_team_members(user_id,email,display_name,team_role,permissions,status,invited_by,joined_at)
  values(auth.uid(),v_email,v_inv.display_name,v_inv.team_role,v_inv.permissions,'active',v_inv.invited_by,now())
  on conflict(user_id) do update set email=excluded.email,display_name=excluded.display_name,
    team_role=excluded.team_role,permissions=excluded.permissions,status='active',updated_at=now();
  update public.festival_team_invites set status='accepted',accepted_by=auth.uid(),accepted_at=now() where id=v_inv.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,details)
  values(auth.uid(),'team_invite_accepted','team_invite',v_inv.id::text,jsonb_build_object('role',v_inv.team_role));
  return true;
end
$apf$;
revoke all on function public.accept_festival_team_invite(text) from public,anon;
grant execute on function public.accept_festival_team_invite(text) to authenticated;

create or replace function public.revoke_festival_team_invite(p_invite_id uuid)
returns void language plpgsql security definer set search_path = ''
as $apf$
begin
  if not private.has_permission('team.manage') then raise exception 'not_authorized'; end if;
  update public.festival_team_invites set status='revoked'
    where id=p_invite_id and status='pending';
end
$apf$;
revoke all on function public.revoke_festival_team_invite(uuid) from public,anon;
grant execute on function public.revoke_festival_team_invite(uuid) to authenticated;

create or replace function public.update_festival_team_member(
  p_user_id uuid, p_status text, p_team_role text default null, p_permissions text[] default null
) returns void language plpgsql security definer set search_path = ''
as $apf$
begin
  if not private.has_permission('team.manage') then raise exception 'not_authorized'; end if;
  if p_status not in ('active','suspended') then raise exception 'invalid_status'; end if;
  if exists(select 1 from public.festival_team_members where user_id=p_user_id and team_role='owner') then
    raise exception 'owner_membership_is_protected';
  end if;
  update public.festival_team_members set status=p_status,
    team_role=coalesce(p_team_role,team_role),permissions=coalesce(p_permissions,permissions),updated_at=now()
  where user_id=p_user_id;
  if not found then raise exception 'team_member_not_found'; end if;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,details)
  values(auth.uid(),'team_member_updated','team_member',p_user_id::text,jsonb_build_object('status',p_status,'role',p_team_role));
end
$apf$;
revoke all on function public.update_festival_team_member(uuid,text,text,text[]) from public,anon;
grant execute on function public.update_festival_team_member(uuid,text,text,text[]) to authenticated;

-- Central promotions have explicit scope, dates, eligibility and redemption limits.
create table if not exists public.festival_promotions (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  description text,
  scope text not null default 'festival' check(scope in ('festival','category','vendor','product')),
  vendor_id uuid references public.vendors(id) on delete cascade,
  category text,
  product_id uuid references public.vendor_products(id) on delete cascade,
  discount_type text not null default 'percent' check(discount_type in ('percent','fixed')),
  discount_value numeric(8,2) not null check(discount_value>0),
  applies_to text not null default 'vendor_orders' check(applies_to in ('tickets','vendor_orders','both')),
  min_order_kobo bigint not null default 0 check(min_order_kobo>=0),
  max_discount_kobo bigint check(max_discount_kobo is null or max_discount_kobo>=0),
  max_redemptions integer check(max_redemptions is null or max_redemptions>0),
  redemption_count integer not null default 0 check(redemption_count>=0),
  starts_at timestamptz,
  ends_at timestamptz,
  is_active boolean not null default false,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  check ((scope<>'vendor') or vendor_id is not null),
  check ((scope<>'product') or product_id is not null),
  check ((discount_type<>'percent') or discount_value<=100)
);
create index if not exists festival_promotions_active_idx on public.festival_promotions(is_active,starts_at,ends_at);
alter table public.festival_promotions enable row level security;
drop policy if exists "active festival promotions are public" on public.festival_promotions;
create policy "active festival promotions are public" on public.festival_promotions for select to anon,authenticated using (is_active=true and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>now()));
drop policy if exists "promotion managers manage festival promotions" on public.festival_promotions;
create policy "promotion managers manage festival promotions" on public.festival_promotions for all to authenticated using (private.has_permission('promotions.manage')) with check (private.has_permission('promotions.manage'));
grant select on public.festival_promotions to anon,authenticated;
grant insert,update,delete on public.festival_promotions to authenticated;

-- Replace broad legacy organizer policies with delegated, server-checked permissions.
drop policy if exists "organizers manage events" on public.events;
create policy "permitted staff manage events" on public.events for all to authenticated using (private.has_permission('events.manage')) with check (private.has_permission('events.manage'));
drop policy if exists "organizer manages vendors" on public.vendors;
create policy "permitted staff manage vendors" on public.vendors for all to authenticated using (private.has_permission('vendors.review')) with check (private.has_permission('vendors.review'));
drop policy if exists "organizers manage vendor packages" on public.vendor_packages;
create policy "permitted staff manage vendor packages" on public.vendor_packages for all to authenticated using (private.has_permission('vendors.manage')) with check (private.has_permission('vendors.manage'));
drop policy if exists "organizer manages promotions" on public.promotion_rules;
create policy "permitted staff manage ticket promotions" on public.promotion_rules for all to authenticated using (private.has_permission('promotions.manage')) with check (private.has_permission('promotions.manage'));
drop policy if exists "organizer moderates media" on public.vendor_media;
create policy "permitted staff moderate vendor media" on public.vendor_media for all to authenticated using (private.has_permission('content.manage')) with check (private.has_permission('content.manage'));
drop policy if exists "organizers manage performer applications" on public.performer_applications;
create policy "permitted staff manage performers" on public.performer_applications for all to authenticated using (private.has_permission('programme.manage')) with check (private.has_permission('programme.manage'));
drop policy if exists "organizers manage programme" on public.programme_items;
create policy "permitted staff manage programme" on public.programme_items for all to authenticated using (private.has_permission('programme.manage')) with check (private.has_permission('programme.manage'));
drop policy if exists "organizers manage festival stories" on public.festival_stories;
create policy "permitted staff manage festival stories" on public.festival_stories for all to authenticated using (private.has_permission('content.manage')) with check (private.has_permission('content.manage'));
drop policy if exists "organizers manage Instagram creative reviews" on public.instagram_creative_reviews;
create policy "permitted staff manage Instagram reviews" on public.instagram_creative_reviews for all to authenticated using (private.has_permission('marketing.manage')) with check (private.has_permission('marketing.manage'));
drop policy if exists "organizers read audit logs" on public.audit_logs;
create policy "permitted staff read audit logs" on public.audit_logs for select to authenticated using (private.has_permission('audit.read'));
drop policy if exists "organizers read all orders" on public.orders;
create policy "finance staff read all orders" on public.orders for select to authenticated using (private.has_permission('finance.read'));
drop policy if exists "users read own payments" on public.payments;
create policy "users and finance staff read payments" on public.payments for select to authenticated using (user_id=auth.uid() or private.has_permission('finance.read'));
drop policy if exists "ticket owners and organizers read tickets" on public.tickets;
create policy "ticket owners and permitted staff read tickets" on public.tickets for select to authenticated using (user_id=auth.uid() or private.has_permission('tickets.checkin') or private.has_permission('finance.read'));

-- Owner-only bootstrap is intentionally not exposed as public registration. The first owner row is inserted
-- manually after the owner supplies and verifies their account email.
