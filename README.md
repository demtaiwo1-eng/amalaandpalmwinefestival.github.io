# Amala & Palmwine Festival

A Nigerian-rooted celebration of cuisines and food cultures from across Africa. The public experience highlights Nigerian dishes alongside West, East, North, Central and Southern African food traditions. Cuisine examples are editorial discovery content; they are not represented as confirmed participating vendors.

Directly maintained festival web application in `demtaiwo1-eng/amalaandpalmwinefestival.github.io`.

## Implemented in the repository

- Responsive festival landing page and participant portals.
- Pan-African cuisine discovery section with Nigerian cuisine at the centre, regional dish highlights, and vendor categories spanning African regions.
- Supabase Auth integration in the browser (email/password; profiles are created as guests).
- Guest interest registration and vendor/product interest tracking.
- Vendor applications, product catalogue, direct Paystack product checkout and media uploads to a private Storage bucket.
- Vendor product orders are priced and created server-side; verified webhook payments move orders to paid status, and vendors can update fulfilment progress for their own paid orders.
- Configurable vendor participation packages with advance-payment discounts, reserved spaces and Paystack checkout.
- Vendor analytics based on explicit customer interest and verified vendor orders.
- Organizer event, ticket category, 10% interest promotion and stage-programme controls.
- Vendor and performer approval queues; marketing media moderation.
- Paystack ticket checkout Edge Function with server-side pricing and inventory reservation.
- Paystack webhook signature verification and independent transaction verification.
- Ticket issuance after confirmed payment, owner QR payload generation and organizer-only single-use scanning.
- Instagram professional-account connection through Meta's Page-linked Instagram Graph API, encrypted token storage and an Instagram-only media picker. Facebook is used only as the OAuth/API bridge; Facebook posts are not imported or published.
- Chromium/Selenium smoke-test workflow and GitHub Pages deployment workflow.

## Current activation status — intentionally on hold

The public site and dedicated festival Supabase project are connected for continued development. **The owner has instructed that festival activation remains on hold.** Do not enable checkout, refund execution, or outbound email delivery during this development period.

Backend Edge Functions enforce this hold independently of the browser:
- Set `FESTIVAL_CHECKOUTS_ENABLED=true` only when the owner explicitly authorizes ticket, vendor-enrolment and marketplace checkout activation.
- Set `FESTIVAL_REFUNDS_ENABLED=true` only when the owner explicitly authorizes real Paystack refund submission.
- Set `FESTIVAL_EMAIL_DELIVERY_ENABLED=true` only when the owner explicitly authorizes outbound Brevo email delivery.
- These flags are absent / disabled by default. An unset flag keeps the corresponding operation blocked with HTTP 423.
- Each affected Edge Function also contains a hard development lock (`ACTIVATION_HOLD = true`), so even a previously configured environment flag cannot activate the operation.
- The browser also has a development hold in `assets/app.js`; do not remove it or enable external actions without explicit owner approval.

Guest, vendor and organizer portal development, Food Passport records, reward catalogue management, refund-request records, and in-app notifications can continue. No live payment, refund, social connection, or email-delivery test is authorized by the hold instruction. The Paystack webhook may continue verifying previously initiated transactions; no new checkout can be created while checkout activation remains off.

## Supabase setup

1. Create a dedicated Supabase project for this festival.
2. Apply `supabase/schema.sql` in the Supabase SQL Editor.
3. Set the public project URL and publishable key in `config.js`.
4. Configure the Edge Function secrets listed in `.env.example` in the Supabase dashboard.
5. Deploy the functions in `supabase/functions/`:
   - `create-ticket-checkout` (JWT required)
   - `create-vendor-enrollment-checkout` (JWT required)
   - `create-vendor-product-checkout` (JWT required)
   - `paystack-webhook` (JWT disabled; Paystack signature is verified in code)
   - `ticket-qr` (JWT required)
   - `scan-ticket` (JWT required; organizer role checked)
   - `social-oauth-start` (JWT required)
   - `social-oauth-callback` (JWT disabled; one-time OAuth state checked)
   - `social-media-library` (JWT required)
6. Set the Supabase Auth site URL and allowed redirect URLs to the deployed festival domain.
7. After the owner creates and confirms their account, run the one-time SQL in `supabase/BOOTSTRAP_ORGANIZER.sql` with the owner's email substituted.
8. Configure the Paystack webhook URL as `https://YOUR_PROJECT_REF.supabase.co/functions/v1/paystack-webhook`.
9. Configure the Meta app redirect URI to the `META_REDIRECT_URI` secret and request the permissions required for the connected Instagram professional account / Facebook Page.
10. Run the Chromium/Selenium workflow and complete end-to-end test transactions in Paystack test mode.

