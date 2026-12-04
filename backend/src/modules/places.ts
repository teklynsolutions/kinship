import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Ctx } from '../context.js';
import { circleRoom } from '../context.js';
import { tx } from '../db/pool.js';
import { ENTITLEMENTS } from '../lib/entitlements.js';
import { notFound, paymentRequired } from '../lib/errors.js';
import { lat, lng, parse } from '../lib/validation.js';
import { authenticate } from '../plugins/auth.js';
import { requireMember } from '../services/access.js';
import type { PlaceGeo } from '../services/geofence.js';
import { circleTier } from './circles.js';

const icons = ['home', 'school', 'work', 'gym', 'store', 'heart', 'pin'] as const;
const placeBody = z.object({
  name: z.string().trim().min(1).max(40),
  icon: z.enum(icons).default('pin'),
  lat,
  lng,
  address: z.string().trim().max(200).nullable().optional(),
  radiusM: z.number().int().min(50).max(5000).default(150),
});

const alertBody = z.object({
  alerts: z
    .array(z.object({ subjectId: z.string().uuid(), onArrive: z.boolean(), onLeave: z.boolean() }))
    .max(50),
});

export function placeRoutes(app: FastifyInstance, ctx: Ctx): void {
  app.addHook('preHandler', authenticate(ctx));

  const params = z.object({ id: z.string().uuid() });
  const placeParams = z.object({ id: z.string().uuid(), placeId: z.string().uuid() });

  app.get('/v1/circles/:id/places', async (req) => {
    const { id } = parse(params, req.params);
    await requireMember(ctx.db, id, req.auth.id);
    const { rows } = await ctx.db.query<{ id: string; name: string; icon: string; geo_enc: string; radius_m: number; created_by: string | null }>(
      'SELECT id, name, icon, geo_enc, radius_m, created_by FROM places WHERE circle_id = $1 ORDER BY created_at',
      [id],
    );
    const alerts = await ctx.db.query<{ place_id: string; subject_id: string; on_arrive: boolean; on_leave: boolean }>(
      `SELECT a.place_id, a.subject_id, a.on_arrive, a.on_leave FROM place_alerts a JOIN places p ON p.id = a.place_id
       WHERE p.circle_id = $1 AND a.watcher_id = $2`,
      [id, req.auth.id],
    );
    const presence = await ctx.db.query<{ place_id: string; user_id: string }>(
      `SELECT pp.place_id, pp.user_id FROM place_presence pp JOIN places p ON p.id = pp.place_id
       JOIN circle_members m ON m.circle_id = p.circle_id AND m.user_id = pp.user_id AND m.sharing_enabled
       WHERE p.circle_id = $1 AND pp.inside
         AND NOT EXISTS (SELECT 1 FROM bubbles b WHERE b.user_id = pp.user_id AND b.circle_id = $1 AND b.burst_at IS NULL AND b.expires_at > now())`,
      [id],
    );
    return {
      places: rows.map((p) => {
        const geo = ctx.cipher.decryptJson<PlaceGeo>(p.geo_enc, `place:${p.id}`);
        return {
          id: p.id,
          name: p.name,
          icon: p.icon,
          lat: geo.lat,
          lng: geo.lng,
          address: geo.address ?? null,
          radiusM: p.radius_m,
          createdBy: p.created_by,
          membersHere: presence.rows.filter((x) => x.place_id === p.id).map((x) => x.user_id),
          myAlerts: alerts.rows
            .filter((a) => a.place_id === p.id)
            .map((a) => ({ subjectId: a.subject_id, onArrive: a.on_arrive, onLeave: a.on_leave })),
        };
      }),
    };
  });

  app.post('/v1/circles/:id/places', async (req) => {
    const { id } = parse(params, req.params);
    const body = parse(placeBody, req.body);
    await requireMember(ctx.db, id, req.auth.id);
    const count = await ctx.db.query<{ n: number }>('SELECT count(*)::int AS n FROM places WHERE circle_id = $1', [id]);
    if (count.rows[0]!.n >= 100) throw paymentRequired('More than 100 places');
    const placeId = await tx(ctx.db, async (db) => {
      const { rows } = await db.query<{ id: string }>(
        `INSERT INTO places (circle_id, name, icon, geo_enc, radius_m, created_by) VALUES ($1, $2, $3, '', $4, $5) RETURNING id`,
        [id, body.name, body.icon, body.radiusM, req.auth.id],
      );
      const pid = rows[0]!.id;
      await db.query('UPDATE places SET geo_enc = $2 WHERE id = $1', [
        pid, ctx.cipher.encryptJson({ lat: body.lat, lng: body.lng, address: body.address ?? null } satisfies PlaceGeo, `place:${pid}`),
      ]);
      return pid;
    });
    ctx.io?.to(circleRoom(id)).emit('places_updated', { circleId: id });
    return { id: placeId };
  });

  app.patch('/v1/circles/:id/places/:placeId', async (req) => {
    const { id, placeId } = parse(placeParams, req.params);
    const body = parse(placeBody.partial(), req.body);
    await requireMember(ctx.db, id, req.auth.id);
    const { rows } = await ctx.db.query<{ geo_enc: string }>('SELECT geo_enc FROM places WHERE id = $1 AND circle_id = $2', [placeId, id]);
    if (!rows[0]) throw notFound();
    const geo = ctx.cipher.decryptJson<PlaceGeo>(rows[0].geo_enc, `place:${placeId}`);
    const next: PlaceGeo = { lat: body.lat ?? geo.lat, lng: body.lng ?? geo.lng, address: body.address === undefined ? geo.address : body.address };
    await ctx.db.query(
      `UPDATE places SET name = COALESCE($3, name), icon = COALESCE($4, icon), radius_m = COALESCE($5, radius_m), geo_enc = $6
       WHERE id = $1 AND circle_id = $2`,
      [placeId, id, body.name ?? null, body.icon ?? null, body.radiusM ?? null, ctx.cipher.encryptJson(next, `place:${placeId}`)],
    );
    if (body.lat !== undefined || body.lng !== undefined || body.radiusM !== undefined) {
      await ctx.db.query('DELETE FROM place_presence WHERE place_id = $1', [placeId]);
    }
    ctx.io?.to(circleRoom(id)).emit('places_updated', { circleId: id });
    return { status: 'ok' };
  });

  app.delete('/v1/circles/:id/places/:placeId', async (req) => {
    const { id, placeId } = parse(placeParams, req.params);
    await requireMember(ctx.db, id, req.auth.id);
    const { rowCount } = await ctx.db.query('DELETE FROM places WHERE id = $1 AND circle_id = $2', [placeId, id]);
    if (!rowCount) throw notFound();
    ctx.io?.to(circleRoom(id)).emit('places_updated', { circleId: id });
    return { status: 'deleted' };
  });

  /** Replace my alert choices for one place (who I want to hear about, arrivals and/or departures). */
  app.put('/v1/circles/:id/places/:placeId/alerts', async (req) => {
    const { id, placeId } = parse(placeParams, req.params);
    const body = parse(alertBody, req.body);
    await requireMember(ctx.db, id, req.auth.id);
    const place = await ctx.db.query('SELECT 1 FROM places WHERE id = $1 AND circle_id = $2', [placeId, id]);
    if (!place.rowCount) throw notFound();
    const members = await ctx.db.query<{ user_id: string }>('SELECT user_id FROM circle_members WHERE circle_id = $1', [id]);
    const allowed = new Set(members.rows.map((m) => m.user_id));
    const wanted = body.alerts.filter((a) => allowed.has(a.subjectId) && a.subjectId !== req.auth.id && (a.onArrive || a.onLeave));

    const tier = await circleTier(ctx, id);
    const otherPlaces = await ctx.db.query<{ n: number }>(
      `SELECT count(DISTINCT a.place_id)::int AS n FROM place_alerts a JOIN places p ON p.id = a.place_id
       WHERE p.circle_id = $1 AND a.watcher_id = $2 AND a.place_id <> $3`,
      [id, req.auth.id, placeId],
    );
    if (wanted.length > 0 && otherPlaces.rows[0]!.n + 1 > ENTITLEMENTS[tier].placeAlerts) throw paymentRequired('More place alerts');

    await tx(ctx.db, async (db) => {
      await db.query('DELETE FROM place_alerts WHERE place_id = $1 AND watcher_id = $2', [placeId, req.auth.id]);
      for (const a of wanted) {
        await db.query('INSERT INTO place_alerts (place_id, watcher_id, subject_id, on_arrive, on_leave) VALUES ($1, $2, $3, $4, $5)', [
          placeId, req.auth.id, a.subjectId, a.onArrive, a.onLeave,
        ]);
      }
    });
    return { status: 'ok' };
  });
}
