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
- [ ] Push notifications for new requests (Phase 5). Until then partners see them when they open the app
