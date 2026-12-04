import type { FastifyInstance } from 'fastify';
import { createHash } from 'node:crypto';
import { z } from 'zod';
import type { Ctx } from '../context.js';
import { userRoom } from '../context.js';
import { tx } from '../db/pool.js';
import { ENTITLEMENTS } from '../lib/entitlements.js';
import { badRequest, forbidden, tooMany } from '../lib/errors.js';
import { obfuscatedCenter } from '../lib/geo.js';
import { lat, lng, parse } from '../lib/validation.js';
import { authenticate } from '../plugins/auth.js';
import { requireMember } from '../services/access.js';
import { evaluateGeofences } from '../services/geofence.js';
import { broadcastMember, type StoredPoint } from '../services/locationView.js';
import { notifyUsers } from '../services/notifier.js';
import { circleTier } from './circles.js';

const pointSchema = z.object({
  lat,
  lng,
  accuracy: z.number().min(0).max(10_000),
  speed: z.number().min(0).max(150).nullable().optional(),
  heading: z.number().min(0).max(360).nullable().optional(),
  altitude: z.number().min(-500).max(10_000).nullable().optional(),
  recordedAt: z.string().datetime(),
  battery: z.number().int().min(0).max(100).nullable().optional(),
  charging: z.boolean().nullable().optional(),
  activity: z.enum(['still', 'walking', 'running', 'cycling', 'driving', 'unknown']).nullable().optional(),
});

const BUBBLE_HOURS = [1, 2, 3, 4, 5, 6] as const;

