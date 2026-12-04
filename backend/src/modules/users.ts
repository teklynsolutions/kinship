import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Ctx } from '../context.js';
import { tx } from '../db/pool.js';
import { ENTITLEMENTS, effectiveTier, type Tier } from '../lib/entitlements.js';
import { badRequest, notFound, unauthorized } from '../lib/errors.js';
import { hashPassword, passwordProblem, verifyPassword } from '../lib/password.js';
import { hexColor, name, parse, phone } from '../lib/validation.js';
import { authenticate, markRevoked } from '../plugins/auth.js';
import { audit } from '../services/audit.js';
import { consumeOtp, issueOtp } from '../services/otp.js';

const settingsSchema = z
  .object({
    mutedKinds: z.array(z.string().max(40)).max(30).optional(),
    driveDetection: z.boolean().optional(),
    units: z.enum(['metric', 'imperial']).optional(),
    appLock: z.boolean().optional(),
    sosCountdownSeconds: z.number().int().min(3).max(30).optional(),
    shareBattery: z.boolean().optional(),
  })
  .strict();

export function userRoutes(app: FastifyInstance, ctx: Ctx): void {
  app.addHook('preHandler', authenticate(ctx));

  app.get('/v1/me', async (req) => {
    const { rows } = await ctx.db.query<{
      id: string; email: string; first_name: string; last_name: string; avatar_color: string; tier: Tier;
      tier_expires_at: Date | null; phone_enc: string | null; phone_verified_at: Date | null; settings: unknown; sos_pin_hash: string | null; created_at: Date;
    }>('SELECT * FROM users WHERE id = $1 AND deleted_at IS NULL', [req.auth.id]);
    const u = rows[0];
    if (!u) throw unauthorized();
    const tier = effectiveTier(u.tier, u.tier_expires_at);
    return {
      id: u.id,
      email: u.email,
      firstName: u.first_name,
      lastName: u.last_name,
      avatarColor: u.avatar_color,
      phone: u.phone_enc ? ctx.cipher.decrypt(u.phone_enc, `user-phone:${u.id}`) : null,
      phoneVerified: Boolean(u.phone_verified_at),
      tier,
      tierExpiresAt: u.tier_expires_at,
      entitlements: ENTITLEMENTS[tier],
      settings: u.settings,
      hasSosPin: Boolean(u.sos_pin_hash),
      createdAt: u.created_at,
    };
  });

  app.patch('/v1/me', async (req) => {
    const body = parse(
      z.object({ firstName: name.optional(), lastName: z.string().trim().max(50).optional(), avatarColor: hexColor.optional(), settings: settingsSchema.optional() }),
      req.body,
    );
    await ctx.db.query(
      `UPDATE users SET first_name = COALESCE($2, first_name), last_name = COALESCE($3, last_name),
         avatar_color = COALESCE($4, avatar_color), settings = settings || COALESCE($5, '{}'::jsonb), updated_at = now()
       WHERE id = $1`,
      [req.auth.id, body.firstName ?? null, body.lastName ?? null, body.avatarColor ?? null, body.settings ?? null],
    );
    return { status: 'ok' };
  });

  app.post('/v1/me/password', { config: { rateLimit: { max: 5, timeWindow: '1 minute' } } }, async (req) => {
    const body = parse(z.object({ currentPassword: z.string().max(128), newPassword: z.string() }), req.body);
    const { rows } = await ctx.db.query<{ email: string; password_hash: string }>('SELECT email, password_hash FROM users WHERE id = $1', [req.auth.id]);
    const u = rows[0]!;
    if (!(await verifyPassword(u.password_hash, body.currentPassword))) throw badRequest('Your current password is not right.');
    const problem = passwordProblem(body.newPassword, u.email);
    if (problem) throw badRequest(problem);
    await tx(ctx.db, async (db) => {
      await db.query('UPDATE users SET password_hash = $2 WHERE id = $1', [req.auth.id, await hashPassword(body.newPassword)]);
      // Sign out everywhere else.
      const others = await db.query<{ id: string }>(
        `UPDATE sessions SET revoked_at = now(), revoke_reason = 'password_changed' WHERE user_id = $1 AND id <> $2 AND revoked_at IS NULL RETURNING id`,
        [req.auth.id, req.auth.sessionId],
      );
      await markRevoked(ctx, others.rows.map((r) => r.id));
      await audit(db, req.auth.id, 'user.password_changed', req.ip);
    });
    return { status: 'ok' };
  });

  // Phone verification (needed to receive SOS texts and for account recovery).
  app.post('/v1/me/phone', { config: { rateLimit: { max: 5, timeWindow: '1 minute' } } }, async (req) => {
    const body = parse(z.object({ phone }), req.body);
    const code = await issueOtp(ctx, body.phone, 'verify_phone', req.auth.id);
    await ctx.sms.send(body.phone, `Your Kinship code is ${code}`);
    return { status: 'code_sent' };
  });

  app.post('/v1/me/phone/verify', { config: { rateLimit: { max: 10, timeWindow: '1 minute' } } }, async (req) => {
    const body = parse(z.object({ phone, code: z.string().regex(/^\d{6}$/) }), req.body);
    if (!(await consumeOtp(ctx, body.phone, 'verify_phone', body.code))) throw badRequest('That code is not right or has expired.');
    const phoneHash = ctx.hasher.hash(body.phone, 'phone');
    await ctx.db.query('UPDATE users SET phone_hash = NULL, phone_enc = NULL, phone_verified_at = NULL WHERE phone_hash = $1 AND id <> $2', [phoneHash, req.auth.id]);
    await ctx.db.query('UPDATE users SET phone_enc = $2, phone_hash = $3, phone_verified_at = now() WHERE id = $1', [
      req.auth.id, ctx.cipher.encrypt(body.phone, `user-phone:${req.auth.id}`), phoneHash,
    ]);
    return { status: 'verified' };
  });

  // PIN that must be entered to cancel an SOS, so someone else cannot silently cancel it.
  app.put('/v1/me/sos-pin', async (req) => {
    const body = parse(z.object({ pin: z.string().regex(/^\d{4}$/), password: z.string().max(128) }), req.body);
    const { rows } = await ctx.db.query<{ password_hash: string }>('SELECT password_hash FROM users WHERE id = $1', [req.auth.id]);
    if (!(await verifyPassword(rows[0]!.password_hash, body.password))) throw badRequest('Your password is not right.');
    await ctx.db.query('UPDATE users SET sos_pin_hash = $2 WHERE id = $1', [req.auth.id, await hashPassword(body.pin)]);
    return { status: 'ok' };
  });

  // GDPR / CCPA: export everything we hold about the user, decrypted for them only.
  app.get('/v1/me/export', { config: { rateLimit: { max: 2, timeWindow: '1 hour' } } }, async (req) => {
    const id = req.auth.id;
    const [user, circles, places, locations, messages, contacts, events] = await Promise.all([
      ctx.db.query('SELECT id, email, first_name, last_name, tier, created_at, settings FROM users WHERE id = $1', [id]),
      ctx.db.query('SELECT c.id, c.name, m.role, m.joined_at FROM circle_members m JOIN circles c ON c.id = m.circle_id WHERE m.user_id = $1', [id]),
      ctx.db.query<{ id: string; name: string; geo_enc: string; radius_m: number }>('SELECT id, name, geo_enc, radius_m FROM places WHERE created_by = $1', [id]),
      ctx.db.query<{ recorded_at: Date; point_enc: string; battery: number | null }>(
        'SELECT recorded_at, point_enc, battery FROM locations WHERE user_id = $1 ORDER BY recorded_at DESC LIMIT 20000',
        [id],
      ),
      ctx.db.query<{ id: string; thread_id: string; body_enc: string; created_at: Date }>(
        'SELECT id, thread_id, body_enc, created_at FROM messages WHERE sender_id = $1 ORDER BY created_at DESC LIMIT 20000',
        [id],
      ),
      ctx.db.query<{ name: string; phone_enc: string | null; email_enc: string | null }>('SELECT name, phone_enc, email_enc FROM emergency_contacts WHERE user_id = $1', [id]),
      ctx.db.query('SELECT kind, place_id, created_at FROM activity_events WHERE user_id = $1 ORDER BY created_at DESC LIMIT 5000', [id]),
    ]);
    await audit(ctx.db, id, 'user.export', req.ip);
    return {
      exportedAt: new Date().toISOString(),
      user: user.rows[0],
      circles: circles.rows,
      places: places.rows.map((p) => ({ id: p.id, name: p.name, radiusM: p.radius_m, ...ctx.cipher.decryptJson<object>(p.geo_enc, `place:${p.id}`) })),
      locations: locations.rows.map((l) => ({ at: l.recorded_at, battery: l.battery, ...ctx.cipher.decryptJson<object>(l.point_enc, `loc:${id}`) })),
      messages: messages.rows.map((m) => ({ id: m.id, threadId: m.thread_id, at: m.created_at, body: ctx.cipher.decrypt(m.body_enc, `msg:${m.thread_id}`) })),
      emergencyContacts: contacts.rows.map((c) => ({
        name: c.name,
        phone: c.phone_enc ? ctx.cipher.decrypt(c.phone_enc, `ec:${id}`) : null,
        email: c.email_enc ? ctx.cipher.decrypt(c.email_enc, `ec:${id}`) : null,
      })),
      activity: events.rows,
    };
  });

  // Account deletion: wipes personal data immediately; the row is tombstoned so the email can be reused.
  app.delete('/v1/me', { config: { rateLimit: { max: 3, timeWindow: '1 hour' } } }, async (req) => {
    const body = parse(z.object({ password: z.string().max(128) }), req.body);
    const { rows } = await ctx.db.query<{ password_hash: string }>('SELECT password_hash FROM users WHERE id = $1', [req.auth.id]);
    if (!rows[0] || !(await verifyPassword(rows[0].password_hash, body.password))) throw badRequest('Your password is not right.');
    await tx(ctx.db, async (db) => {
      const id = req.auth.id;
      const sessions = await db.query<{ id: string }>('SELECT id FROM sessions WHERE user_id = $1 AND revoked_at IS NULL', [id]);
      // Hand admin rights on to the longest-standing member in circles where the user is the only admin.
      await db.query(
        `UPDATE circle_members cm SET role = 'admin' FROM (
           SELECT DISTINCT ON (m.circle_id) m.circle_id, m.user_id FROM circle_members m
           WHERE m.circle_id IN (SELECT circle_id FROM circle_members WHERE user_id = $1 AND role = 'admin')
             AND m.user_id <> $1
             AND NOT EXISTS (SELECT 1 FROM circle_members a WHERE a.circle_id = m.circle_id AND a.role = 'admin' AND a.user_id <> $1)
           ORDER BY m.circle_id, m.joined_at) heir
         WHERE cm.circle_id = heir.circle_id AND cm.user_id = heir.user_id`,
        [id],
      );
      for (const table of ['locations', 'latest_locations', 'bubbles', 'place_presence', 'place_alerts', 'activity_events', 'emergency_contacts', 'sos_events', 'notifications', 'otp_codes', 'circle_members', 'thread_members', 'sessions']) {
        const col = table === 'place_alerts' ? 'watcher_id' : 'user_id';
        await db.query(`DELETE FROM ${table} WHERE ${col} = $1`, [id]);
      }
      await db.query('DELETE FROM place_alerts WHERE subject_id = $1', [id]);
      await db.query('DELETE FROM messages WHERE sender_id = $1', [id]);
      await db.query('DELETE FROM circles c WHERE NOT EXISTS (SELECT 1 FROM circle_members m WHERE m.circle_id = c.id)');
      await db.query(
        `UPDATE users SET email = 'deleted+' || id || '@invalid', first_name = 'Deleted', last_name = '', password_hash = '!',
           phone_enc = NULL, phone_hash = NULL, sos_pin_hash = NULL, settings = '{}'::jsonb, deleted_at = now() WHERE id = $1`,
        [id],
      );
      await markRevoked(ctx, sessions.rows.map((r) => r.id));
      await audit(db, id, 'user.deleted', req.ip);
    });
    return { status: 'deleted' };
  });

  app.get('/v1/notifications', async (req) => {
    const q = parse(z.object({ before: z.string().datetime().optional() }), req.query);
    const { rows } = await ctx.db.query(
      `SELECT id, kind, title, body, data, read_at AS "readAt", created_at AS "createdAt" FROM notifications
       WHERE user_id = $1 AND ($2::timestamptz IS NULL OR created_at < $2) ORDER BY created_at DESC LIMIT 50`,
      [req.auth.id, q.before ?? null],
    );
    return { notifications: rows };
  });

  app.post('/v1/notifications/read', async (req) => {
    const body = parse(z.object({ ids: z.array(z.string().uuid()).max(200).optional() }), req.body ?? {});
    await ctx.db.query(
      `UPDATE notifications SET read_at = now() WHERE user_id = $1 AND read_at IS NULL AND ($2::uuid[] IS NULL OR id = ANY($2))`,
      [req.auth.id, body.ids ?? null],
    );
    return { status: 'ok' };
  });

  app.get('/v1/me/emergency-contacts', async (req) => {
    const { rows } = await ctx.db.query<{ id: string; name: string; phone_enc: string | null; email_enc: string | null }>(
      'SELECT id, name, phone_enc, email_enc FROM emergency_contacts WHERE user_id = $1 ORDER BY created_at',
      [req.auth.id],
    );
    return {
      contacts: rows.map((c) => ({
        id: c.id,
        name: c.name,
        phone: c.phone_enc ? ctx.cipher.decrypt(c.phone_enc, `ec:${req.auth.id}`) : null,
        email: c.email_enc ? ctx.cipher.decrypt(c.email_enc, `ec:${req.auth.id}`) : null,
      })),
    };
  });

  app.post('/v1/me/emergency-contacts', async (req) => {
    const body = parse(
      z.object({ name: z.string().trim().min(1).max(60), phone: phone.optional(), email: z.string().email().max(254).optional() })
        .refine((v) => v.phone || v.email, 'Add a phone number or an email'),
      req.body,
    );
    const count = await ctx.db.query('SELECT 1 FROM emergency_contacts WHERE user_id = $1', [req.auth.id]);
    if ((count.rowCount ?? 0) >= 10) throw badRequest('You can have up to 10 emergency contacts.');
    const ctxKey = `ec:${req.auth.id}`;
    const { rows } = await ctx.db.query<{ id: string }>(
      'INSERT INTO emergency_contacts (user_id, name, phone_enc, email_enc) VALUES ($1, $2, $3, $4) RETURNING id',
      [req.auth.id, body.name, body.phone ? ctx.cipher.encrypt(body.phone, ctxKey) : null, body.email ? ctx.cipher.encrypt(body.email, ctxKey) : null],
    );
    return { id: rows[0]!.id };
  });

  app.delete('/v1/me/emergency-contacts/:id', async (req) => {
    const { id } = parse(z.object({ id: z.string().uuid() }), req.params);
    const { rowCount } = await ctx.db.query('DELETE FROM emergency_contacts WHERE id = $1 AND user_id = $2', [id, req.auth.id]);
    if (!rowCount) throw notFound();
    return { status: 'deleted' };
  });
}
