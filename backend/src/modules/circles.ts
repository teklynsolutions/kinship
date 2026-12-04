import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Ctx } from '../context.js';
import { circleRoom } from '../context.js';
import { tx } from '../db/pool.js';
import { inviteCode } from '../lib/crypto.js';
import { ENTITLEMENTS, bestTier, type Tier } from '../lib/entitlements.js';
import { badRequest, conflict, forbidden, notFound, tooMany } from '../lib/errors.js';
import { parse } from '../lib/validation.js';
import { authenticate } from '../plugins/auth.js';
import { requireAdmin, requireMember } from '../services/access.js';
import { audit } from '../services/audit.js';
import { broadcastMember, circleMemberViews } from '../services/locationView.js';
import { notifyUsers } from '../services/notifier.js';

const INVITE_TTL_DAYS = 3;
const circleName = z.string().trim().min(1).max(40);
const idParam = z.object({ id: z.string().uuid() });

/** Circle-level benefits (size, history, alerts) follow the best membership held by an admin. */
export async function circleTier(ctx: Ctx, circleId: string): Promise<Tier> {
  const { rows } = await ctx.db.query<{ tier: Tier }>(
    `SELECT CASE WHEN u.tier_expires_at IS NOT NULL AND u.tier_expires_at < now() THEN 'free' ELSE u.tier END AS tier
     FROM circle_members m JOIN users u ON u.id = m.user_id WHERE m.circle_id = $1 AND m.role = 'admin'`,
    [circleId],
  );
  return bestTier(rows.map((r) => r.tier));
}