export function locationRoutes(app: FastifyInstance, ctx: Ctx): void {
  app.addHook('preHandler', authenticate(ctx));

  /**
   * Devices upload batches (buffered while offline). Points older than 7 days or more than
   * 2 minutes in the future are rejected; the newest becomes the member's current location.
   */
  app.post('/v1/locations', { config: { rateLimit: { max: 120, timeWindow: '1 minute' } } }, async (req) => {
    const body = parse(z.object({ points: z.array(pointSchema).min(1).max(100) }), req.body);
    const now = Date.now();
    const points = body.points
      .filter((p) => {
        const t = Date.parse(p.recordedAt);
        return t <= now + 120_000 && t >= now - 7 * 86_400_000;
      })
      .sort((a, b) => Date.parse(a.recordedAt) - Date.parse(b.recordedAt));
    if (points.length === 0) throw badRequest('No usable points');

    const userId = req.auth.id;
    const context = `loc:${userId}`;
    const encode = (p: z.infer<typeof pointSchema>) =>
      ctx.cipher.encryptJson(
        { lat: p.lat, lng: p.lng, accuracy: p.accuracy, speed: p.speed ?? null, heading: p.heading ?? null, altitude: p.altitude ?? null } satisfies StoredPoint,
        context,
      );

    const newest = points[points.length - 1]!;
    const me = await ctx.db.query<{ first_name: string }>('SELECT first_name FROM users WHERE id = $1', [userId]);
    const placeId = await evaluateGeofences(ctx, { id: userId, firstName: me.rows[0]!.first_name }, newest);

    await tx(ctx.db, async (db) => {
      await db.query(
        `INSERT INTO locations (user_id, recorded_at, point_enc, battery, charging, activity)
         SELECT $1, t.recorded_at, t.point_enc, t.battery, t.charging, t.activity
         FROM unnest($2::timestamptz[], $3::text[], $4::smallint[], $5::boolean[], $6::text[])
           AS t(recorded_at, point_enc, battery, charging, activity)`,
        [
          userId,
          points.map((p) => p.recordedAt),
          points.map(encode),
          points.map((p) => p.battery ?? null),
          points.map((p) => p.charging ?? null),
          points.map((p) => p.activity ?? null),
        ],
      );
      await db.query(
        `INSERT INTO latest_locations (user_id, recorded_at, point_enc, battery, charging, activity, place_id, since)
         VALUES ($1, $2, $3, $4, $5, $6, $7, now())
         ON CONFLICT (user_id) DO UPDATE SET
           since = CASE WHEN latest_locations.place_id IS NOT DISTINCT FROM EXCLUDED.place_id THEN latest_locations.since ELSE now() END,
           recorded_at = EXCLUDED.recorded_at, point_enc = EXCLUDED.point_enc, battery = EXCLUDED.battery,
           charging = EXCLUDED.charging, activity = EXCLUDED.activity, place_id = EXCLUDED.place_id
         WHERE latest_locations.recorded_at <= EXCLUDED.recorded_at`,
        [userId, newest.recordedAt, encode(newest), newest.battery ?? null, newest.charging ?? null, newest.activity ?? null, placeId],
      );
    });

    await maybeLowBatteryAlert(ctx, userId, me.rows[0]!.first_name, newest.battery ?? null, newest.charging ?? null);
    await broadcastMember(ctx, userId);
    return { accepted: points.length };
  });

  /** Location history and the arrive/leave timeline for one member, limited by the circle's plan. */
  app.get('/v1/circles/:id/members/:userId/history', async (req) => {
    const { id, userId } = parse(z.object({ id: z.string().uuid(), userId: z.string().uuid() }), req.params);
    const q = parse(z.object({ from: z.string().datetime(), to: z.string().datetime() }), req.query);
    await requireMember(ctx.db, id, req.auth.id);
    const sharing = await ctx.db.query<{ sharing_enabled: boolean }>(
      'SELECT sharing_enabled FROM circle_members WHERE circle_id = $1 AND user_id = $2',
      [id, userId],
    );
    if (!sharing.rows[0]) throw forbidden();
    if (!sharing.rows[0].sharing_enabled && userId !== req.auth.id) return { points: [], events: [], limitedTo: null, paused: true };

    const tier = await circleTier(ctx, id);
    const earliest = new Date(Date.now() - ENTITLEMENTS[tier].historyDays * 86_400_000);
    const from = new Date(Math.max(Date.parse(q.from), earliest.getTime()));
    const to = new Date(q.to);

    // History is withheld for periods when the member was in a Bubble with this circle.
    const bubbles = await ctx.db.query<{ created_at: Date; ended: Date }>(
      `SELECT created_at, LEAST(COALESCE(burst_at, expires_at), expires_at) AS ended FROM bubbles
       WHERE user_id = $1 AND circle_id = $2 AND created_at < $4 AND COALESCE(burst_at, expires_at) > $3`,
      [userId, id, from, to],
    );
    const hidden = userId === req.auth.id ? [] : bubbles.rows;

    const [points, events] = await Promise.all([
      ctx.db.query<{ recorded_at: Date; point_enc: string; battery: number | null; activity: string | null }>(
        `SELECT recorded_at, point_enc, battery, activity FROM locations
         WHERE user_id = $1 AND recorded_at BETWEEN $2 AND $3 ORDER BY recorded_at LIMIT 5000`,
        [userId, from, to],
      ),
      ctx.db.query<{ kind: string; place_id: string | null; place_name: string | null; created_at: Date }>(
        `SELECT e.kind, e.place_id, p.name AS place_name, e.created_at FROM activity_events e
         LEFT JOIN places p ON p.id = e.place_id
         WHERE e.user_id = $1 AND e.circle_id = $2 AND e.created_at BETWEEN $3 AND $4 ORDER BY e.created_at`,
        [userId, id, from, to],
      ),
    ]);
    const visible = (t: Date) => !hidden.some((b) => t >= b.created_at && t <= b.ended);
    return {
      limitedTo: earliest.toISOString(),
      points: points.rows
        .filter((p) => visible(p.recorded_at))
        .map((p) => {
          const d = ctx.cipher.decryptJson<StoredPoint>(p.point_enc, `loc:${userId}`);
          return { lat: d.lat, lng: d.lng, accuracy: d.accuracy, speed: d.speed ?? null, at: p.recorded_at, battery: p.battery, activity: p.activity };
        }),
      events: events.rows
        .filter((e) => visible(e.created_at))
        .map((e) => ({ kind: e.kind, placeId: e.place_id, placeName: e.place_name, at: e.created_at })),
    };
  });

  /** Ask a member's phone to send a fresh fix now (silent push + socket nudge). */
  app.post('/v1/circles/:id/members/:userId/refresh', async (req) => {
    const { id, userId } = parse(z.object({ id: z.string().uuid(), userId: z.string().uuid() }), req.params);
    await requireMember(ctx.db, id, req.auth.id);
    await requireMember(ctx.db, id, userId);
    const key = `refresh-req:${userId}`;
    if (!(await ctx.redis.set(key, '1', 'EX', 30, 'NX'))) throw tooMany('A refresh was just requested. Give it a moment.');
    ctx.io?.to(userRoom(userId)).emit('location_request', { by: req.auth.id });
    const tokens = await ctx.db.query<{ push_token: string }>(
      `SELECT push_token FROM sessions WHERE user_id = $1 AND revoked_at IS NULL AND push_token IS NOT NULL`,
      [userId],
    );
    await ctx.push.send(tokens.rows.map((r) => r.push_token), { title: '', body: '', data: { type: 'location_request' } }).catch(() => []);
    return { status: 'requested' };
  });

  // ------------------------------------------------------------------ Bubbles
  app.post('/v1/circles/:id/bubble', async (req) => {
    const { id } = parse(z.object({ id: z.string().uuid() }), req.params);
    const body = parse(
      z.object({ radiusM: z.number().int().min(500).max(40_000), hours: z.number().int().refine((h) => (BUBBLE_HOURS as readonly number[]).includes(h)) }),
      req.body,
    );
    await requireMember(ctx.db, id, req.auth.id);
    const latest = await ctx.db.query<{ point_enc: string }>('SELECT point_enc FROM latest_locations WHERE user_id = $1', [req.auth.id]);
    if (!latest.rows[0]) throw badRequest('We need your location before you can start a Bubble.');
    const p = ctx.cipher.decryptJson<StoredPoint>(latest.rows[0].point_enc, `loc:${req.auth.id}`);
    const seed = createHash('sha256').update(`${req.auth.id}:${id}:${Date.now()}`).digest().readUInt32BE(0);
    const center = obfuscatedCenter(p, body.radiusM, seed);
    await tx(ctx.db, async (db) => {
      await db.query(`UPDATE bubbles SET burst_at = now(), burst_reason = 'replaced' WHERE user_id = $1 AND circle_id = $2 AND burst_at IS NULL`, [req.auth.id, id]);
      const { rows } = await db.query<{ id: string }>(
        `INSERT INTO bubbles (user_id, circle_id, center_enc, radius_m, expires_at) VALUES ($1, $2, '', $3, now() + make_interval(hours => $4)) RETURNING id`,
        [req.auth.id, id, body.radiusM, body.hours],
      );
      const bubbleId = rows[0]!.id;
      await db.query('UPDATE bubbles SET center_enc = $2 WHERE id = $1', [bubbleId, ctx.cipher.encryptJson(center, `bubble:${bubbleId}`)]);
    });
    await broadcastMember(ctx, req.auth.id);
    return { status: 'bubble_on' };
  });

  app.delete('/v1/circles/:id/bubble', async (req) => {
    const { id } = parse(z.object({ id: z.string().uuid() }), req.params);
    await requireMember(ctx.db, id, req.auth.id);
    await ctx.db.query(`UPDATE bubbles SET burst_at = now(), burst_reason = 'user' WHERE user_id = $1 AND circle_id = $2 AND burst_at IS NULL`, [req.auth.id, id]);
    await broadcastMember(ctx, req.auth.id);
    return { status: 'bubble_off' };
  });

  // ------------------------------------------------------------------ Check-in ("I'm here")
  app.post('/v1/circles/:id/checkin', { config: { rateLimit: { max: 10, timeWindow: '10 minutes' } } }, async (req) => {
    const { id } = parse(z.object({ id: z.string().uuid() }), req.params);
    const body = parse(
      z.object({ lat, lng, accuracy: z.number().min(0).max(10_000), placeName: z.string().trim().max(80).optional(), message: z.string().trim().max(200).optional() }),
      req.body,
    );
    await requireMember(ctx.db, id, req.auth.id);
    await ctx.db.query(
      `INSERT INTO activity_events (user_id, circle_id, kind, payload_enc) VALUES ($1, $2, 'checkin', $3)`,
      [req.auth.id, id, ctx.cipher.encryptJson(body, `activity:${req.auth.id}`)],
    );
    const me = await ctx.db.query<{ first_name: string }>('SELECT first_name FROM users WHERE id = $1', [req.auth.id]);
    const others = await ctx.db.query<{ user_id: string }>('SELECT user_id FROM circle_members WHERE circle_id = $1 AND user_id <> $2', [id, req.auth.id]);
    await notifyUsers(ctx, others.rows.map((r) => r.user_id), {
      kind: 'checkin',
      title: `${me.rows[0]!.first_name} checked in`,
      body: [body.placeName, body.message].filter(Boolean).join(' · ') || 'Tap to see where',
      data: { circleId: id, userId: req.auth.id, lat: String(body.lat), lng: String(body.lng) },
    });
    return { status: 'checked_in' };
  });
}

async function maybeLowBatteryAlert(ctx: Ctx, userId: string, firstName: string, battery: number | null, charging: boolean | null) {
  if (battery === null || charging) return;
  if (battery > 10) {
    if (battery > 20) await ctx.redis.del(`low-battery:${userId}`);
    return;
  }
  if (!(await ctx.redis.set(`low-battery:${userId}`, '1', 'EX', 6 * 3600, 'NX'))) return;
  const { rows } = await ctx.db.query<{ user_id: string }>(
    `SELECT DISTINCT o.user_id FROM circle_members me JOIN circle_members o ON o.circle_id = me.circle_id
     WHERE me.user_id = $1 AND me.sharing_enabled AND o.user_id <> $1`,
    [userId],
  );
  await notifyUsers(ctx, rows.map((r) => r.user_id), {
    kind: 'low_battery',
    title: 'Low battery',
    body: `${firstName}'s phone is at ${battery}%`,
    data: { userId },
  });
}