## Secrets and browser config

- `config.js` contains only the Supabase URL and public publishable key.
- Edge Function secrets include `SUPABASE_SERVICE_ROLE_KEY`, `PAYSTACK_SECRET_KEY`, `QR_SIGNING_SECRET`, `META_APP_SECRET`, and `SOCIAL_TOKEN_ENCRYPTION_KEY`.
- External activation flags are `FESTIVAL_CHECKOUTS_ENABLED`, `FESTIVAL_REFUNDS_ENABLED`, and `FESTIVAL_EMAIL_DELIVERY_ENABLED`; leave them unset while activation is on hold.
- Never commit `.env`, service-role keys, Paystack secret keys, Meta app secrets or QR signing secrets.
- `SOCIAL_TOKEN_ENCRYPTION_KEY` must be base64-encoded 32 random bytes.
- `QR_SIGNING_SECRET` must be a long random secret.
- Set `META_GRAPH_VERSION` to a currently supported Meta Graph API version before enabling social connection.

## Browser testing and deployment

Expected GitHub Pages project URL: `https://demtaiwo1-eng.github.io/amalaandpalmwinefestival.github.io/`. Enable it once in **Repository Settings → Pages → Build and deployment → Source: GitHub Actions**. The automated workflow currently cannot create the Pages site because the connected GitHub integration does not have permission to enable Pages for the repository.

- Run locally with a static server: `python -m http.server 8000`.
- Selenium test: `python tests/test_festival_ui.py`.
- GitHub Actions runs Chromium/Selenium checks on pushes and pull requests.
- GitHub Actions publishes the static site from `main`; GitHub Pages must be enabled for Actions deployment.

## Remaining production work

- Select and provision the dedicated Supabase project, apply and validate schema, configure secrets and deploy Edge Functions.
- Confirm the organizer's ticket categories, ticket prices, capacity, event date/venue and the final 10% promotion rules.
- Confirm the organizer's vendor participation/booth fee schedule and advance-payment discount deadlines.
- Add customer-side order history and automated email/SMS delivery updates, then complete refunds and reconciliation.
- Add social content publishing only after required Meta app review and permissions.
- Run live browser tests and payment/QR end-to-end tests against the connected production backend.
- Add official festival artwork, the approved theme song and final Instagram-derived brand refinements.

### Festival journal, Instagram curation and soundtrack

- The landing page includes editorial news/highlight cards. Published stories are read from `festival_stories` and link back to their original Instagram post or Reel.
- Organizers can curate Instagram-only stories and record private creative reviews (subject, composition, colour, typography, hook and an original festival marketing adaptation) from the organizer portal.
- Reused cover images require an explicit rights confirmation. Visual analysis notes are stored in the organizer-only `instagram_creative_reviews` table.
- The Wale Waves player follows the compact EPHINTA playback pattern: explicit user-initiated playback, pause/resume, volume and seeking. The selected EPHINTA Wale Waves track repeats continuously; browsers may block autoplay until the visitor presses Play.
- The public editorial cards remain as a fallback until the Supabase schema is applied and the organizer publishes Instagram-sourced stories.



## Official Instagram front-page media

The landing page uses Instagram's official embed script for the official festival Reel and public carousel/Reel posts. This displays the original publisher's media in place, with source attribution and outbound links, instead of downloading or rehosting temporary Instagram CDN assets. The embedded media may be unavailable when Instagram scripts are blocked or a visitor's privacy settings prevent third-party embeds; the direct post links remain as fallbacks. The festival editor-curated story feed is rendered separately so it does not overwrite the official Instagram media wall.


## Festival food court and advance vendor booking

