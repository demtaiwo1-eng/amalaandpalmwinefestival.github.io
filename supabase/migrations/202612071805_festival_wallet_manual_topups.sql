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
