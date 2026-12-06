-- Keep encrypted social credentials and short-lived OAuth state server-only.
-- The SECURITY DEFINER RPCs owned by postgres remain the only intended access path.
alter table private.social_tokens enable row level security;
alter table private.oauth_states enable row level security;

revoke all on table private.social_tokens from public, anon, authenticated, service_role;
revoke all on table private.oauth_states from public, anon, authenticated, service_role;