- The landing page includes a public Lagos food-and-drink discovery directory with storefront-style displays, cuisine/menu highlights, contact links and add-to-plan controls.
- Directory entries are independent public business listings, not confirmed festival exhibitors, sponsors or partners. Menu prices are displayed only where a current published price source was found; other dishes are marked “request quote”.
- Approved festival vendor accounts are intended to supply live shop menus. The database migration adds optional discounted sale prices and promotion labels; checkout uses the discounted amount server-side.
- The migration creates a booking-enquiry table with customer/vendor/organizer access rules. The browser-side booking form is activated after the migration and Supabase connection are in place.
- Public directory businesses have direct WhatsApp enquiry links because they have not yet created festival vendor accounts. Their availability, prices, discounts and booking terms must be confirmed directly.
- Apply \`supabase/migrations/202612070001_marketplace_bookings.sql\` to an existing festival Supabase project. The same SQL is appended to \`supabase/schema.sql\` for fresh setup. Until applied, live sale pricing and booking enquiries are not active.


## Festival overview and expanded Lagos marketplace

The landing page now has a Festival at a Glance overview and an expanded public discovery directory. Public listings cover Nigerian restaurants and caterers, small-chops/grills, palm-wine and other refreshments, bakeries/desserts, juice makers and event food suppliers across Lagos Mainland and Island locations. Listings are prospects, not confirmed festival exhibitors, sponsors or endorsed partners. Their menu highlights are not a substitute for a current vendor quotation. Prices are shown only where a dated public menu was found (for example, Beccah's Kitchen menu updated November 2026); all other prices and festival discounts must be confirmed directly. Sources used for discovery include OwambePros, Celevend, TrustAm, BusyBuddies, BukaFinder and individual public business profiles. Contact details and locations should be reconfirmed before booking.


## Event Command Centre, reviews and rewards

- Guests can create event plans with event type, date, venue, guest count, budget range and requirements. Plans and planning tasks are private to the guest and authorized festival staff.
- Approved vendors can view a privacy-limited list of open event briefs and send quotations. Guests can compare quotations and accept one; accepting a quote updates the plan to planning and closes competing open quotations.
- Customers can review a vendor only after a verified paid order is marked completed. Reviews enter moderation before appearing publicly.
- A loyalty wallet awards 1 point per ₦1,000 of verified ticket or marketplace spending. The database transaction ledger prevents duplicate rewards if payment status updates are replayed.
- Apply migrations `202612070013_event_planning_loyalty_reviews.sql` and `202612070014_approved_vendor_event_plan_leads.sql` to an existing project. Fresh installations include the same SQL in `supabase/schema.sql`.
- These features still require end-to-end browser testing with real guest and approved vendor accounts. Rewards currently include a points ledger and referral codes. A qualifying first paid purchase of at least ₦1,000 after referral-code claim awards 100 points to each account. A redemption catalogue, cash-equivalent rewards and Food Passport attendance stamps are not yet enabled.


Referral implementation: migrations `202612070016_referrals_and_rewards.sql` and `202612070017_qualify_referral_rewards_on_first_purchase.sql` create personal referral codes, one referral claim per account, and idempotent purchase-qualified reward credits. The claim and reward functions run server-side; users cannot directly write their own referral or points records.


## Food Passport, rewards, refunds and notifications

- Ticket check-in awards a unique Festival Entry stamp. An approved vendor can scan a guest's short-lived signed Food Passport QR and award one stamp per vendor per event. The guest can view their stamp collection in the Guest Portal.
- Organizers can publish a points catalogue. Guests can redeem points through an atomic server-side transaction; staff can mark rewards fulfilled or reject a request, which returns the reserved points.
- Guests can request partial or full refunds against successful Paystack payments. Finance staff with the explicit `finance.refund` permission can submit the request to Paystack or reject it. A refund remains processing until Paystack sends a signed `refund.processed` webhook; only a fully refunded transaction is marked refunded in the order/ticket records.
- Payment, refund, reward and passport events create in-app notifications. The Paystack webhook and user actions dispatch queued email through Brevo when configured.
- Supabase Edge Function secrets required: `QR_SIGNING_SECRET` (signed ticket and Food Passport QR), `PAYSTACK_SECRET_KEY` (existing Paystack checkout/refunds), `BREVO_API_KEY`, and `BREVO_SENDER_EMAIL`. Set these in Supabase Dashboard → Project Settings → Edge Functions → Secrets; do not put secrets in GitHub or browser config. Without Brevo secrets, notifications remain queued and the in-app inbox still works.
- New Edge Functions: `food-passport-qr`, `scan-food-passport`, `process-payment-refund`, and `dispatch-festival-notifications`. Existing `scan-ticket` and `paystack-webhook` now award stamps and process refund webhooks.
- Existing deployments need migrations `202612071800_food_passport_rewards_refunds_notifications.sql`, `202612071801_notification_and_refund_permission_hardening.sql`, and `202612071802_food_passport_stamp_notifications.sql`. The same SQL is included at the end of `supabase/schema.sql` for new installations.
- Real-money refunds are deliberately not simulated in production. Test the refund lifecycle with a Paystack test-mode transaction and a test key before enabling live refunds. Browser smoke tests do not replace authenticated end-to-end tests with a guest, approved vendor and finance-enabled organizer account.


Paystack webhook endpoint for the festival project: `https://wrbnvennrmrcgxdqvyoq.supabase.co/functions/v1/paystack-webhook`. Confirm this URL is configured in the Paystack dashboard so the signed `charge.success`, `refund.pending`, `refund.processing`, `refund.failed`, and `refund.processed` events reach the project. Use Paystack test mode for the end-to-end refund test before enabling live refunds.
