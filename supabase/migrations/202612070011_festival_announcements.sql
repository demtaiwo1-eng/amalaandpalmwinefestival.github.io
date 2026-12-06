create table if not exists public.festival_announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null check(length(trim(title)) between 4 and 140),
  message text not null check(length(trim(message)) between 10 and 1600),
  announcement_type text not null default 'info' check(announcement_type in ('info','important','event','offer')),
  audience text not null default 'public' check(audience in ('public','vendors','team','all')),
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  is_published boolean not null default false,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists festival_announcements_public_idx on public.festival_announcements(is_published,starts_at,ends_at);
alter table public.festival_announcements enable row level security;
drop policy if exists "active festival announcements visible" on public.festival_announcements;
create policy "active festival announcements visible" on public.festival_announcements for select to anon,authenticated using (
  is_published=true and starts_at<=now() and (ends_at is null or ends_at>now()) and
  (audience in ('public','all')
   or (audience='team' and private.is_festival_team_member())
   or (audience='vendors' and exists(select 1 from public.vendors v where v.owner_user_id=auth.uid() and v.status='approved')))
);
drop policy if exists "permitted staff manage announcements" on public.festival_announcements;
create policy "permitted staff manage announcements" on public.festival_announcements for all to authenticated using (
  private.has_permission('content.manage') or private.has_permission('events.manage')
) with check (
  private.has_permission('content.manage') or private.has_permission('events.manage')
);
grant select on public.festival_announcements to anon,authenticated;
grant insert,update,delete on public.festival_announcements to authenticated;
drop trigger if exists apf_audit_festival_announcements on public.festival_announcements;
create trigger apf_audit_festival_announcements after insert or update or delete on public.festival_announcements for each row execute function private.log_festival_admin_change();
