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
