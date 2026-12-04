import type { FastifyInstance, FastifyRequest } from 'fastify';
import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import type { Ctx } from '../context.js';
import { tx, type Queryable } from '../db/pool.js';
import { randomToken } from '../lib/crypto.js';
import { effectiveTier, type Tier } from '../lib/entitlements.js';
import { AppError, badRequest, conflict, notFound, tooMany, unauthorized } from '../lib/errors.js';
import { burnPasswordCheck, hashPassword, needsRehash, passwordProblem, verifyPassword } from '../lib/password.js';
import { email, name, parse } from '../lib/validation.js';
import { authenticate, markRevoked } from '../plugins/auth.js';
import { audit } from '../services/audit.js';
import { consumeOtp, issueOtp } from '../services/otp.js';

const device = z.object({
  id: z.string().min(8).max(128),
  name: z.string().max(80).default(''),
  platform: z.enum(['ios', 'android', 'web', 'unknown']).default('unknown'),
});

const REUSE_GRACE_MS = 15_000; // two requests racing with the same refresh token is not an attack

interface UserRow {
  id: string;
  email: string;
  email_verified_at: Date | null;
  password_hash: string;
  tier: Tier;
  tier_expires_at: Date | null;
  failed_logins: number;
  locked_until: Date | null;
  deleted_at: Date | null;
}

const authLimit = { rateLimit: { max: 10, timeWindow: '1 minute' } };

