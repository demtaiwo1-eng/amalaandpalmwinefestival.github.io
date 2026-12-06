-- Permit finance.read staff to inspect wallet and settlement reports without granting receipt approval.
alter policy "wallet owner or finance reads wallet" on public.festival_wallets
  using (user_id=auth.uid() or private.has_permission('finance.read') or private.has_permission('finance.refund'));
alter policy "active receiving accounts visible" on public.festival_wallet_receiving_accounts
  using (is_active or private.has_permission('finance.read') or private.has_permission('finance.refund'));
alter policy "wallet owner or finance reads topups" on public.festival_wallet_topups
  using (user_id=auth.uid() or private.has_permission('finance.read') or private.has_permission('finance.refund'));
alter policy "wallet owner or finance reads ledger" on public.festival_wallet_ledger
  using (user_id=auth.uid() or private.has_permission('finance.read') or private.has_permission('finance.refund'));
alter policy "vendor owners read settlement balance" on public.festival_wallet_vendor_balances
  using (exists(select 1 from public.vendors v where v.id=vendor_id and v.owner_user_id=auth.uid()) or private.has_permission('finance.read') or private.has_permission('finance.refund'));
