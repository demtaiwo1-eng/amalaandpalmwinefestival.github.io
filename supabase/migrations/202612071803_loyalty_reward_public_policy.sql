drop policy if exists "public read active loyalty rewards" on public.loyalty_rewards;
create policy "public read active loyalty rewards" on public.loyalty_rewards
for select to anon,authenticated
using(is_active=true and (starts_at is null or starts_at<=now()) and (ends_at is null or ends_at>now()));