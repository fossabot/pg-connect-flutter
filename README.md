# PG Connect Flutter starter
[![FOSSA Status](https://app.fossa.com/api/projects/git%2Bgithub.com%2Fmounishmars%2Fpg-connect-flutter.svg?type=shield)](https://app.fossa.com/projects/git%2Bgithub.com%2Fmounishmars%2Fpg-connect-flutter?ref=badge_shield)


## Local development

Run the backend with the `dev` profile and PostgreSQL first. For the backend
currently listening on port 8081, start an Android emulator and run:

```bash
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8081/api/v1 --dart-define=DEVELOPMENT_OTP=true
```

For a USB-connected Android phone, build the local test APK with:

```bash
flutter build apk --debug --dart-define=API_BASE_URL=http://127.0.0.1:8081/api/v1 --dart-define=DEVELOPMENT_OTP=true
adb -s PHONE_DEVICE_ID reverse tcp:8081 tcp:8081
```

Install `build/app/outputs/flutter-apk/app-debug.apk`. Keep the phone connected
and the backend running; this APK does not include a backend or work against a
hosted service. Repeat ADB forwarding after reconnecting the phone. Emulator
builds use `10.0.2.2`, not the phone's forwarded localhost address.

The iOS runner targets iOS 15 or later. Building and running it requires Xcode,
an iOS simulator or device, and CocoaPods or Flutter's Swift Package Manager
support. Select your own bundle identifier and signing team in Xcode before
running on a physical device. The generated `com.example.pgConnect` bundle ID
is a placeholder.

For an iOS simulator set `API_BASE_URL=http://localhost:8081/api/v1`. The backend
currently binds to localhost; a physical device needs a backend address it can
reach and an appropriately secured development network. Android debug builds
allow HTTP for local development; iOS allows local networking for simulator
development. Use HTTPS for deployed systems. The iOS runner and Stripe
checkout have not yet been built or tested on an iOS device or simulator.

Enter a phone number including the country code. The backend returns a
development OTP displayed in the app; no SMS is sent. The code expires after
five minutes. This login is available only in Flutter debug builds with the
explicit `DEVELOPMENT_OTP` flag and must never be enabled on an exposed server.
The session is stored in secure storage and `/me` determines owner access.

## Operations and admin

The bell opens a persistent inbox; the Profile page provides **Notifications**,
**Payments and receipts**, **Help and support**, **Account deletion** and, only
for server-approved administrators, **Admin workspace**. Both residents and
owners use the same support/inbox/account controls. Inbox badges refresh every
30 seconds and on push messages; paginated lists have refresh/load-more controls.

Receipts are fetched from scoped, server-verified endpoints before PDF export.
Use **Share / save PDF** to pass a payment/refund acknowledgement to the device
share sheet. Current gateway records are labelled **TEST MODE**, not GST tax
invoices. Refund receipts are separate; an unpaid invoice or offline cash record
does not fabricate a platform receipt.

Support includes ticket creation, conversations and administrator replies/status
updates. Real phone/email buttons appear only when configured on the backend;
otherwise the app explains that direct contact is unavailable. Deletion is a
reviewed request with visible blockers and review notes. Personal data is
anonymized only after approval; required financial/booking records are retained.
The app does not automatically cancel stays or forfeit refundable money.

Admin access comes from `/me.isAdmin` and is checked again by every backend
admin API. The area includes owner approvals, support/deletion queues, linked
read-only financial/booking records and audit history. Weekly payouts still
show `TEST_SIMULATED`; this release does not enable live money transfers.

### Device notifications

Android push builds also require the matching local
`android/app/google-services.json`. It is ignored by Git. The Google services
Gradle plugin generates native Firebase resources so messages can initialize
Firebase when Dart is not running. Push-enabled builds fail explicitly if this
file is missing; ordinary builds without Firebase configuration still work.

The current local project is `pg-connect-test`, Android package
`com.example.pg_connect`. Its downloaded client configuration and generated
Dart definitions are stored privately under
`$HOME/.config/pg-connect/pg-connect-test/`. To run the push-enabled emulator app:

```bash
flutter run -d emulator-5554 \
  --dart-define-from-file="$HOME/.config/pg-connect/pg-connect-test/flutter-push-defines.json" \
  --dart-define=API_BASE_URL=http://10.0.2.2:8081/api/v1
```

For the USB-phone APK, use the same definitions with
`API_BASE_URL=http://127.0.0.1:8081/api/v1` and the ADB forwarding instructions
above. These definitions enable push, not Firebase phone authentication; local
development OTP and all existing payment test gates remain unchanged.
Device permission/opt-in is required. An FCM accepted-send result alone is not
proof that Android displayed the notification; verify foreground banners,
background notifications and normal app termination separately. Android
force-stop intentionally suppresses messages until the app is opened again.

Build with `FIREBASE_PUSH_ENABLED=true` plus the Firebase client values listed
below (project ID, sender ID and platform app ID/API key). Set the matching
backend `PGCONNECT_PUSH_ENABLED`/project and secure server credentials. Client
configuration is not a service-account credential. For local push with
development OTP, leave `FIREBASE_AUTH_ENABLED=false` and set `DEVELOPMENT_OTP=true`;
production phone authentication uses its separate validated setup.

In **Notifications**, choose **Enable device notifications** to request OS
permission and register the device. Opt-in is stored per account; logout removes
server tokens. **Disable on this device** unregisters the token but does not
change the OS permission. Foreground updates show a banner; tapping a background
notification opens the inbox, which loads details under the current login.
The integration intentionally uses FCM's compatible token API, not the newer
opt-in Firebase Installation ID addressing API, to match the backend Admin SDK.
Android declares notification permission and disables automatic messaging
initialization until opt-in. iOS additionally needs Push Notifications,
Background Modes / remote notifications, signing and an APNs key in Firebase;
iOS has not been built or validated here.

Missing client/server configuration is explicit in the app. Real Firebase
delivery with `pg-connect-test` has been verified on the Android emulator:
the foreground update banner appeared, the background Android notification
appeared, and tapping it opened the inbox. These sends used the real FCM
service, not gateway doubles. Normal process-termination, physical-phone and
iOS delivery remain unverified. A server `SENT` record or an inbox item alone
is not proof that the device displayed a notification.

## Firebase phone sign-in (test setup)

Firebase sign-in is separate from development OTP. Register the Android
package shown in `android/app/build.gradle.kts` with the test Firebase project,
enable Phone authentication and add the debug signing SHA-1 and SHA-256.
Configure fictional test numbers in Firebase; do not share their codes. For
Android app verification on other builds, register the appropriate release
signing fingerprints as well. A production build needs its own project and the
intended production app identifier, rather than the current example ID.

Create a local JSON file outside the repository containing Firebase's **client**
configuration (not a service-account key):

```json
{
  "FIREBASE_AUTH_ENABLED": "true",
  "FIREBASE_PROJECT_ID": "your-test-project-id",
  "FIREBASE_MESSAGING_SENDER_ID": "your-sender-id",
  "FIREBASE_ANDROID_APP_ID": "your-android-app-id",
  "FIREBASE_ANDROID_API_KEY": "your-android-client-api-key",
  "API_BASE_URL": "http://10.0.2.2:8084/api/v1"
}
```

Obtain these values from Firebase project settings for the registered Android
app. Run a separate Firebase-configured backend and fresh database as described
in the backend README, then build with
`flutter run --dart-define-from-file=/path/outside/repository/firebase-test.json`.
Do not set `DEVELOPMENT_OTP` in this build. Release builds require HTTPS for the
API. Firebase maintains the session and refreshes ID tokens; signing out
revokes sessions on all devices. Test sign-in, refresh and revocation against
the configured project before relying on them.

For iOS, register a separate iOS app and supply `FIREBASE_IOS_APP_ID`,
`FIREBASE_IOS_API_KEY` and `FIREBASE_IOS_BUNDLE_ID` alongside the common
settings. iOS phone authentication also requires Apple signing and Firebase's
APNs / reCAPTCHA setup. The iOS integration has not been built or tested.
Real SMS is subject to Firebase billing and quotas; fictional test numbers are
for development only.

Run the existing development-login tests with
`flutter test --dart-define=DEVELOPMENT_OTP=true`.

## Connected screens

### Instant bookings, walk-ins and settlements (test mode)

Enable `INSTANT_BOOKING_ENABLED=true` on the backend. Near-term bookings ask
for an exact move-in date from today through the next seven days. After review,
a ten-minute checkout hold is created and the full configured advance is paid
through native **Razorpay test checkout**. Only backend-verified capture
confirms the bed; a mobile callback is not proof of payment. Resume a checkout,
release its hold, or check refunds from **Bookings**. SDK checkout is never
opened with a live key. Positive advance and backend test credentials are
required; zero advance does not silently create a free booking.

Later dates (8-365 days ahead) create enquiries only, with no payment or bed
reservation. These are available even when every bed is occupied. View them
from **Bookings > Future move-in enquiries**.

Owners tap an active bed in **My PGs > Inventory** to register a walk-in with
resident details, move-in date and cash/UPI/bank advance actually collected.
Internet is required; the server checks the same inventory and checkout holds.
These payments are **recorded by the owner**, not gateway-verified or credited
to the platform ledger. Phone numbers do not link residents to customer
accounts, so online invoicing is unavailable for unverified walk-in residents.

Owners record actual check-in from **Bookings**; collected online advance is
held until then. **Weekly settlements** shows the test ledger, 5% commission
on paid rent only, an INR 1,000 reserve per owner, refunds and recoverable owner
debt. Weekly batches are **simulations**, not bank transfers. Test refunds can
be requested from booking/invoice payment details. Before owner-recorded
check-in, customer cancellation returns the full online advance; afterwards,
owners return amounts under the disclosed terms. Refunds are not instant.
Live payments/payouts, production marketplace onboarding and long-term deposit
returns are not implemented; see the backend README for required configuration.

### Room pricing and legacy booking requests

Owners configure each room's monthly rent without food, optional total rent
with food, total one-time advance and refundable portion. The remainder is
non-refundable and requires a reason. A positive advance requires payment and
refund terms, including the refund timeline. Existing rooms retain their rent,
with food unavailable and zero advance until configured by the owner.

Customers see this breakdown in PG details and choose their food option in
the review sheet. Dismissing the sheet submits nothing. When instant booking
is disabled, the legacy request flow charges nothing and requires owner
approval. The selected rent,
advance breakdown and terms are saved with the booking and shown to both
customer and owner. Post-check-in refundable amounts are subject to those terms.
Historical bookings whose prices
were not recorded are labelled explicitly. If pricing changes before submission,
the details refresh and the customer must review and confirm again.

### Location and Maps

Discovery requests location permission while in use, resolves the current city
using the device geocoder, and prioritizes that city's PGs before pagination.
Other cities remain visible and search filters still apply. If detection fails
or permission is denied, a visible message allows retry and normal search.
Exact coordinates are not sent to the backend or stored. Tapping a property's
address opens a Google Maps search in an external app or browser.

The app loads properties and available beds, submits booking requests, lists and
cancels pending customer bookings after confirmation, and shows invoices. Approved owners can see
their dashboard, property list and bookings, approve or reject requests, and
mark approved bookings completed after confirmation. Completing a booking frees
the bed but does not change existing invoices.
Each customer may have one pending or approved booking per property; cancelling
a request, rejection or completion permits another when no active booking
remains. Existing duplicate requests must be reviewed individually.
Other beds show a disabled **Request** button while an active booking remains.
Owners can add and edit properties, rooms and beds, and create invoices for
approved bookings. From a property, use **Manage photos** to upload JPEG or
PNG images (up to 10 photos, 5 MiB and 16 megapixels each), choose the cover,
change their order or delete them. Photos on active properties are public;
customers can swipe the gallery or tap a thumbnail to view them. Remove
sensitive image metadata such as location before uploading. Owners can
create an invoice from the invoice tab by selecting an approved booking, or
directly from an approved booking.
The owner overview shows the latest pending booking requests with approval and
rejection actions. Property and booking lists are capped at 100 by the API; when
that limit is reached, overview counts are lower bounds and pending requests
only cover the 100 most recent bookings.
Owners can select standard amenities using **Manage amenities**. Residents can
search by property, city or area, filter by maximum rent, available beds and
amenities, load more results, and save properties from their detail pages.
Search updates after typing; use **Apply filters** in the filter sheet or the
quick filters to refine results. Saved properties are account-specific and can also be saved or
removed using the heart on a listing. Customer and owner navigation include
dedicated saved-stays and invoice tabs respectively.
The account screen allows owner applications and role switching for approved
owners. An administrator approves owner applications in the protected mobile
workspace; the backend still enforces access. See the backend README.

## Still to build

- End-to-end Firebase sign-in validation and production security hardening.
- Invoice editing, cancellation and automated recurring billing.
- Real Razorpay/Stripe sandbox validation, disputes and production readiness.
  Do not enable live payments.
- Production photo storage, subscriptions and broader device tests.
- Physical-device/terminated-process/iOS push validation, production contact details, statutory tax
  invoicing and legally defined retention/backup erasure procedures.

Never put Stripe secret keys in the app. A client callback is not proof of
payment; the backend must verify and record payment state.

## Stripe test checkout

Enable Stripe test checkout and configure webhook forwarding on the backend as
described in its README.
Restart the backend after configuring the sandbox key and webhook secret. Then
rebuild and run the app with your sandbox **publishable** key:

```bash
flutter run -d emulator-5554 \
  --dart-define=API_BASE_URL=http://10.0.2.2:8081/api/v1 \
  --dart-define=DEVELOPMENT_OTP=true \
  --dart-define=STRIPE_TEST_CHECKOUT=true \
  --dart-define=STRIPE_PUBLISHABLE_KEY=<your-test-publishable-key>
```

Replace the placeholder with your own `pk_test_` key. Do not supply a Stripe
secret key to Flutter. Open an unpaid invoice to start test checkout. Payments
go to the platform account; there are no owner payouts. The app displays
pending until the server confirms the payment and can resume or cancel an open
payment. Never use live cards in this test flow.

Native plugin changes require a full rebuild; hot reload is insufficient.
For an iOS simulator, select its device ID and replace the Android API URL with
`http://localhost:8081/api/v1`. The iOS URL scheme is configured for Stripe
redirects, but iOS checkout still needs end-to-end testing.


## License
[![FOSSA Status](https://app.fossa.com/api/projects/git%2Bgithub.com%2Fmounishmars%2Fpg-connect-flutter.svg?type=large)](https://app.fossa.com/projects/git%2Bgithub.com%2Fmounishmars%2Fpg-connect-flutter?ref=badge_large)