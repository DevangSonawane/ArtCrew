# Art Crew: revamp to-do

Client brief from Dec 2026. Status as of 15 Dec 2026.

## Done in this pass
- [x] Renamed the app to **Art Crew** (Android launcher label, in-app copy, version 2.0.0+5)
- [x] Removed the onboarding flow. The app opens straight on Log in / Sign up
- [x] Log in / Sign up screen, styled after Advocate (photo hero with curved edge, pill Sign up | Log in toggle, serif headings) and TruMarkZ (clean labelled fields, pill buttons)
- [x] Client sign-up: name, email, mobile + OTP, password
- [x] "I am a creator" card at the bottom → partner screen with **Photographer | Studio | Creator** tabs on top, each with its own log in and sign-up
- [x] Studio sign-up: same steps as before, plus an optional GSTIN
- [x] Photographer sign-up: **Aadhaar and PAN are both mandatory**, with a "Fetch from DigiLocker (soon)" placeholder
- [x] Content creator sign-up: no KYC step. Asks for Instagram handle, niches, sample work and collab packages
- [x] Beige + charcoal palette with **light and dark themes** (follows the phone's setting; toggle on the auth hero and on Profile)
- [x] New bottom navigation: a docked charcoal bar with a beige pill on the active tab
- [x] Home redesigned: Ludhiana locality picker, Studios / Photographers / Creators tiles, category chips, "Top rated" carousel, card list
- [x] Mock data moved to **Ludhiana**: 6 photographers, 4 studios, 4 creators, plus bookings, chats and venues around the city

## Mock data notes
- Real Ludhiana businesses taken from public listings (Cliqora 2026 spotlight, ThreeBestRated, IndiaMART): NK Sharma Photography, Studio Memory Lane, Vidhi Film Studio, A Fotogenic Studio, Exclusive Photography, Focus Wedding Photographers, Sood Studios, Pixilar Studios, Kamal Studios, Sonia Studio
- Their ratings, review counts and founding years come from those listings. Prices, packages, bios and photos are mock data
- Localities are placeholders for Studio Memory Lane, Vidhi, Focus, Kamal and Sonia, because the listings didn't give one
- The content creators (Simran Kaur, Harman Gill, Arjun Malhi, Noor Sandhu) are made-up personas, so we don't put prices next to real people's names. They can be swapped for real creators once the client confirms them

## Next / backend phase
- [ ] DigiLocker integration for photographer Aadhaar + PAN
- [ ] Real OTP (SMS provider) and password reset
- [ ] GSTIN validation against the GST portal for studios
- [ ] Google sign-in
- [ ] Replace placeholder localities and stock photos with real ones (client to share)
- [ ] Confirm the creator list with the client and get their consent before listing real creators
- [ ] Creator-specific dashboard copy ("collabs" instead of "shoots")

## Phase 3: bookings & payments (16 Dec 2026)
- [x] Client: month calendar, live quote, 10-minute hold, Razorpay advance, reschedule, cancel with refund preview, review, invoice PDF
- [x] Partner: requests (accept / decline), bookings on the calendar, mark as done, monthly earnings
- [x] All partner reviews
- [ ] Try one real booking on the phone with Razorpay **test** keys on the server
- [x] Push notifications for new requests (Phase 5)

## Phase 4: KYC (17 Dec 2026)
- [x] Partner: Verification screen (not submitted / under review / verified / needs changes), from Profile → Verification & payouts, the dashboard and the sign-up KYC step
- [x] 5-step submit: identity (Aadhaar checksum, PAN) → Aadhaar front/back + PAN upload (photo, camera or PDF; private, key only) → optional GSTIN + certificate → bank (with cheque/statement) or UPI → review
- [x] Every server error handled: KYC_PENDING, KYC_ALREADY_APPROVED, DOCUMENT_REUSED (asks for fresh uploads), INVALID_DOCUMENTS / VALIDATION_ERROR (jumps to the step), KYC_NOT_CONFIGURED
- [x] Approval refreshes the partner (verified badge, pending_kyc → live) when the screen opens
- [x] Admin / support accounts open a KYC review queue (pending / approved / rejected, search, paging), full details, 5-minute document links (refetched when expired), checklist, approve and reject with reason (admin only)
- [ ] Server setup: KYC_ENCRYPTION_KEY in .env, S3/CloudFront policy, run migration 007_kyc.sql (backend team)
- [ ] Try one real KYC submission and approval on the phone against the live server
- [x] Push notification on approval / rejection (Phase 5)

## Enquiries & quotations (18 Dec 2026, ENQUIRIES_APP_API.md)
- [x] Client: "Get quotes" on every partner profile (and "Enquire" on packages) → one request to 1–5 partners: shoot type, dates, studio time, location, guests, budget, details, up to 10 reference photos
- [x] Client: Quote requests (Bookings tab card + Profile), grouped by request, Compare (2–4 side by side), quotation screen with price-drop note, PDF, decline / ask for changes, accept → 10-minute hold → Razorpay (or mock) → booking **confirmed** at once
- [x] Every error code handled: ENQUIRY_EXISTS / PARTNER_UNAVAILABLE (those partners are taken off), FOREIGN_IMAGE, ENQUIRY_LIMIT, QUOTATION_EXPIRED, NOT_AVAILABLE / SLOT_TAKEN, PHONE_NOT_VERIFIED, PAYMENTS_DISABLED
- [x] Partner: Enquiries inbox (dashboard section, Bookings card, Profile, nav badge) with CRM tabs and search; enquiry detail with stage, private notes, follow-up reminders, decline with reason
- [x] Partner: quotation editor (lines, discount, advance %, valid till, dates, studio hours / full day, terms), revise (changes only), renew expired, withdraw; Customers list
- [x] Pushes: enquiry_received, quotation_received / revised / rejected, enquiry_declined / cancelled / closed, followup_due open the right screen and refresh the lists
- [x] Partner Payouts screen (GET /partners/me/payouts, checked against Swagger): amount due per completed booking, transfers sent with bank/UPI reference; from Earnings and Profile
- [x] Inbox status filter (open, quote sent, booked, …) next to search
- [x] Payment orders kept on the phone, so a held booking or accepted quote can still be paid after the app is closed (until the 10-minute hold ends)
- [x] After paying for a quote: "You're booked" screen with a Message button; the chat is created straight away
- [ ] Try one full enquiry → quotation → payment on the phone against the live server
- [ ] Not on the server yet: chat before booking, custom package builder

## Home, categories & autocomplete (18 Dec 2026)
- [x] Home from one call (`GET /home`): banners, categories, partner rows with "See all"; the last answer is saved for offline launches
- [x] Language & city screen on first launch, and in Profile. The city picker hides while there is a single city; a removed city falls back to the default
- [x] Categories screen by partner type, and partner lists with type, area, price, sort and endless scrolling
- [x] Search screen with autocomplete (2+ characters, 250 ms), then full results
- [x] Partner sign-up and client preferences use the server's categories
- [ ] Try it on the phone, with a banner of each link type and some live partners
- [x] Every client and partner screen in Hindi (`lib/core/l10n_hi.dart`); admin stays in English
- [ ] Backend: `GET /search` ignores `city`

## Galleries, face search & albums (20 Dec 2026, GALLERY_APP_API.md)
- [x] Delivery tracker on confirmed / completed bookings, for client and partner
- [x] Partner: create gallery, folders (add, rename, reorder, delete), background uploads with per-file progress and retry, face status, settings, deliver, client's picks
- [x] Client: folders, grid, full screen + video, My picks with album limit, submit, background download to the phone, family links
- [x] Guests: `/g/{token}` without an account; also "Open a gallery link" on Welcome and Profile
- [x] Find my photos: consent, selfie, results, withdraw, every error code
- [x] Albums: partner versions and page order; client flip view, comments, history, approve
- [x] The five pushes open the right screen and refresh it
- [ ] Try it all on the phone against the live server: big uploads with the app minimised, a video, saving to the phone gallery, a selfie
- [ ] Website: host `/.well-known/assetlinks.json` (package in.tangoproduction.artcrew + release SHA-256) and `apple-app-site-association` on the share-link domain; confirm that domain is tangoproduction.in
- [ ] iOS: set the team and Runner.entitlements (Associated Domains) in Xcode
- [ ] Not on the server yet: thumbnails, zip download, guest QR code
