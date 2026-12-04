-- Kinship schema, phase 1.
-- Sensitive values (coordinates, addresses, phone numbers, message bodies) are stored as
-- application-encrypted text in columns named *_enc. The database never sees them in clear.

CREATE EXTENSION IF NOT EXISTS citext;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TYPE membership_tier AS ENUM ('free', 'plus', 'pro', 'premier');
CREATE TYPE circle_role AS ENUM ('admin', 'member');

CREATE TABLE users (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email            citext UNIQUE NOT NULL,
  email_verified_at timestamptz,
  phone_enc        text,
  phone_hash       text UNIQUE,
  phone_verified_at timestamptz,
  password_hash    text NOT NULL,
  first_name       text NOT NULL CHECK (char_length(first_name) BETWEEN 1 AND 50),
  last_name        text NOT NULL DEFAULT '' CHECK (char_length(last_name) <= 50),
  avatar_color     text NOT NULL DEFAULT '#5E5CE6',
  tier             membership_tier NOT NULL DEFAULT 'free',
  tier_expires_at  timestamptz,
  sos_pin_hash     text,
  failed_logins    int NOT NULL DEFAULT 0,
  locked_until     timestamptz,
  settings         jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now(),
  deleted_at       timestamptz
);

CREATE TABLE sessions (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  family_id     uuid NOT NULL,
  refresh_hash  text UNIQUE NOT NULL,
  device_id     text NOT NULL,
  device_name   text NOT NULL DEFAULT '',
  platform      text NOT NULL DEFAULT 'unknown',
  push_token    text,
  ip            inet,
  user_agent    text,
  created_at    timestamptz NOT NULL DEFAULT now(),
  last_used_at  timestamptz NOT NULL DEFAULT now(),
  expires_at    timestamptz NOT NULL,
  rotated_at    timestamptz,
  revoked_at    timestamptz,
  revoke_reason text
);
CREATE INDEX sessions_user_idx ON sessions (user_id) WHERE revoked_at IS NULL;
CREATE INDEX sessions_family_idx ON sessions (family_id);

