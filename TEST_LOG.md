# Art Crew: phone test log

Plain-language record of what was tested, what went wrong and what was done about it.
Started 22 Dec 2026, on the USB phone, against the live server.

## Problems found

| # | What you see | Why it happened | Status |
|---|---|---|---|
| 1 | Freelancer verification refuses some valid Aadhaar numbers | We first blamed the spaces in the number. **That was wrong:** the app now sends only the 12 digits, and the server still refused the same number twice ("not a valid 12-digit Aadhaar number"). It then accepted the example from its own guide (ending 0124) from the same phone and app. Both numbers pass the official Aadhaar checksum | **You said on 22 Dec that this is now fixed. Not rechecked here.** To check it: submit a number that was refused before. Earlier note for the backend team: find why `POST /partners/me/kyc` accepts the guide's example but refuses another number with a correct checksum (status 422, field `aadhaar_number`). Until then, some partners may not be able to verify |
| 2 | The same message shows the computer name `aadhaar_number` | The app showed the server's message word for word | Fixed. All field messages now use normal words, such as "Bank IFSC is required" |
| 3 | A new partner's page says "NEW ON TANGO" | Old brand name left behind | Fixed, seen on phone |
| 4 | Partner cards say "New (0)" | The review count showed even when there were none | Fixed, seen on phone |
| 5 | "0+ shoots done" | A "+" was always added | Fixed, seen on phone |
| 6 | Every partner "Responds in ~1 hr" | The app made this up when the server had no figure | Fixed, seen on phone. Hidden until there is a real figure |
| 7 | "Mumbai, Ludhiana" as a location | "Ludhiana" was added to every address | Fixed, seen on phone |
| 8 | Message button says "Chat: coming soon" | Chat exists, but opens only after the advance is paid | Fixed, seen on phone. The button now says so |
| 9 | Search says "1 packages" | No singular wording | Fixed in code |
| 10 | Hidden error on Preferences and New address (nothing visible to users) | Switches were drawn on a background that hides their tap effect | Fixed in code for all cards and pop-up sheets |
| 11 | A package made from the Birthday Bash template lost its "80 edited photos" when saved | The package form kept only its five standard items and silently dropped the rest | Fixed, seen on phone. Added an automatic test |
| 12 | Freelancer's home says "You're live", and below it "Needed before you go live · Not verified" | The app did not expect a live partner with no ID on file | Wording fixed in code |
| 13 | **Test Freelancer is live with a "verified" badge, but the server says no ID was ever submitted** | You approved it by hand as admin. So the server did not give the badge by itself, but an admin can verify a partner who has sent no documents | **Please decide:** should approval be blocked until ID is on file? That is a server/admin change |
| 14 | "Get booked" on the sign-up screen was unclear | Your request | Now "Join as a partner", in smaller text so it is not cut off. Seen on phone |
| 15 | New address form is slightly too tall when the keyboard is open | The form could not scroll | Fixed in code |
| 16 | "Report review" form has the same fault as the address form | The form could not scroll | Fixed in code |
| 17 | Studios were told "Pick what you shoot" | One message was used for every partner type | Fixed in code. Studios and creators now have their own wording |
| 18 | **Anyone can read a studio's full address and owner name without logging in** | The server puts them in the public partner listing. The sign-up screens promise the address is shared only after booking and owner details stay private | **Backend team to fix before launch.** The server must leave them out |
| 19 | **Every studio page said "verified ID & business"** | It was fixed text, shown even for a studio that never sent any ID | Fixed, seen on phone. The claim is removed |
| 20 | A studio's equipment and studio type were missing from its page | The page never showed them, though studios are asked for both | Fixed, seen on phone |
| 21 | "1 extras" on the studio page, and an "About" heading with nothing under it | No wording for one, or for an empty description | Fixed. "1 extra" seen on phone |
| 22 | "Studio time (2 h) × 2" looks like hours are charged twice | The app added "× 2" to a line that already had the hours. The price itself was right | Fixed in code |
| 23 | When the server refuses a price in a quote, nothing marks which line is wrong | The reason only appeared in a brief pop-up | Fixed, seen on phone. It now shows under the line |
| 24 | A price of ₹6 crore is refused with "must be whole rupees" | The price is too large, but the server's message says something else | **Backend team:** correct the message and tell us the limit |
| 25 | Earnings showed "2026-12" | The server's raw date was shown | Fixed: "December 2026" |
| 26 | "Add partners" list logged drawing errors | Same cause as the earlier list errors: the tap effect was hidden | Fixed in code |
| 27 | Delivering photos before the shoot date marks the shoot as done | The server allowed delivery on 22 Dec for a 7 Jan shoot, then ticked "Shoot done" | **Please decide:** should delivery be blocked until the shoot date? |
| 28 | After a partner declines a request, the page says "You cancelled this booking" | The server gives the same reason for declining and cancelling | Fixed, seen on phone: "You couldn't take this booking" |
| 29 | A studio's quote form suggests photographer text ("Raw photos within 7 days") | One set of examples was used for every partner type | Fixed. The new terms example was seen on phone |
| 30 | **The client was suddenly logged out while using the app** | The server was briefly down (error 502) while the app was renewing the login. The app took any failure as "session ended". A short outage could have logged out many users at once | Fixed in code with 5 new tests. The app now logs out only when the server rejects the login. **Backend team:** check why the server returned 502 on 22 Dec between about 2:34 and 2:39 PM |
| 31 | The app's internal log could contain the private login token | A connection error was logged in full, address and all | Fixed. The token is never logged |
| 32 | **A family member who opens a gallery link in a browser sees raw computer code, not photos** | The server gives out its own internal address (`/api/v1/public/g/...`), and the website has no gallery page (`tangoproduction.in/g/...` says "Page not found") | **Not fixed.** Needs a gallery page on the website, and the server must give out that address |
| 33 | **The app refused its own family links** ("That isn't a gallery link") | The app only knew the `/g/...` form, not the address the server really gives | Fixed, seen on phone |
| 34 | **A studio booked through a quote shows the client's venue as the location** | The booking copies the "Where" text from the quote request instead of the studio's address | **Backend team:** use the studio's address for studio bookings, or the client may go to the wrong place |
| 35 | Comparing quotes did not show a studio's time | The time was left out of the comparison | Fixed in code |
| 36 | After booking Test Studio, the button said "Message Test" | Studio names were shortened like a person's first name | Fixed in code: "Message the studio" |

