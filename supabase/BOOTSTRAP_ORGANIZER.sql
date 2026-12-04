-- Run only after the festival owner has created their first account and verified its email.
-- Replace the email below with the exact organizer account email.
-- This is a privileged setup action. Never expose it in browser code.
update public.profiles
set role = 'organizer'
where id = (select id from auth.users where lower(email)=lower('REPLACE_WITH_OWNER_EMAIL'));
