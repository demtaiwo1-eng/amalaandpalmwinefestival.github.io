# Festival administration and production setup

The public site and the dedicated Supabase project are connected. The festival database is isolated from the user's other applications.

## Activation hold

Festival activation is intentionally on hold. The following backend flags must remain unset or false:
- `FESTIVAL_CHECKOUTS_ENABLED`
- `FESTIVAL_REFUNDS_ENABLED`
- `FESTIVAL_EMAIL_DELIVERY_ENABLED`

The checkout, refund and email Edge Functions reject requests while their respective flags are disabled. Each also has a hard-coded `ACTIVATION_HOLD = true` server-side lock, so an existing environment value cannot override this hold. Do not create live payment or refund transactions, send outbound email, or connect production social accounts during this hold. Continue development and safe browser/source tests only.

## Developer administrator account

The developer account is separate from the Festival Owner account:

- Developer: `demtaiwo1@gmail.com` — team role `administrator`.
- Festival Owner: a separate email address, to be supplied later — team role `owner`.

The developer account must first register through the festival website and complete email verification. Then open the Supabase SQL Editor for project `wrbnvennrmrcgxdqvyoq` and run `supabase/BOOTSTRAP_DEVELOPER_ADMIN.sql`. The script checks the exact account and verified-email timestamp, creates a missing profile only if needed, activates the administrator team membership, and writes an audit record. It does not change the profile role, grant the owner role, or create credentials. Sign out and back in after the script succeeds.

Administrators have broad operational permissions, but owner-only checks remain reserved for the separate Festival Owner account. Do not add `team.manage` as a delegated permission or use the owner bootstrap script for the developer account.

## Owner account activation

The Festival Owner email has not yet been supplied. When it is available:

1. Create an account on the festival website using the exact owner email.
2. Verify that email and sign in once.
3. In the Supabase dashboard for project `wrbnvennrmrcgxdqvyoq`, open SQL Editor.
4. Open `supabase/BOOTSTRAP_ORGANIZER.sql`, replace `REPLACE_WITH_OWNER_EMAIL` with the verified email, and run it.
5. Sign out and sign back in. The separate account will then have the Festival Owner role.

Do not put either email or any service-role credential in browser code. Public registration never grants staff privileges.

## Team invitations

The Organizer portal now supports staff invitations with a seven-day expiry. Create the invite, copy its private link, and send it directly to the intended email address. The recipient must register or sign in using that same email and open the invitation link to accept it.

The current flow creates secure invitation links but does not send email automatically. Configure a trusted email provider before representing invitations as automatically emailed.

Roles include administrator, vendor manager, finance officer, marketing officer, programme manager, check-in staff and auditor. Administrators have broad access; the owner role cannot be assigned from the team screen. Delegated permissions are checked by database policies.

## Vendor and exhibitor workflow

Applications support food and cuisine vendors, palmwine and other drinks, restaurants, caterers, small chops, bakery, juices, grills, fashion, crafts, cultural experiences, games, entertainment, equipment hire, sponsors and exhibitors.

Applications remain pending until the festival team approves them. Approval unlocks a live storefront; vendors can manage menu items, prices, optional sale prices, promotions, booking enquiries and fulfilment updates.

Public directory listings are prospects, not confirmed exhibitors or sponsors.

## Central promotions

The Organizer portal can create festival-wide, category-specific, vendor-specific and product-specific discount codes. Promotions support percentage or fixed-Naira discounts, eligible order types, date windows, minimum order values, maximum discounts and redemption limits.

The checkout functions validate discount eligibility and calculate totals on the server. Vendor/category/product offers apply to vendor orders. Ticket and combined offers must be festival-wide. Redemption reservations are released if checkout initialization fails.

## Announcements and operations

Staff with the relevant permission can publish scheduled announcements for the public, approved vendors, festival team or everyone. Public announcements appear on the landing page during their active window.

The portal also includes event and ticket setup, vendor package management, vendor approvals, performer review, programme scheduling, content moderation, ticket check-in, Instagram editorial review and audit history.

## Payment and QR configuration

The payment Edge Functions are deployed with server-side activation guards. Do not enable checkout while the activation hold is in place. Only after explicit owner approval should the checkout flag be enabled and the Paystack secret configured:

- `PAYSTACK_SECRET_KEY`
- `APP_ORIGIN=https://demtaiwo1-eng.github.io`
- optionally `PAYSTACK_CALLBACK_URL` to a suitable return page

Configure `QR_SIGNING_SECRET` before generating or scanning ticket QR codes. Use a long random secret and keep it in Supabase secrets only.

For vendor Instagram connection, also configure `META_APP_ID`, `META_APP_SECRET`, `META_GRAPH_VERSION`, `META_REDIRECT_URI` (the `social-oauth-callback` function URL), and `SOCIAL_TOKEN_ENCRYPTION_KEY` (a base64-encoded 32-byte key). Configure the matching redirect URL and required permissions in the Meta developer dashboard. The social connection endpoints are deployed, but Instagram connection remains unavailable until these values and Meta app permissions are configured.

The Paystack webhook endpoint is `https://wrbnvennrmrcgxdqvyoq.supabase.co/functions/v1/paystack-webhook`. Add that endpoint in Paystack and subscribe to successful and failed charge events. The webhook independently verifies each transaction before marking orders paid.

## Database migrations

The dedicated project uses Row Level Security on its public application tables. Encrypted OAuth tokens and short-lived OAuth state are stored in the private schema, with table-level access revoked from API roles and server-only SECURITY DEFINER RPCs as the controlled access path. The migrations in `supabase/migrations` are the authoritative change history for team administration, delegated RLS permissions, promotions, audit logging, announcements and wallet circulation.
