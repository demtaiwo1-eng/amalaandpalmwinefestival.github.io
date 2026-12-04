# Amala & Palmwine Festival

A responsive festival website foundation for guests, vendors, performers and organizers.

## Current foundation

- Festival landing page with culture, cuisine, stage programme and marketplace sections.
- Guest interest registration with a proposed 10% eligible-ticket promotion.
- Portal previews for guests, vendors, organizers and performers.
- Vendor application preview with marketing media selection.
- Organizer demo interest export (CSV).
- Responsive layouts for mobile and desktop.
- Theme-music control placeholder, ready for an organizer-supplied/licensed audio file.

## Run locally

Open `index.html` in a browser. No build step is required for this initial static foundation.

## Important implementation status

This first commit is a front-end foundation, not a production ticketing or commerce system. Demo interest data is stored in the current browser only. There is no live authentication, shared database, payment processing, ticket issuance, QR check-in, notification service, vendor social-account authorization, or live analytics yet. The interface labels these areas as previews so demo activity is not mistaken for real transactions.

## Next implementation stages

1. Establish a shared API and persistent database for users, roles, event settings, vendors, products, media, interest registrations, tickets, orders and payments.
2. Add secure role-based authentication and organizer approval workflows.
3. Integrate a payment provider selected by the organizer; implement server-verified payment webhooks, ticket issuance and refund/reconciliation records.
4. Calculate vendor demand from explicit guest interests and confirmed orders, showing estimates separately from sales.
5. Implement the 10% interest offer as an organizer-configurable, auditable promotion with clear eligibility and redemption rules.
6. Add secure media storage and official social integrations where the relevant platforms grant API permissions.
7. Add event schedule publishing, maps, notifications, chat, QR ticket scanning and organizer reporting.
8. Add a mobile client using the same backend.
9. Run Chromium/Selenium browser and end-to-end tests on the deployed application.

## Branding and media

The current palette is an initial warm festival direction, not a verified extraction of the festival's official Instagram brand kit. Replace or refine it after reviewing approved festival artwork. Add the official theme song only when the organizer supplies or licenses the audio. Browsers require a user gesture before audio playback.

## Deployment

The repository is named `amalaandpalmwinefestival.github.io`; configure GitHub Pages to publish from the `main` branch, root folder.