export function circleRoutes(app: FastifyInstance, ctx: Ctx): void {
  app.addHook('preHandler', authenticate(ctx));

  async function createInvite(db: typeof ctx.db | import('pg').PoolClient, circleId: string, userId: string) {
    const code = inviteCode(6);
    await db.query(`UPDATE circle_invites SET revoked_at = now() WHERE circle_id = $1 AND revoked_at IS NULL`, [circleId]);
    const { rows } = await db.query<{ expires_at: Date }>(
      `INSERT INTO circle_invites (circle_id, code_hash, code_enc, created_by, expires_at)
       VALUES ($1, $2, $3, $4, now() + make_interval(days => $5)) RETURNING expires_at`,
      [circleId, ctx.hasher.hash(code, 'invite'), ctx.cipher.encrypt(code, `invite:${circleId}`), userId, INVITE_TTL_DAYS],
    );
    return { code, expiresAt: rows[0]!.expires_at };
  }

  app.get('/v1/circles', async (req) => {
    const { rows } = await ctx.db.query<{ id: string; name: string; role: string; sharing_enabled: boolean; member_count: number }>(
      `SELECT c.id, c.name, m.role, m.sharing_enabled,
              (SELECT count(*)::int FROM circle_members x WHERE x.circle_id = c.id) AS member_count
       FROM circle_members m JOIN circles c ON c.id = m.circle_id WHERE m.user_id = $1 ORDER BY m.joined_at`,
      [req.auth.id],
    );
    return {
      circles: rows.map((r) => ({ id: r.id, name: r.name, role: r.role, sharingEnabled: r.sharing_enabled, memberCount: r.member_count })),
    };
  });

  app.post('/v1/circles', async (req) => {
    const body = parse(z.object({ name: circleName }), req.body);
    const count = await ctx.db.query('SELECT 1 FROM circle_members WHERE user_id = $1', [req.auth.id]);
    if ((count.rowCount ?? 0) >= 20) throw badRequest('You can be in up to 20 circles.');
    return tx(ctx.db, async (db) => {
      const { rows } = await db.query<{ id: string }>('INSERT INTO circles (name, created_by) VALUES ($1, $2) RETURNING id', [body.name, req.auth.id]);
      const id = rows[0]!.id;
      await db.query(`INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1, $2, 'admin')`, [id, req.auth.id]);
      const thread = await db.query<{ id: string }>(`INSERT INTO threads (circle_id, kind) VALUES ($1, 'circle') RETURNING id`, [id]);
      await db.query('INSERT INTO thread_members (thread_id, user_id) VALUES ($1, $2)', [thread.rows[0]!.id, req.auth.id]);
      const invite = await createInvite(db, id, req.auth.id);
      await audit(db, req.auth.id, 'circle.created', req.ip, { circle: id });
      return { id, name: body.name, invite };
    });
  });

  app.get('/v1/circles/:id', async (req) => {
    const { id } = parse(idParam, req.params);
    const role = await requireMember(ctx.db, id, req.auth.id);
    const [{ rows }, members, tier] = await Promise.all([
      ctx.db.query<{ name: string }>('SELECT name FROM circles WHERE id = $1', [id]),
      circleMemberViews(ctx, ctx.db, id),
      circleTier(ctx, id),
    ]);
    return { id, name: rows[0]!.name, role, tier, entitlements: ENTITLEMENTS[tier], members };
  });

  app.patch('/v1/circles/:id', async (req) => {
    const { id } = parse(idParam, req.params);
    const body = parse(z.object({ name: circleName }), req.body);
    await requireAdmin(ctx.db, id, req.auth.id);
    await ctx.db.query('UPDATE circles SET name = $2 WHERE id = $1', [id, body.name]);
    ctx.io?.to(circleRoom(id)).emit('circle_updated', { circleId: id });
    return { status: 'ok' };
  });

  app.delete('/v1/circles/:id', async (req) => {
    const { id } = parse(idParam, req.params);
    await requireAdmin(ctx.db, id, req.auth.id);
    ctx.io?.to(circleRoom(id)).emit('circle_removed', { circleId: id });
    await ctx.db.query('DELETE FROM circles WHERE id = $1', [id]);
    await audit(ctx.db, req.auth.id, 'circle.deleted', req.ip, { circle: id });
    return { status: 'deleted' };
  });

  // ------------------------------------------------------------------ invites
  app.get('/v1/circles/:id/invite', async (req) => {
    const { id } = parse(idParam, req.params);
    await requireMember(ctx.db, id, req.auth.id);
    const { rows } = await ctx.db.query<{ code_enc: string; expires_at: Date }>(
      `SELECT code_enc, expires_at FROM circle_invites WHERE circle_id = $1 AND revoked_at IS NULL AND expires_at > now()
       ORDER BY created_at DESC LIMIT 1`,
      [id],
    );
    if (rows[0]) return { code: ctx.cipher.decrypt(rows[0].code_enc, `invite:${id}`), expiresAt: rows[0].expires_at };
    return createInvite(ctx.db, id, req.auth.id);
  });

  app.post('/v1/circles/:id/invite', async (req) => {
    const { id } = parse(idParam, req.params);
    await requireAdmin(ctx.db, id, req.auth.id);
    return createInvite(ctx.db, id, req.auth.id);
  });

  app.post('/v1/circles/join', { config: { rateLimit: { max: 10, timeWindow: '10 minutes' } } }, async (req) => {
    const body = parse(z.object({ code: z.string().trim().toUpperCase().regex(/^[A-Z0-9]{6}$/, 'Codes have 6 letters and numbers') }), req.body);
    // Invite codes are short, so guessing is throttled per user as well as per IP.
    const guessKey = `invite-guess:${req.auth.id}`;
    const guesses = await ctx.redis.incr(guessKey);
    if (guesses === 1) await ctx.redis.expire(guessKey, 3600);
    if (guesses > 20) throw tooMany();

    const { rows } = await ctx.db.query<{ circle_id: string; name: string }>(
      `SELECT i.circle_id, c.name FROM circle_invites i JOIN circles c ON c.id = i.circle_id
       WHERE i.code_hash = $1 AND i.revoked_at IS NULL AND i.expires_at > now()`,
      [ctx.hasher.hash(body.code, 'invite')],
    );
    const invite = rows[0];
    if (!invite) throw notFound('That code is not valid or has expired. Ask for a new one.');
    const tier = await circleTier(ctx, invite.circle_id);
    const result = await tx(ctx.db, async (db) => {
      const size = await db.query<{ n: number }>('SELECT count(*)::int AS n FROM circle_members WHERE circle_id = $1', [invite.circle_id]);
      if (size.rows[0]!.n >= ENTITLEMENTS[tier].circleMembers) throw badRequest('This circle is full.');
      const inserted = await db.query(
        'INSERT INTO circle_members (circle_id, user_id) VALUES ($1, $2) ON CONFLICT DO NOTHING',
        [invite.circle_id, req.auth.id],
      );
      if (!inserted.rowCount) throw conflict('You are already in this circle.');
      await db.query(
        `INSERT INTO thread_members (thread_id, user_id) SELECT id, $2 FROM threads WHERE circle_id = $1 AND kind = 'circle' ON CONFLICT DO NOTHING`,
        [invite.circle_id, req.auth.id],
      );
      await audit(db, req.auth.id, 'circle.joined', req.ip, { circle: invite.circle_id });
      return { id: invite.circle_id, name: invite.name };
    });
    await ctx.redis.del(guessKey);
    const others = await ctx.db.query<{ user_id: string }>('SELECT user_id FROM circle_members WHERE circle_id = $1 AND user_id <> $2', [invite.circle_id, req.auth.id]);
    const me = await ctx.db.query<{ first_name: string }>('SELECT first_name FROM users WHERE id = $1', [req.auth.id]);
    await notifyUsers(ctx, others.rows.map((r) => r.user_id), {
      kind: 'circle_join',
      title: invite.name,
      body: `${me.rows[0]!.first_name} joined the circle`,
      data: { circleId: invite.circle_id },
    });
    ctx.io?.to(circleRoom(invite.circle_id)).emit('circle_updated', { circleId: invite.circle_id });
    return result;
  });

  // ------------------------------------------------------------------ membership
  app.post('/v1/circles/:id/leave', async (req) => {
    const { id } = parse(idParam, req.params);
    const role = await requireMember(ctx.db, id, req.auth.id);
    await tx(ctx.db, async (db) => {
      if (role === 'admin') {
        const admins = await db.query(`SELECT 1 FROM circle_members WHERE circle_id = $1 AND role = 'admin' AND user_id <> $2`, [id, req.auth.id]);
        if (!admins.rowCount) {
          await db.query(
            `UPDATE circle_members SET role = 'admin' WHERE (circle_id, user_id) = (
               SELECT circle_id, user_id FROM circle_members WHERE circle_id = $1 AND user_id <> $2 ORDER BY joined_at LIMIT 1)`,
            [id, req.auth.id],
          );
        }
      }
      await removeMember(db, id, req.auth.id);
      await db.query('DELETE FROM circles c WHERE id = $1 AND NOT EXISTS (SELECT 1 FROM circle_members m WHERE m.circle_id = c.id)', [id]);
    });
    ctx.io?.to(circleRoom(id)).emit('circle_updated', { circleId: id });
    return { status: 'left' };
  });

  app.delete('/v1/circles/:id/members/:userId', async (req) => {
    const { id, userId } = parse(z.object({ id: z.string().uuid(), userId: z.string().uuid() }), req.params);
    await requireAdmin(ctx.db, id, req.auth.id);
    if (userId === req.auth.id) throw badRequest('Use leave circle instead.');
    await requireMember(ctx.db, id, userId);
    await tx(ctx.db, (db) => removeMember(db, id, userId));
    ctx.io?.in(`user:${userId}`).socketsLeave(circleRoom(id));
    ctx.io?.to(`user:${userId}`).emit('circle_removed', { circleId: id });
    ctx.io?.to(circleRoom(id)).emit('circle_updated', { circleId: id });
    await audit(ctx.db, req.auth.id, 'circle.member_removed', req.ip, { circle: id, member: userId });
    return { status: 'removed' };
  });

  app.patch('/v1/circles/:id/members/:userId', async (req) => {
    const { id, userId } = parse(z.object({ id: z.string().uuid(), userId: z.string().uuid() }), req.params);
    const body = parse(z.object({ role: z.enum(['admin', 'member']) }), req.body);
    await requireAdmin(ctx.db, id, req.auth.id);
    if (userId === req.auth.id && body.role === 'member') {
      const admins = await ctx.db.query(`SELECT 1 FROM circle_members WHERE circle_id = $1 AND role = 'admin' AND user_id <> $2`, [id, userId]);
      if (!admins.rowCount) throw forbidden('A circle needs at least one admin.');
    }
    const { rowCount } = await ctx.db.query('UPDATE circle_members SET role = $3 WHERE circle_id = $1 AND user_id = $2', [id, userId, body.role]);
    if (!rowCount) throw notFound();
    ctx.io?.to(circleRoom(id)).emit('circle_updated', { circleId: id });
    return { status: 'ok' };
  });

  // Pause / resume sharing my location with one circle.
  app.put('/v1/circles/:id/sharing', async (req) => {
    const { id } = parse(idParam, req.params);
    const body = parse(z.object({ enabled: z.boolean() }), req.body);
    await requireMember(ctx.db, id, req.auth.id);
    await ctx.db.query('UPDATE circle_members SET sharing_enabled = $3 WHERE circle_id = $1 AND user_id = $2', [id, req.auth.id, body.enabled]);
    await broadcastMember(ctx, req.auth.id);
    const others = await ctx.db.query<{ user_id: string }>('SELECT user_id FROM circle_members WHERE circle_id = $1 AND user_id <> $2', [id, req.auth.id]);
    const me = await ctx.db.query<{ first_name: string }>('SELECT first_name FROM users WHERE id = $1', [req.auth.id]);
    await notifyUsers(ctx, others.rows.map((r) => r.user_id), {
      kind: 'sharing_changed',
      title: 'Location sharing',
      body: `${me.rows[0]!.first_name} ${body.enabled ? 'resumed' : 'paused'} location sharing`,
      data: { circleId: id, userId: req.auth.id },
    });
    return { status: 'ok' };
  });
}

async function removeMember(db: import('pg').PoolClient, circleId: string, userId: string): Promise<void> {
  await db.query('DELETE FROM circle_members WHERE circle_id = $1 AND user_id = $2', [circleId, userId]);
  await db.query('DELETE FROM thread_members WHERE user_id = $2 AND thread_id IN (SELECT id FROM threads WHERE circle_id = $1)', [circleId, userId]);
  await db.query('DELETE FROM bubbles WHERE circle_id = $1 AND user_id = $2', [circleId, userId]);
  await db.query(
    'DELETE FROM place_alerts WHERE place_id IN (SELECT id FROM places WHERE circle_id = $1) AND (watcher_id = $2 OR subject_id = $2)',
    [circleId, userId],
  );
}