export function authRoutes(app: FastifyInstance, ctx: Ctx): void {
  const ipOf = (req: FastifyRequest) => req.ip;

  async function startSession(
    db: Queryable,
    user: { id: string; tier: Tier; tier_expires_at: Date | null },
    dev: z.infer<typeof device>,
    req: FastifyRequest,
    familyId: string = randomUUID(),
  ) {
    const sessionId = randomUUID();
    const refreshToken = `${sessionId}.${randomToken(32)}`;
    await db.query(
      `INSERT INTO sessions (id, user_id, family_id, refresh_hash, device_id, device_name, platform, ip, user_agent, expires_at)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, now() + make_interval(days => $10))`,
      [
        sessionId, user.id, familyId, ctx.hasher.hash(refreshToken, 'refresh'), dev.id, dev.name, dev.platform,
        req.ip, String(req.headers['user-agent'] ?? '').slice(0, 300), ctx.cfg.REFRESH_TOKEN_TTL_DAYS,
      ],
    );
    const tier = effectiveTier(user.tier, user.tier_expires_at);
    const accessToken = await ctx.tokens.sign({ sub: user.id, sid: sessionId, tier });
    return { accessToken, refreshToken, expiresIn: ctx.tokens.accessTtl, userId: user.id };
  }

  /** One live session per device: signing in again on the same device ends the old one. */
  async function endDeviceSessions(db: Queryable, userId: string, deviceId: string) {
    const { rows } = await db.query<{ id: string }>(
      `UPDATE sessions SET revoked_at = now(), revoke_reason = 'replaced'
       WHERE user_id = $1 AND device_id = $2 AND revoked_at IS NULL RETURNING id`,
      [userId, deviceId],
    );
    await markRevoked(ctx, rows.map((r) => r.id));
  }

  // ---------------------------------------------------------------- register
  app.post('/v1/auth/register', { config: authLimit }, async (req) => {
    const body = parse(
      z.object({ email, password: z.string(), firstName: name, lastName: z.string().trim().max(50).default('') }),
      req.body,
    );
    const problem = passwordProblem(body.password, body.email);
    if (problem) throw badRequest(problem, [{ path: 'password', message: problem }]);

    const existing = await ctx.db.query<{ id: string; email_verified_at: Date | null }>(
      'SELECT id, email_verified_at FROM users WHERE email = $1',
      [body.email],
    );
    // Same response whether or not the email exists, so sign-up cannot be used to discover accounts.
    if (existing.rows[0]?.email_verified_at) {
      await ctx.mailer
        .send(body.email, 'Someone tried to create a Kinship account', 'Someone tried to sign up with this email. If it was you, sign in or reset your password instead. If not, you can ignore this email.')
        .catch(() => {});
      return { status: 'verification_sent' };
    }
    const hash = await hashPassword(body.password);
    let userId: string;
    if (existing.rows[0]) {
      userId = existing.rows[0].id;
      await ctx.db.query('UPDATE users SET password_hash = $2, first_name = $3, last_name = $4, updated_at = now() WHERE id = $1', [
        userId, hash, body.firstName, body.lastName,
      ]);
    } else {
      const colors = ['#5E5CE6', '#FF375F', '#30B0C7', '#FF9F0A', '#34C759', '#AF52DE', '#007AFF'];
      const { rows } = await ctx.db.query<{ id: string }>(
        `INSERT INTO users (email, password_hash, first_name, last_name, avatar_color) VALUES ($1, $2, $3, $4, $5) RETURNING id`,
        [body.email, hash, body.firstName, body.lastName, colors[Math.floor(Math.random() * colors.length)]],
      );
      userId = rows[0]!.id;
    }
    const code = await issueOtp(ctx, body.email, 'verify_email', userId);
    await ctx.mailer.send(body.email, `${code} is your Kinship code`, `Your verification code is ${code}. It expires in 10 minutes.`);
    await audit(ctx.db, userId, 'auth.register', ipOf(req));
    return { status: 'verification_sent' };
  });

  app.post('/v1/auth/resend-code', { config: authLimit }, async (req) => {
    const body = parse(z.object({ email }), req.body);
    const { rows } = await ctx.db.query<{ id: string }>(
      'SELECT id FROM users WHERE email = $1 AND email_verified_at IS NULL AND deleted_at IS NULL',
      [body.email],
    );
    if (rows[0]) {
      const code = await issueOtp(ctx, body.email, 'verify_email', rows[0].id);
      await ctx.mailer.send(body.email, `${code} is your Kinship code`, `Your verification code is ${code}. It expires in 10 minutes.`);
    }
    return { status: 'verification_sent' };
  });

  app.post('/v1/auth/verify-email', { config: authLimit }, async (req) => {
    const body = parse(z.object({ email, code: z.string().regex(/^\d{6}$/), device }), req.body);
    if (!(await consumeOtp(ctx, body.email, 'verify_email', body.code))) throw badRequest('That code is not right or has expired.');
    return tx(ctx.db, async (db) => {
      const { rows } = await db.query<UserRow>(
        'UPDATE users SET email_verified_at = COALESCE(email_verified_at, now()) WHERE email = $1 AND deleted_at IS NULL RETURNING *',
        [body.email],
      );
      const user = rows[0];
      if (!user) throw notFound();
      await endDeviceSessions(db, user.id, body.device.id);
      await audit(db, user.id, 'auth.email_verified', ipOf(req));
      return startSession(db, user, body.device, req);
    });
  });

  // ---------------------------------------------------------------- login
  app.post('/v1/auth/login', { config: authLimit }, async (req) => {
    const body = parse(z.object({ email, password: z.string().max(128), device }), req.body);

    const ipKey = `login-ip:${req.ip}`;
    const ipFails = Number(await ctx.redis.get(ipKey) ?? 0);
    if (ipFails > 30) throw tooMany();

    const { rows } = await ctx.db.query<UserRow>('SELECT * FROM users WHERE email = $1 AND deleted_at IS NULL', [body.email]);
    const user = rows[0];
    if (!user) {
      await burnPasswordCheck(body.password);
      await ctx.redis.multi().incr(ipKey).expire(ipKey, 900).exec();
      throw unauthorized('Email or password is incorrect');
    }
    if (user.locked_until && user.locked_until > new Date()) {
      throw tooMany('This account is temporarily locked after too many attempts. Try again later or reset your password.');
    }
    if (!(await verifyPassword(user.password_hash, body.password))) {
      const fails = user.failed_logins + 1;
      // 5 failures -> 15 min lock, doubling with each further failure, capped at 24 h.
      const lockMinutes = fails >= 5 ? Math.min(15 * 2 ** (fails - 5), 1440) : 0;
      await ctx.db.query(
        `UPDATE users SET failed_logins = $2, locked_until = CASE WHEN $3 > 0 THEN now() + make_interval(mins => $3) ELSE NULL END WHERE id = $1`,
        [user.id, fails, lockMinutes],
      );
      await ctx.redis.multi().incr(ipKey).expire(ipKey, 900).exec();
      await audit(ctx.db, user.id, 'auth.login_failed', ipOf(req), { fails });
      if (lockMinutes) {
        await ctx.mailer
          .send(user.email, 'Kinship sign-in attempts', 'There were several failed attempts to sign in to your account, so we locked it for a while. If this was not you, reset your password.')
          .catch(() => {});
      }
      throw unauthorized('Email or password is incorrect');
    }
    if (!user.email_verified_at) {
      const code = await issueOtp(ctx, user.email, 'verify_email', user.id).catch(() => null);
      if (code) await ctx.mailer.send(user.email, `${code} is your Kinship code`, `Your verification code is ${code}.`);
      throw new AppError(403, 'email_unverified', 'Verify your email to continue. We sent you a new code.');
    }
    if (needsRehash(user.password_hash)) {
      await ctx.db.query('UPDATE users SET password_hash = $2 WHERE id = $1', [user.id, await hashPassword(body.password)]);
    }
    return tx(ctx.db, async (db) => {
      await db.query('UPDATE users SET failed_logins = 0, locked_until = NULL WHERE id = $1', [user.id]);
      await endDeviceSessions(db, user.id, body.device.id);
      const known = await db.query('SELECT 1 FROM sessions WHERE user_id = $1 AND device_id = $2 LIMIT 1', [user.id, body.device.id]);
      if (!known.rowCount) {
        await ctx.mailer
          .send(user.email, 'New sign-in to Kinship', `Your account was just used to sign in on ${body.device.name || 'a new device'}. If this was not you, reset your password now.`)
          .catch(() => {});
      }
      await audit(db, user.id, 'auth.login', ipOf(req), { device: body.device.name, platform: body.device.platform });
      return startSession(db, user, body.device, req);
    });
  });

  // ---------------------------------------------------------------- refresh (rotation + reuse detection)
  app.post('/v1/auth/refresh', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, async (req) => {
    const body = parse(z.object({ refreshToken: z.string().min(40).max(200) }), req.body);
    const hash = ctx.hasher.hash(body.refreshToken, 'refresh');
    const outcome = await tx(ctx.db, async (db) => {
      const { rows } = await db.query<{
        id: string; user_id: string; family_id: string; device_id: string; device_name: string; platform: string;
        expires_at: Date; rotated_at: Date | null; revoked_at: Date | null; push_token: string | null;
      }>('SELECT * FROM sessions WHERE refresh_hash = $1 FOR UPDATE', [hash]);
      const s = rows[0];
      if (!s) throw unauthorized('Your session has ended');
      if (s.rotated_at) {
        if (Date.now() - s.rotated_at.getTime() < REUSE_GRACE_MS) throw conflict('Refresh already in progress');
        // A refresh token was used twice: assume it was stolen. Handled after this transaction
        // commits nothing, so the family revocation below is not rolled back with it.
        return { reuse: { family: s.family_id, userId: s.user_id } } as const;
      }
      if (s.revoked_at || s.expires_at < new Date()) throw unauthorized('Your session has ended');
      const user = (await db.query<UserRow>('SELECT * FROM users WHERE id = $1 AND deleted_at IS NULL', [s.user_id])).rows[0];
      if (!user) throw unauthorized('Your session has ended');
      await db.query(`UPDATE sessions SET rotated_at = now(), revoked_at = now(), revoke_reason = 'rotated' WHERE id = $1`, [s.id]);
      await markRevoked(ctx, [s.id]);
      const next = await startSession(db, user, { id: s.device_id, name: s.device_name, platform: s.platform as 'ios' }, req, s.family_id);
      if (s.push_token) await db.query('UPDATE sessions SET push_token = $2 WHERE id = $1', [next.refreshToken.split('.')[0], s.push_token]);
      return { next } as const;
    });
    if ('next' in outcome) return outcome.next;
    // End the whole session family: every device session descended from the stolen token.
    const revoked = await ctx.db.query<{ id: string }>(
      `UPDATE sessions SET revoked_at = COALESCE(revoked_at, now()), revoke_reason = 'reuse_detected'
       WHERE family_id = $1 AND (revoked_at IS NULL OR revoke_reason = 'rotated') RETURNING id`,
      [outcome.reuse.family],
    );
    await markRevoked(ctx, revoked.rows.map((r) => r.id));
    await audit(ctx.db, outcome.reuse.userId, 'auth.refresh_reuse', req.ip, { family: outcome.reuse.family });
    throw unauthorized('Your session has ended');
  });

  // ---------------------------------------------------------------- password reset
  app.post('/v1/auth/password/forgot', { config: authLimit }, async (req) => {
    const body = parse(z.object({ email }), req.body);
    const { rows } = await ctx.db.query<{ id: string }>('SELECT id FROM users WHERE email = $1 AND deleted_at IS NULL', [body.email]);
    if (rows[0]) {
      const code = await issueOtp(ctx, body.email, 'reset_password', rows[0].id).catch(() => null);
      if (code) await ctx.mailer.send(body.email, `${code} is your Kinship reset code`, `Use ${code} to reset your password. It expires in 10 minutes. If you did not ask for this, ignore this email.`);
    }
    return { status: 'code_sent' };
  });

  app.post('/v1/auth/password/reset', { config: authLimit }, async (req) => {
    const body = parse(z.object({ email, code: z.string().regex(/^\d{6}$/), password: z.string() }), req.body);
    const problem = passwordProblem(body.password, body.email);
    if (problem) throw badRequest(problem, [{ path: 'password', message: problem }]);
    if (!(await consumeOtp(ctx, body.email, 'reset_password', body.code))) throw badRequest('That code is not right or has expired.');
    const hash = await hashPassword(body.password);
    await tx(ctx.db, async (db) => {
      const { rows } = await db.query<{ id: string }>(
        `UPDATE users SET password_hash = $2, failed_logins = 0, locked_until = NULL, email_verified_at = COALESCE(email_verified_at, now())
         WHERE email = $1 RETURNING id`,
        [body.email, hash],
      );
      if (!rows[0]) throw notFound();
      const sessions = await db.query<{ id: string }>(
        `UPDATE sessions SET revoked_at = now(), revoke_reason = 'password_reset' WHERE user_id = $1 AND revoked_at IS NULL RETURNING id`,
        [rows[0].id],
      );
      await markRevoked(ctx, sessions.rows.map((r) => r.id));
      await audit(db, rows[0].id, 'auth.password_reset', req.ip);
    });
    return { status: 'password_changed' };
  });

  // ---------------------------------------------------------------- authenticated session management
  const auth = { preHandler: authenticate(ctx) };

  app.post('/v1/auth/logout', auth, async (req) => {
    await ctx.db.query(`UPDATE sessions SET revoked_at = now(), revoke_reason = 'logout', push_token = NULL WHERE id = $1`, [req.auth.sessionId]);
    await markRevoked(ctx, [req.auth.sessionId]);
    return { status: 'signed_out' };
  });

  app.get('/v1/auth/sessions', auth, async (req) => {
    const { rows } = await ctx.db.query(
      `SELECT id, device_name AS "deviceName", platform, created_at AS "createdAt", last_used_at AS "lastUsedAt"
       FROM sessions WHERE user_id = $1 AND revoked_at IS NULL AND expires_at > now() ORDER BY last_used_at DESC`,
      [req.auth.id],
    );
    return { sessions: rows.map((r) => ({ ...r, current: r.id === req.auth.sessionId })) };
  });

  app.delete('/v1/auth/sessions/:id', auth, async (req) => {
    const { id } = parse(z.object({ id: z.string().uuid() }), req.params);
    const { rows } = await ctx.db.query<{ id: string }>(
      `UPDATE sessions SET revoked_at = now(), revoke_reason = 'user_revoked', push_token = NULL
       WHERE id = $1 AND user_id = $2 AND revoked_at IS NULL RETURNING id`,
      [id, req.auth.id],
    );
    if (!rows[0]) throw notFound();
    await markRevoked(ctx, [id]);
    await audit(ctx.db, req.auth.id, 'auth.session_revoked', req.ip, { session: id });
    return { status: 'revoked' };
  });

  app.put('/v1/auth/push-token', auth, async (req) => {
    const body = parse(z.object({ token: z.string().min(10).max(4096).nullable() }), req.body);
    if (body.token) await ctx.db.query('UPDATE sessions SET push_token = NULL WHERE push_token = $1', [body.token]);
    await ctx.db.query('UPDATE sessions SET push_token = $2, last_used_at = now() WHERE id = $1', [req.auth.sessionId, body.token]);
    return { status: 'ok' };
  });
}
