# Festival development hold and safe QA

## Current instruction

Festival activation is on hold. Continue implementing and testing the application, but do not initiate external money movement, email delivery, or production social publishing.

## Server-side protection

The following Edge Functions have a hard-coded `ACTIVATION_HOLD = true` guard and a second environment-flag check:

| Capability | Edge Functions | Required future flag |
|---|---|---|
| Ticket checkout | `create-ticket-checkout` | `FESTIVAL_CHECKOUTS_ENABLED=true` |
| Vendor package checkout | `create-vendor-enrollment-checkout` | `FESTIVAL_CHECKOUTS_ENABLED=true` |
| Marketplace checkout | `create-vendor-product-checkout` | `FESTIVAL_CHECKOUTS_ENABLED=true` |
| Paystack refunds | `process-payment-refund` | `FESTIVAL_REFUNDS_ENABLED=true` |
| Brevo email delivery | `dispatch-festival-notifications` | `FESTIVAL_EMAIL_DELIVERY_ENABLED=true` |

**Both** the code-level hold and the corresponding environment flag must be deliberately changed before any of these operations can run. Do not remove the code-level hold or set the flags without explicit owner approval. The browser also keeps its own development hold.

The Paystack webhook remains available to verify already-initiated provider events. It does not create new checkouts or initiate refunds.

## Work that can continue safely

- Public site, menu, Food Passport and guest/vendor/organizer portal development.
- In-app notification creation and inbox/read-state behavior.
- Reward catalogue and points reservation/reversal logic.
- Refund request creation, review queue display and rejection workflows.
- Vendor approval, menu moderation, event planning and organizer permissions.
- Static, source-contract, SQL-policy and browser layout tests.

Do not use live Paystack transactions, issue actual refunds, send test emails to real recipients, or connect/publish production social accounts during this hold.

## QA checklist before any future activation request

1. Confirm a dedicated festival owner account and role bootstrap.
2. Run guest registration, ticket history, Food Passport stamp collection, QR expiry and duplicate-scan checks using isolated test fixtures.
3. Run vendor application, approval, menu management and scan-permission checks.
4. Run organizer permission checks for vendor approval, reward fulfilment, finance review and notification administration.
5. Verify reward redemption reserves points once and rejection restores them exactly once.
6. Verify partial/full refund request limits, duplicate request protection and status reconciliation without calling Paystack.
7. Verify notification creation, in-app read state and email queue behavior without sending email.
8. Run Chromium/Selenium, JavaScript syntax, migration/RLS and Supabase security checks.
9. Obtain explicit owner approval before removing any hard hold or enabling a provider flag.
10. After separate approval, use provider test mode first and verify the full guest-to-vendor-to-finance journey before any live mode.

## Current test boundaries

A passing browser/source test does not prove a real authenticated guest-to-vendor-to-admin transaction. No real refund, outbound email or live payment test is authorized while activation remains on hold.
