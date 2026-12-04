# Kinship

Private, real-time location sharing and safety for families and close friends.
A Flutter app for iOS and Android with an iOS-first design, and a hardened Node.js API.

| Welcome | Safety | Safety (dark) | Settings | Membership |
|---|---|---|---|---|
| ![](docs/screenshots/welcome.png) | ![](docs/screenshots/safety.png) | ![](docs/screenshots/safety-dark.png) | ![](docs/screenshots/settings.png) | ![](docs/screenshots/membership.png) |

## What is in the box (Phase 1)

- **Circles**: create, join with a 6-character code (expires in 3 days), admins, roles, remove, leave.
- **Live map**: every member on one map with avatar pins, battery, driving speed, "At Home since 3:15 PM".
- **Places & alerts**: geofences with radius, per-person arrive/leave alerts, who is where now.
- **Location history**: day-by-day trail and timeline (2 days free, up to 30 days on paid plans).
- **Privacy controls**: pause sharing per circle, **Bubbles** (approximate area for 1–6 h), battery sharing toggle.
- **Check-in**: "I'm here" with your location and a note.
- **Chat**: circle group chat and one-to-one threads, read receipts, offline retry.
- **SOS**: press-and-hold, cancellable countdown, alerts circles (critical push) and emergency contacts (SMS + email with a map link), PIN to cancel.
- **Account & security**: email verification, password reset, Face ID app lock, signed-in devices, SOS PIN, data export, account deletion.
- **Membership tiers**: Free / Plus / Pro / Premier, enforced on the server.

See [docs/PRODUCT_SPEC.md](docs/PRODUCT_SPEC.md) for the full feature-parity map and roadmap.

## Repository layout

```
backend/   Node.js 22 + TypeScript API (Fastify, PostgreSQL, Redis, Socket.IO)
app/       Flutter app (Cupertino UI, Riverpod, go_router, Google Maps)
docs/      Product spec, architecture, security model, design system, screenshots
```

## Run it locally

Requirements: Node 22, Docker (or local Postgres 16 + Redis 7), Flutter 3.50+, Xcode / Android Studio.

```bash
docker compose up -d postgres redis
```

```bash
cd backend && cp .env.example .env && npm ci && npm run keys
```

Paste the three printed values into `backend/.env`, then:

```bash
npm run dev
```

The API migrates the database on start and listens on `http://localhost:8080`. In development, verification
codes, SMS and pushes are written to the API log instead of being sent.

Run the app (iOS Simulator reaches `localhost`; the Android emulator uses `10.0.2.2`):

```bash
cd app && flutter pub get && flutter run --dart-define=API_BASE_URL=http://localhost:8080
```

### Keys you need to provide

| What | Where | Cost |
|---|---|---|
| Google Maps SDK key (iOS) | `app/ios/Flutter/Secrets.xcconfig` → `MAPS_API_KEY=...` | Free (mobile SDK map loads are unlimited) |
| Google Maps SDK key (Android) | `app/android/local.properties` → `MAPS_API_KEY=...` | Free |
| Firebase project (push) | `GoogleService-Info.plist`, `google-services.json`, and `FCM_SERVICE_ACCOUNT_B64` in the API | Free |
| SMTP (verification emails) | `SMTP_URL` | Free tier on most providers |
| Twilio (SOS texts, phone verification) | `TWILIO_*` | Pay per SMS |

Addresses come from the phone's built-in geocoder (Apple/Google on-device), so there is no paid Geocoding or Places API.

## Tests

```bash
cd backend && npm test
```

```bash
cd app && flutter analyze && flutter test
```

Regenerate the screenshots:

```bash
cd app && flutter test test_screens --update-goldens
```
