import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Ctx } from '../context.js';
import { badRequest, notFound } from '../lib/errors.js';
import { verifyPassword } from '../lib/password.js';
import { lat, lng, parse } from '../lib/validation.js';
import { authenticate } from '../plugins/auth.js';
import { audit } from '../services/audit.js';
import { broadcastMember } from '../services/locationView.js';
import { notifyUsers } from '../services/notifier.js';

/**
 * SOS / Help alert. Alerts every circle the user belongs to, texts their emergency contacts with a
 * map link, bursts any Bubble so circles see the exact location, and keeps everyone updated until
 * the user cancels with their PIN.
 */
export function sosRoutes(app: FastifyInstance, ctx: Ctx): void {
  app.addHook('preHandler', authenticate(ctx));

  app.post('/v1/sos', { config: { rateLimit: { max: 5, timeWindow: '10 minutes' } } }, async (req) => {
    const body = parse(
      z.object({ lat: lat.optional(), lng: lng.optional(), accuracy: z.number().min(0).max(10_000).optional(), trigger: z.enum(['manual', 'crash']).default('manual') }),
      req.body ?? {},
    );
    const userId = req.auth.id;
    const active = await ctx.db.query<{ id: string }>(`SELECT id FROM sos_events WHERE user_id = $1 AND status = 'active'`, [userId]);
    if (active.rows[0]) return { id: active.rows[0].id, status: 'active' };

    const point = body.lat !== undefined && body.lng !== undefined ? { lat: body.lat, lng: body.lng, accuracy: body.accuracy ?? 50 } : null;
    const { rows } = await ctx.db.query<{ id: string }>(
      `INSERT INTO sos_events (user_id, status, trigger, point_enc) VALUES ($1, 'active', $2, $3) RETURNING id`,
      [userId, body.trigger, point ? ctx.cipher.encryptJson(point, `sos:${userId}`) : null],
    );
    const sosId = rows[0]!.id;

    // Safety beats privacy here: burst bubbles and resume sharing so circles can find the user.
    await ctx.db.query(`UPDATE bubbles SET burst_at = now(), burst_reason = $2 WHERE user_id = $1 AND burst_at IS NULL`, [userId, body.trigger]);
    await ctx.db.query('UPDATE circle_members SET sharing_enabled = true WHERE user_id = $1', [userId]);
    const circles = await ctx.db.query<{ circle_id: string }>('SELECT circle_id FROM circle_members WHERE user_id = $1', [userId]);
    for (const c of circles.rows) {
      await ctx.db.query(`INSERT INTO activity_events (user_id, circle_id, kind) VALUES ($1, $2, 'sos')`, [userId, c.circle_id]);
    }
    await broadcastMember(ctx, userId);

    const me = (await ctx.db.query<{ first_name: string; last_name: string }>('SELECT first_name, last_name FROM users WHERE id = $1', [userId])).rows[0]!;
    const who = `${me.first_name} ${me.last_name}`.trim();
    const members = await ctx.db.query<{ user_id: string }>(
      `SELECT DISTINCT o.user_id FROM circle_members me JOIN circle_members o ON o.circle_id = me.circle_id WHERE me.user_id = $1 AND o.user_id <> $1`,
      [userId],
    );
    await notifyUsers(ctx, members.rows.map((r) => r.user_id), {
      kind: 'sos',
      title: body.trigger === 'crash' ? `Possible crash: ${who}` : `${who} needs help`,
      body: 'Open Kinship to see their live location.',
      data: { sosId, userId },
      critical: true,
    });

    const contacts = await ctx.db.query<{ phone_enc: string | null; email_enc: string | null }>(
      'SELECT phone_enc, email_enc FROM emergency_contacts WHERE user_id = $1',
      [userId],
    );
    const link = point ? `https://maps.google.com/?q=${point.lat.toFixed(5)},${point.lng.toFixed(5)}` : 'location unavailable';
    const text = `${body.trigger === 'crash' ? 'Kinship detected a possible car crash for' : 'Emergency alert from'} ${who}. Last known location: ${link}. If you cannot reach them, call local emergency services.`;
    await Promise.all(
      contacts.rows.map(async (c) => {
        if (c.phone_enc) await ctx.sms.send(ctx.cipher.decrypt(c.phone_enc, `ec:${userId}`), text).catch(() => {});
        if (c.email_enc) await ctx.mailer.send(ctx.cipher.decrypt(c.email_enc, `ec:${userId}`), `Emergency alert from ${who}`, text).catch(() => {});
      }),
    );
    await audit(ctx.db, userId, 'sos.triggered', req.ip, { sos: sosId, trigger: body.trigger, contacts: contacts.rowCount });
    return { id: sosId, status: 'active', contactsAlerted: contacts.rowCount };
  });

  app.post('/v1/sos/:id/cancel', { config: { rateLimit: { max: 10, timeWindow: '10 minutes' } } }, async (req) => {
    const { id } = parse(z.object({ id: z.string().uuid() }), req.params);
    const body = parse(z.object({ pin: z.string().regex(/^\d{4}$/).optional(), safe: z.boolean().default(true) }), req.body ?? {});
    const user = await ctx.db.query<{ sos_pin_hash: string | null; first_name: string }>('SELECT sos_pin_hash, first_name FROM users WHERE id = $1', [req.auth.id]);
    const pinHash = user.rows[0]!.sos_pin_hash;
    if (pinHash && (!body.pin || !(await verifyPassword(pinHash, body.pin)))) throw badRequest('That PIN is not right.');
    const { rowCount } = await ctx.db.query(
      `UPDATE sos_events SET status = $3, ended_at = now() WHERE id = $1 AND user_id = $2 AND status = 'active'`,
      [id, req.auth.id, body.safe ? 'resolved' : 'cancelled'],
    );
    if (!rowCount) throw notFound();
    const members = await ctx.db.query<{ user_id: string }>(
      `SELECT DISTINCT o.user_id FROM circle_members me JOIN circle_members o ON o.circle_id = me.circle_id WHERE me.user_id = $1 AND o.user_id <> $1`,
      [req.auth.id],
    );
    await notifyUsers(ctx, members.rows.map((r) => r.user_id), {
      kind: 'sos_cancelled',
      title: `${user.rows[0]!.first_name} is safe`,
      body: 'The help alert was cancelled.',
      data: { sosId: id, userId: req.auth.id },
      critical: true,
    });
    await audit(ctx.db, req.auth.id, 'sos.cancelled', req.ip, { sos: id });
    return { status: 'cancelled' };
  });

  app.get('/v1/sos/active', async (req) => {
    const { rows } = await ctx.db.query<{ id: string; user_id: string; first_name: string; trigger: string; created_at: Date }>(
      `SELECT s.id, s.user_id, u.first_name, s.trigger, s.created_at FROM sos_events s JOIN users u ON u.id = s.user_id
       WHERE s.status = 'active' AND s.created_at > now() - interval '24 hours' AND (s.user_id = $1 OR s.user_id IN (
         SELECT o.user_id FROM circle_members me JOIN circle_members o ON o.circle_id = me.circle_id WHERE me.user_id = $1))`,
      [req.auth.id],
    );
    return { alerts: rows.map((r) => ({ id: r.id, userId: r.user_id, firstName: r.first_name, trigger: r.trigger, createdAt: r.created_at, mine: r.user_id === req.auth.id })) };
  });
}
