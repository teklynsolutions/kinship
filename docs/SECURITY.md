# Security model

Location data shows where people, often children, are and live. The design assumes the database could leak
and that a phone could be lost or stolen.

## Data at rest
- **Field-level encryption** (AES-256-GCM) for coordinates, location history, place addresses, Bubble centres,
  messages, phone numbers, emergency contacts and invite codes. A database dump alone reveals none of them.
- Each ciphertext is bound to its owner with authenticated data (`loc:<userId>`, `msg:<threadId>`, …), so a
  ciphertext moved to another row fails to decrypt.
- **Versioned keys** (`DATA_KEYS=v1:…,v2:…`): add a key to rotate; old data stays readable.
  Keep keys in a secrets manager or KMS, never in the database.
- Secrets that only need comparing (refresh tokens, OTPs, invite codes, phone numbers for lookup) are stored as keyed HMACs.
- Passwords: argon2id (64 MiB, t=3), rehashed on login if parameters change. Length-first policy, common-password check.
- Retention: history is deleted automatically after the plan's window (max 31 days), and so are old OTPs, sessions and notifications.

## Authentication and sessions
- Access tokens: Ed25519-signed JWT, 10-minute lifetime, audience/issuer/type checked.
- Refresh tokens: opaque, 256-bit, **rotated on every use**. Reusing an old one after a 15-second race window
  revokes the whole session family (stolen-token detection). Revoked sessions are rejected immediately through Redis.
- One session per device. Users see and revoke devices. Password reset or change signs out everywhere else.
- Brute force: per-IP limits on auth routes, account lockout with exponential back-off (15 min → 24 h) plus an email,
  OTP attempt limits (5) and send throttling (1/min, 6/hour), invite-code guessing limit.
- No user enumeration: sign-up, login and reset return the same responses whether or not an account exists, with equalised timing.
- New-device sign-in emails.

## Authorization
- Every circle-scoped request re-checks membership in the database; outsiders get 404, not 403.
- Location views go through one function that enforces pauses, Bubbles and battery privacy.
- SOS cancellation needs the user's PIN when set.

## Transport and API
- HTTPS only in production (HSTS preload), strict CSP for API responses, `no-store` caching.
- Optional certificate pinning in the app (`API_PINNED_CERT_SHA256`).
- Request body limit 256 KB, schema validation (zod) on every input, 10 s statement timeout.
- Logs redact authorization headers, passwords, tokens, codes and coordinates.
- Audit log of security events (sign-in, failures, reuse detection, SOS, exports, deletions).

## On the device
- Tokens live in the iOS Keychain (this-device-only) or Android Keystore-backed storage; excluded from backups.
- Android: no app backups, cleartext blocked except for local development, `FLAG_SECURE` in release builds.
- Content is hidden in the app switcher; optional Face ID / Touch ID / passcode lock.

## Before launch (checklist)
- [ ] Put `DATA_KEYS`, `HMAC_KEY`, `JWT_PRIVATE_KEY` in a secrets manager; set `TRUST_PROXY=true` behind your load balancer.
- [ ] Postgres and Redis with TLS and encryption at rest; DB user without superuser rights; backups encrypted.
- [ ] Set `API_PINNED_CERT_SHA256` (current and next certificate) for release builds.
- [ ] Restrict Google Maps keys to the app bundle ID and package signature.
- [ ] Request Apple's Critical Alerts entitlement for SOS.
- [ ] Third-party penetration test and a privacy review (COPPA if under-13 users are allowed).
- [ ] Add dependency scanning (`npm audit` runs in CI) and Dependabot.
