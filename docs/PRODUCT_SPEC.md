# Product spec and feature parity

Kinship is a family-safety app in the category led by Life360. This document maps every feature in that
category to its status in Kinship. Kinship has its own name, brand, artwork and copy; nothing is copied
from another product.

> The competitor's website and store listing could not be reached from the build environment, so this
> inventory is built from public knowledge of the category. Please review it against the live app and
> add anything missing.

Legend: ✅ built in Phase 1 · 🟡 partially built · 🔜 planned (phase noted)

## Location & circles
| Feature | Status | Notes |
|---|---|---|
| Circles (private groups), multiple circles, circle switcher | ✅ | Up to 20 circles per person |
| Invite by code / share sheet | ✅ | 6-char code, 3-day expiry, admin can regenerate |
| Admin roles, remove member, leave, delete circle | ✅ | Admin rights pass on automatically |
| Live map of members with avatars | ✅ | Socket updates, battery, speed |
| Member status line ("At Home since…", "Driving · 45 mph", address) | ✅ | Addresses via on-device geocoder |
| Request a location refresh | ✅ | Silent push + socket nudge |
| Directions to a member | ✅ | Opens Apple Maps / Google Maps |
| Location history with daily timeline | ✅ | 2 / 7 / 30 days by plan |
| Battery level and low-battery alerts | ✅ | Can be hidden per user |
| Pause location sharing per circle | ✅ | Circle is notified |
| Bubbles (approximate location for a while) | ✅ | Obfuscated centre, history hidden, bursts on SOS |
| Check-in ("I'm here") | ✅ | |
| Offline buffering of locations | ✅ | Up to 500 points, batch upload |

## Places
| Feature | Status | Notes |
|---|---|---|
| Add places with name, icon, radius, address search | ✅ | |
| Arrival / departure alerts per person | ✅ | Hysteresis prevents edge flapping |
| Who is at a place now | ✅ | |
| Place alert limits by plan | ✅ | Free: 2 places |

## Safety
| Feature | Status | Notes |
|---|---|---|
| SOS / help alert with countdown | ✅ | Press-and-hold + cancellable countdown |
| Alert emergency contacts by SMS and email | ✅ | Twilio + SMTP |
| PIN to cancel SOS | ✅ | |
| Critical alerts (break Do Not Disturb) | 🟡 | Payload sent; iOS needs Apple's Critical Alerts entitlement |
| Crash detection | 🔜 Phase 2 | Accelerometer impact + speed drop, auto SOS with countdown |
| 24/7 emergency dispatch | 🔜 Phase 3 | Needs a monitoring-centre partner |
| Roadside assistance | 🔜 Phase 3 | Needs a partner |
| Identity theft protection, data-breach alerts | 🔜 Phase 3 | Needs a partner (e.g. breach-monitoring API) |
| Stolen phone protection | 🔜 Phase 3 | |

## Driving
| Feature | Status | Notes |
|---|---|---|
| Drive detection and live speed | ✅ | Speed-based; shown on map and in history |
| Drive reports: trips, top speed, hard braking, rapid acceleration, phone use | 🔜 Phase 2 | Server-side trip segmentation |
| Weekly driver summary | 🔜 Phase 2 | |

## Messaging & notifications
| Feature | Status | Notes |
|---|---|---|
| Circle group chat | ✅ | Encrypted at rest, idempotent send |
| One-to-one chat | ✅ | |
| Read receipts, unread badges | ✅ | |
| Push notifications (FCM / APNs) | ✅ | Per-type mute settings |
| In-app notification history | ✅ | |
| Photos in chat | 🔜 Phase 2 | |

## Item & pet tracking
| Feature | Status | Notes |
|---|---|---|
| Bluetooth trackers for keys, wallets, pets | 🔜 Phase 3 | Needs a hardware choice (own tag or a partner) |
| Pet GPS tracker | 🔜 Phase 3 | |

## Account, privacy & membership
| Feature | Status | Notes |
|---|---|---|
| Email sign-up with verification, sign-in, password reset | ✅ | |
| Phone verification | ✅ | |
| Face ID / passcode app lock | ✅ | |
| Signed-in devices, remote sign-out | ✅ | |
| Download my data, delete account | ✅ | GDPR / CCPA |
| Membership tiers with server-side limits | ✅ | Free / Plus / Pro / Premier |
| In-app purchase (StoreKit 2, Google Play Billing) | 🔜 Phase 3 | Server receipt validation |
| Sign in with Apple / Google | 🔜 Phase 2 | |
| Home-screen widget, Apple Watch | 🔜 Phase 4 | |

## Roadmap
1. **Phase 1 (this delivery)**: everything marked ✅.
2. **Phase 2**: crash detection, drive reports, photos in chat, Sign in with Apple/Google, native background
   location tuning (significant-change + region monitoring on iOS), admin web dashboard.
3. **Phase 3**: in-app purchases, partner integrations (dispatch, roadside, identity), Bluetooth trackers.
4. **Phase 4**: widgets, Apple Watch / Wear OS, Live Activities.
