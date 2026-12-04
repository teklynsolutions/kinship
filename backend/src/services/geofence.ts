import type { Ctx } from '../context.js';
import { geofenceState, type LatLng } from '../lib/geo.js';
import { notifyUsers } from './notifier.js';

export interface PlaceGeo {
  lat: number;
  lng: number;
  address?: string | null;
}

interface PlaceRow {
  id: string;
  circle_id: string;
  name: string;
  geo_enc: string;
  radius_m: number;
  inside: boolean | null;
}

/**
 * Runs after every location upload: compares the newest point with every place in the user's
 * circles, records arrive/leave transitions, and alerts the members who asked to hear about them.
 * Returns the id of a place the user is currently inside, if any.
 */
export async function evaluateGeofences(
  ctx: Ctx,
  user: { id: string; firstName: string },
  point: LatLng & { accuracy: number },
): Promise<string | null> {
  // Readings worse than 200 m cannot reliably place someone inside a typical place.
  const { rows } = await ctx.db.query<PlaceRow>(
    `SELECT p.id, p.circle_id, p.name, p.geo_enc, p.radius_m, pp.inside
     FROM places p
     JOIN circle_members m ON m.circle_id = p.circle_id AND m.user_id = $1
     LEFT JOIN place_presence pp ON pp.place_id = p.id AND pp.user_id = $1`,
    [user.id],
  );
  let current: string | null = null;
  for (const place of rows) {
    const geo = ctx.cipher.decryptJson<PlaceGeo>(place.geo_enc, `place:${place.id}`);
    const wasInside = place.inside ?? false;
    if (point.accuracy > 200 && !wasInside) continue;
    const inside = geofenceState(point, geo, place.radius_m, wasInside);
    if (inside && !current) current = place.id;
    if (place.inside !== null && inside === wasInside) continue;

    await ctx.db.query(
      `INSERT INTO place_presence (place_id, user_id, inside) VALUES ($1, $2, $3)
       ON CONFLICT (place_id, user_id) DO UPDATE SET inside = EXCLUDED.inside, changed_at = now()`,
      [place.id, user.id, inside],
    );
    // The first ever reading only establishes a baseline; it is not an arrival.
    if (place.inside === null) continue;

    const kind = inside ? 'arrived' : 'left';
    await ctx.db.query('INSERT INTO activity_events (user_id, circle_id, kind, place_id) VALUES ($1, $2, $3, $4)', [
      user.id, place.circle_id, kind, place.id,
    ]);
    const watchers = await ctx.db.query<{ watcher_id: string }>(
      `SELECT a.watcher_id FROM place_alerts a
       JOIN circle_members m ON m.circle_id = $3 AND m.user_id = a.watcher_id
       JOIN circle_members s ON s.circle_id = $3 AND s.user_id = a.subject_id AND s.sharing_enabled
       WHERE a.place_id = $1 AND a.subject_id = $2 AND a.watcher_id <> $2 AND ${inside ? 'a.on_arrive' : 'a.on_leave'}`,
      [place.id, user.id, place.circle_id],
    );
    // Members in a Bubble only reveal an approximate area, so place alerts are held back.
    const bubble = await ctx.db.query(
      'SELECT 1 FROM bubbles WHERE user_id = $1 AND circle_id = $2 AND burst_at IS NULL AND expires_at > now()',
      [user.id, place.circle_id],
    );
    if (bubble.rowCount) continue;
    await notifyUsers(ctx, watchers.rows.map((w) => w.watcher_id), {
      kind: `place_${kind}`,
      title: place.name,
      body: `${user.firstName} ${inside ? 'arrived at' : 'left'} ${place.name}`,
      data: { circleId: place.circle_id, placeId: place.id, userId: user.id },
    });
  }
  return current;
}
