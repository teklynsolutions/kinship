import type { Ctx } from '../context.js';
import type { Queryable } from '../db/pool.js';

export interface StoredPoint {
  lat: number;
  lng: number;
  accuracy: number;
  speed?: number | null;
  heading?: number | null;
  altitude?: number | null;
  address?: string | null;
}

export interface MemberLocation {
  state: 'live' | 'paused' | 'bubble' | 'unknown';
  point?: { lat: number; lng: number; accuracy: number; speed: number | null; heading: number | null };
  bubble?: { lat: number; lng: number; radiusM: number; expiresAt: string };
  recordedAt?: string;
  since?: string;
  battery?: number | null;
  charging?: boolean | null;
  activity?: string | null;
  placeId?: string | null;
}

export interface MemberView {
  userId: string;
  firstName: string;
  lastName: string;
  avatarColor: string;
  role: 'admin' | 'member';
  location: MemberLocation;
}

interface Row {
  user_id: string;
  first_name: string;
  last_name: string;
  avatar_color: string;
  role: 'admin' | 'member';
  sharing_enabled: boolean;
  share_battery: boolean | null;
  recorded_at: Date | null;
  point_enc: string | null;
  battery: number | null;
  charging: boolean | null;
  activity: string | null;
  place_id: string | null;
  since: Date | null;
  bubble_center: string | null;
  bubble_radius: number | null;
  bubble_expires: Date | null;
  bubble_id: string | null;
}

/**
 * The only place that turns stored locations into what other circle members may see.
 * Respects per-circle sharing pauses, active Bubbles (approximate area only) and battery privacy.
 */
export async function circleMemberViews(ctx: Ctx, db: Queryable, circleId: string, onlyUserId?: string): Promise<MemberView[]> {
  const { rows } = await db.query<Row>(
    `SELECT u.id AS user_id, u.first_name, u.last_name, u.avatar_color, m.role, m.sharing_enabled,
            (u.settings->>'shareBattery')::boolean AS share_battery,
            l.recorded_at, l.point_enc, l.battery, l.charging, l.activity, l.place_id, l.since,
            b.id AS bubble_id, b.center_enc AS bubble_center, b.radius_m AS bubble_radius, b.expires_at AS bubble_expires
     FROM circle_members m
     JOIN users u ON u.id = m.user_id AND u.deleted_at IS NULL
     LEFT JOIN latest_locations l ON l.user_id = m.user_id
     LEFT JOIN LATERAL (
       SELECT id, center_enc, radius_m, expires_at FROM bubbles
       WHERE user_id = m.user_id AND circle_id = m.circle_id AND burst_at IS NULL AND expires_at > now()
       ORDER BY created_at DESC LIMIT 1
     ) b ON true
     WHERE m.circle_id = $1 AND ($2::uuid IS NULL OR m.user_id = $2)
     ORDER BY m.joined_at`,
    [circleId, onlyUserId ?? null],
  );
  return rows.map((r) => ({
    userId: r.user_id,
    firstName: r.first_name,
    lastName: r.last_name,
    avatarColor: r.avatar_color,
    role: r.role,
    location: toLocation(ctx, r),
  }));
}

function toLocation(ctx: Ctx, r: Row): MemberLocation {
  if (!r.sharing_enabled) return { state: 'paused' };
  if (!r.point_enc || !r.recorded_at) return { state: 'unknown' };
  const battery = r.share_battery === false ? {} : { battery: r.battery, charging: r.charging };
  if (r.bubble_id && r.bubble_center && r.bubble_radius && r.bubble_expires) {
    const c = ctx.cipher.decryptJson<{ lat: number; lng: number }>(r.bubble_center, `bubble:${r.bubble_id}`);
    return {
      state: 'bubble',
      bubble: { lat: c.lat, lng: c.lng, radiusM: r.bubble_radius, expiresAt: r.bubble_expires.toISOString() },
      ...battery,
    };
  }
  const p = ctx.cipher.decryptJson<StoredPoint>(r.point_enc, `loc:${r.user_id}`);
  return {
    state: 'live',
    point: { lat: p.lat, lng: p.lng, accuracy: p.accuracy, speed: p.speed ?? null, heading: p.heading ?? null },
    recordedAt: r.recorded_at.toISOString(),
    since: r.since?.toISOString(),
    activity: r.activity,
    placeId: r.place_id,
    ...battery,
  };
}

/** Pushes a member's current view to every circle they belong to. */
export async function broadcastMember(ctx: Ctx, userId: string): Promise<void> {
  if (!ctx.io) return;
  const { rows } = await ctx.db.query<{ circle_id: string }>('SELECT circle_id FROM circle_members WHERE user_id = $1', [userId]);
  for (const { circle_id } of rows) {
    const [view] = await circleMemberViews(ctx, ctx.db, circle_id, userId);
    if (view) ctx.io.to(`circle:${circle_id}`).emit('member', { circleId: circle_id, member: view });
  }
}