## Working

- Client compares two quotes, accepts the studio's and pays ₹2,400 in test mode (AC1007). It is confirmed at once
- Client sees the delivered gallery, picks 2 photos, is stopped at the third, and sends the picks
- Family link: opens in the app without a login, hides Download when not allowed, and stops working as soon as it is turned off
- Payments page: ₹4,920 paid and ₹1,470 refunded, matching the bookings. Both refunds now say "Refunded"
- Client gets notifications for quotes, refunds, the declined booking, the confirmed booking and delivered photos
- Studio declines a booking with a reason; the client's full ₹720 is refunded and the slot is free again
- Studio quote by the hour: 20 Jan, 10 AM for 4 hours, ₹8,000. Sending without a time is refused
- Studio takes a day off: clients can't book it. Undone after the test
- Photo gallery: create, add a folder, upload 4 test photos, set a pick limit, deliver to the client
- A folder with photos in it can't be deleted
- Sending ID for review: all 5 steps, document upload, UPI payout. The page then shows "Under review", with only the last digits of the Aadhaar and PAN
- Freelancer accepts a booking; it becomes Confirmed and shows on the right calendar day
- Phone numbers typed in chat are hidden
- Quote sent: ₹60,000 less ₹5,000 = ₹55,000, advance ₹16,500. Empty quotes and oversized discounts are refused
- Earnings: 10% fee on ₹3,500 is ₹350, so ₹700 from Art Crew and ₹2,450 from the client
- Notifications for a new booking and a new enquiry
- Booking and paying the 30% advance for a freelancer (AC1004), creator (AC1005) and studio (AC1006). Razorpay is on **test keys**, so no real money moved
- Leaving checkout keeps the slot held; a declined payment can be retried
- Past days, Sundays off and start times that run past closing are refused
- Prices, add-ons, 30% advance and balance are correct for all three
- Client sends a chat message on a paid booking
- Quote request to two partners; a budget with maximum below minimum is refused
- Cancelling 17 days ahead gives a 100% refund, shown in Payments & refunds
- Welcome, login screen, opening the shared gallery link box
- Client sign-up; an invalid email is blocked
- Home, search, categories, partner page
- Save preferences, add an address, favourite a partner, create a shortlist, log out
- Staying signed in after the app reloads
- Freelancer sign-up up to the last step: photo upload, specialties, two packages (single price, and five services), remove a package, day rate, add-on, working days
- Studio sign-up, start to finish: address, space, amenities, equipment, photos, hourly and day rates, add-on. Hidden from clients while in review, live after admin approval
- Creator sign-up, start to finish: photos, niches, one collab package, day rate, working days. Now live and listed to clients
- Freelancer submitted for review, now live and listed to clients
- Leaving the freelancer setup half-way and resuming it from the dashboard

## Not tested yet

- After an ID is rejected: the reason shown and "Submit again"
- Verification (Aadhaar, PAN, bank) and admin approval
- Partner side: mark a shoot as done
- Creator answering bookings and quote requests
- Reviews, moving a booking to another date, photo albums, "Find my photos"
- Whether shared shortlist links have the same browser problem as family links
- **Before launch:** the server must switch to Razorpay live keys

## Please decide: bug or feature?

- "Find my photos" (face matching with a selfie) is switched on by default for every new gallery. Should the partner have to turn it on?
- Google and Apple buttons are always shown, but only say "isn't connected yet"
- "Continue setup" always restarts at step 1 instead of the first unfinished step
- A content creator's package form offers photographers' templates (Maternity, New Born, Birthday) and starts as "Birthday Shoot"
- The Call button on a partner's page says "coming soon"
- The app shows v2.1.0 in Profile, but the project's version is 2.0.0
- The live partner "Harsh" has a screenshot of a Google sign-in prompt, with an email address, as the public cover photo

## Client guide

Full step-by-step guide for the client, covering every feature: https://claude.ai/artifact/7APW7QcN4GEUcc7HrzifG5
