# Architecture

```
 Flutter app (iOS / Android)                     API (Node.js 22, Fastify)            Data
 ┌───────────────────────────┐   HTTPS/REST   ┌─────────────────────────────┐   ┌────────────────┐
 │ UI (Cupertino)            │ ─────────────▶ │ auth · circles · locations  │──▶│ PostgreSQL 16  │
 │ Riverpod state            │                │ places · chat · sos · users │   │ (encrypted     │
 │ LocationEngine (geolocator│ ◀───────────── │ geofence evaluation         │   │  fields)       │
 │  + offline queue)         │   WebSocket    │ Socket.IO (Redis adapter)   │──▶│ Redis 7        │
 │ PushService (FCM/APNs)    │ ◀──── push ─── │ FCM HTTP v1, Twilio, SMTP   │   │ (rate limits,  │
 │ Keychain / Keystore       │                │ housekeeping jobs           │   │  revocations,  │
 └───────────────────────────┘                └─────────────────────────────┘   │  pub/sub)      │
                                                                                └────────────────┘
```

## Backend (`backend/`)
- `src/app.ts` builds the server: security headers, CORS, Redis-backed rate limiting, error envelope.
- `src/modules/*` one file per domain. Every circle-scoped route calls `requireMember` / `requireAdmin`.
- `src/services/locationView.ts` is the only code that turns stored locations into what others see
  (applies pauses, Bubbles and battery privacy). REST and realtime both use it.
- `src/services/geofence.ts` runs on every upload, with hysteresis, and sends arrive/leave alerts.
- `src/realtime/socket.ts`: clients join `user:`, `session:` and `circle:` rooms. Server emits only.
- `src/jobs.ts`: history retention by plan, expiry of OTPs, sessions, Bubbles, notifications.
- Stateless instances: scale horizontally behind a load balancer; Socket.IO fans out through Redis.

## App (`app/`)
- `lib/core`: theme tokens, API client (refresh single-flight, cert pinning), secure session store,
  realtime client, location engine, push, app lock.
- `lib/data`: models and a typed repository for every endpoint.
- `lib/state/providers.dart`: Riverpod providers; circle detail, places, threads and chat update live from the socket.
- `lib/features/*`: screens per area. `lib/ui`: shared components and formatting.

## API surface
All routes are under `/v1`. Errors are `{ "error": { "code", "message", "details" } }`.

| Area | Routes |
|---|---|
| Auth | `POST auth/register`, `auth/verify-email`, `auth/resend-code`, `auth/login`, `auth/refresh`, `auth/logout`, `auth/password/forgot`, `auth/password/reset`; `GET/DELETE auth/sessions`; `PUT auth/push-token` |
| Me | `GET/PATCH/DELETE me`, `POST me/password`, `me/phone`, `me/phone/verify`, `PUT me/sos-pin`, `GET me/export`, `GET/POST/DELETE me/emergency-contacts` |
| Circles | `GET/POST circles`, `GET/PATCH/DELETE circles/:id`, `GET/POST circles/:id/invite`, `POST circles/join`, `POST circles/:id/leave`, `PATCH/DELETE circles/:id/members/:userId`, `PUT circles/:id/sharing` |
| Location | `POST locations`, `GET circles/:id/members/:userId/history`, `POST .../refresh`, `POST/DELETE circles/:id/bubble`, `POST circles/:id/checkin` |
| Places | `GET/POST circles/:id/places`, `PATCH/DELETE circles/:id/places/:placeId`, `PUT .../alerts` |
| Chat | `GET circles/:id/threads`, `POST circles/:id/threads/direct`, `GET/POST threads/:id/messages`, `POST threads/:id/read` |
| SOS | `POST sos`, `POST sos/:id/cancel`, `GET sos/active` |
| Other | `GET notifications`, `POST notifications/read`, `GET /healthz` |