CREATE TABLE otp_codes (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  target_hash text NOT NULL,
  purpose     text NOT NULL,
  user_id     uuid REFERENCES users(id) ON DELETE CASCADE,
  code_hash   text NOT NULL,
  attempts    int NOT NULL DEFAULT 0,
  expires_at  timestamptz NOT NULL,
  consumed_at timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX otp_lookup_idx ON otp_codes (target_hash, purpose, created_at DESC);

CREATE TABLE circles (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name       text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 40),
  created_by uuid REFERENCES users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE circle_members (
  circle_id       uuid NOT NULL REFERENCES circles(id) ON DELETE CASCADE,
  user_id         uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role            circle_role NOT NULL DEFAULT 'member',
  sharing_enabled boolean NOT NULL DEFAULT true,
  joined_at       timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (circle_id, user_id)
);
CREATE INDEX circle_members_user_idx ON circle_members (user_id);

CREATE TABLE circle_invites (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  circle_id   uuid NOT NULL REFERENCES circles(id) ON DELETE CASCADE,
  code_hash   text UNIQUE NOT NULL,
  code_enc    text NOT NULL,
  created_by  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  expires_at  timestamptz NOT NULL,
  revoked_at  timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX circle_invites_circle_idx ON circle_invites (circle_id) WHERE revoked_at IS NULL;

-- Raw location history. Pruned according to each user's membership tier.
CREATE TABLE locations (
  id          bigserial PRIMARY KEY,
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  recorded_at timestamptz NOT NULL,
  point_enc   text NOT NULL,
  battery     smallint CHECK (battery BETWEEN 0 AND 100),
  charging    boolean,
  activity    text,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX locations_user_time_idx ON locations (user_id, recorded_at DESC);

CREATE TABLE latest_locations (
  user_id     uuid PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  recorded_at timestamptz NOT NULL,
  point_enc   text NOT NULL,
  battery     smallint,
  charging    boolean,
  activity    text,
  place_id    uuid,
  since       timestamptz NOT NULL DEFAULT now()
);

-- Bubbles: share only an approximate area for a while.
CREATE TABLE bubbles (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  circle_id   uuid NOT NULL REFERENCES circles(id) ON DELETE CASCADE,
  center_enc  text NOT NULL,
  radius_m    int NOT NULL CHECK (radius_m BETWEEN 500 and 40000),
  expires_at  timestamptz NOT NULL,
  burst_at    timestamptz,
  burst_reason text,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX bubbles_active_idx ON bubbles (user_id, circle_id) WHERE burst_at IS NULL;

CREATE TABLE places (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  circle_id   uuid NOT NULL REFERENCES circles(id) ON DELETE CASCADE,
  name        text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 40),
  icon        text NOT NULL DEFAULT 'pin',
  geo_enc     text NOT NULL,
  radius_m    int NOT NULL CHECK (radius_m BETWEEN 50 AND 5000),
  created_by  uuid REFERENCES users(id) ON DELETE SET NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX places_circle_idx ON places (circle_id);

-- Who wants to hear when whom arrives at / leaves a place.
CREATE TABLE place_alerts (
  place_id    uuid NOT NULL REFERENCES places(id) ON DELETE CASCADE,
  watcher_id  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  subject_id  uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  on_arrive   boolean NOT NULL DEFAULT true,
  on_leave    boolean NOT NULL DEFAULT true,
  PRIMARY KEY (place_id, watcher_id, subject_id)
);

CREATE TABLE place_presence (
  place_id    uuid NOT NULL REFERENCES places(id) ON DELETE CASCADE,
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  inside      boolean NOT NULL,
  changed_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (place_id, user_id)
);

-- Arrivals / departures / check-ins / SOS, for the member timeline.
CREATE TABLE activity_events (
  id          bigserial PRIMARY KEY,
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  circle_id   uuid REFERENCES circles(id) ON DELETE CASCADE,
  kind        text NOT NULL,
  place_id    uuid REFERENCES places(id) ON DELETE SET NULL,
  payload_enc text,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX activity_user_idx ON activity_events (user_id, created_at DESC);
CREATE INDEX activity_circle_idx ON activity_events (circle_id, created_at DESC);

CREATE TABLE threads (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  circle_id   uuid NOT NULL REFERENCES circles(id) ON DELETE CASCADE,
  kind        text NOT NULL CHECK (kind IN ('circle', 'direct')),
  direct_key  text UNIQUE,
  created_at  timestamptz NOT NULL DEFAULT now(),
  last_message_at timestamptz
);
CREATE UNIQUE INDEX threads_circle_main_idx ON threads (circle_id) WHERE kind = 'circle';

CREATE TABLE thread_members (
  thread_id    uuid NOT NULL REFERENCES threads(id) ON DELETE CASCADE,
  user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  last_read_at timestamptz,
  PRIMARY KEY (thread_id, user_id)
);
CREATE INDEX thread_members_user_idx ON thread_members (user_id);

CREATE TABLE messages (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  thread_id   uuid NOT NULL REFERENCES threads(id) ON DELETE CASCADE,
  sender_id   uuid REFERENCES users(id) ON DELETE SET NULL,
  client_id   text NOT NULL,
  body_enc    text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (sender_id, client_id)
);
CREATE INDEX messages_thread_idx ON messages (thread_id, created_at DESC);

CREATE TABLE emergency_contacts (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name        text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 60),
  phone_enc   text,
  email_enc   text,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX emergency_contacts_user_idx ON emergency_contacts (user_id);

CREATE TABLE sos_events (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status       text NOT NULL CHECK (status IN ('active', 'cancelled', 'resolved')),
  trigger      text NOT NULL DEFAULT 'manual',
  point_enc    text,
  created_at   timestamptz NOT NULL DEFAULT now(),
  ended_at     timestamptz
);
CREATE INDEX sos_user_idx ON sos_events (user_id, created_at DESC);

CREATE TABLE notifications (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  kind        text NOT NULL,
  title       text NOT NULL,
  body        text NOT NULL,
  data        jsonb NOT NULL DEFAULT '{}'::jsonb,
  read_at     timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX notifications_user_idx ON notifications (user_id, created_at DESC);

CREATE TABLE audit_log (
  id          bigserial PRIMARY KEY,
  user_id     uuid,
  action      text NOT NULL,
  ip          inet,
  meta        jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX audit_user_idx ON audit_log (user_id, created_at DESC);
