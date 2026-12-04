import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { Ctx } from '../context.js';
import { userRoom } from '../context.js';
import { tx } from '../db/pool.js';
import { notFound } from '../lib/errors.js';
import { parse } from '../lib/validation.js';
import { authenticate } from '../plugins/auth.js';
import { requireMember } from '../services/access.js';
import { notifyUsers } from '../services/notifier.js';

/** Circle group chat plus one-to-one threads between members. Bodies are encrypted at rest. */
export function chatRoutes(app: FastifyInstance, ctx: Ctx): void {
  app.addHook('preHandler', authenticate(ctx));

  async function requireThread(threadId: string, userId: string) {
    const { rows } = await ctx.db.query<{ circle_id: string; kind: string }>(
      `SELECT t.circle_id, t.kind FROM threads t JOIN thread_members tm ON tm.thread_id = t.id AND tm.user_id = $2 WHERE t.id = $1`,
      [threadId, userId],
    );
    if (!rows[0]) throw notFound('Conversation not found');
    return rows[0];
  }

  app.get('/v1/circles/:id/threads', async (req) => {
    const { id } = parse(z.object({ id: z.string().uuid() }), req.params);
    await requireMember(ctx.db, id, req.auth.id);
    const { rows } = await ctx.db.query<{
      id: string; kind: string; last_message_at: Date | null; last_read_at: Date | null; member_ids: string[];
      last_body: string | null; last_sender: string | null; unread: number;
    }>(
      `SELECT t.id, t.kind, t.last_message_at, me.last_read_at,
              (SELECT array_agg(user_id) FROM thread_members x WHERE x.thread_id = t.id) AS member_ids,
              lm.body_enc AS last_body, lm.sender_id AS last_sender,
              (SELECT count(*)::int FROM messages m WHERE m.thread_id = t.id AND m.sender_id IS DISTINCT FROM $2
                 AND (me.last_read_at IS NULL OR m.created_at > me.last_read_at)) AS unread
       FROM threads t JOIN thread_members me ON me.thread_id = t.id AND me.user_id = $2
       LEFT JOIN LATERAL (SELECT body_enc, sender_id FROM messages WHERE thread_id = t.id ORDER BY created_at DESC LIMIT 1) lm ON true
       WHERE t.circle_id = $1 ORDER BY t.kind = 'circle' DESC, t.last_message_at DESC NULLS LAST`,
      [id, req.auth.id],
    );
    return {
      threads: rows.map((t) => ({
        id: t.id,
        kind: t.kind,
        memberIds: t.member_ids,
        lastMessageAt: t.last_message_at,
        lastMessage: t.last_body ? { body: ctx.cipher.decrypt(t.last_body, `msg:${t.id}`), senderId: t.last_sender } : null,
        unread: t.unread,
      })),
    };
  });

  /** Opens (or creates) the one-to-one thread with another member of the circle. */
  app.post('/v1/circles/:id/threads/direct', async (req) => {
    const { id } = parse(z.object({ id: z.string().uuid() }), req.params);
    const body = parse(z.object({ userId: z.string().uuid() }), req.body);
    await requireMember(ctx.db, id, req.auth.id);
    await requireMember(ctx.db, id, body.userId);
    const key = `${id}:${[req.auth.id, body.userId].sort().join(':')}`;
    return tx(ctx.db, async (db) => {
      const { rows } = await db.query<{ id: string }>(
        `INSERT INTO threads (circle_id, kind, direct_key) VALUES ($1, 'direct', $2)
         ON CONFLICT (direct_key) DO UPDATE SET direct_key = EXCLUDED.direct_key RETURNING id`,
        [id, key],
      );
      const threadId = rows[0]!.id;
      await db.query('INSERT INTO thread_members (thread_id, user_id) VALUES ($1, $2), ($1, $3) ON CONFLICT DO NOTHING', [threadId, req.auth.id, body.userId]);
      return { id: threadId };
    });
  });

  app.get('/v1/threads/:threadId/messages', async (req) => {
    const { threadId } = parse(z.object({ threadId: z.string().uuid() }), req.params);
    const q = parse(z.object({ before: z.string().datetime().optional(), limit: z.coerce.number().int().min(1).max(100).default(50) }), req.query);
    await requireThread(threadId, req.auth.id);
    const { rows } = await ctx.db.query<{ id: string; sender_id: string | null; client_id: string; body_enc: string; created_at: Date }>(
      `SELECT id, sender_id, client_id, body_enc, created_at FROM messages
       WHERE thread_id = $1 AND ($2::timestamptz IS NULL OR created_at < $2) ORDER BY created_at DESC LIMIT $3`,
      [threadId, q.before ?? null, q.limit],
    );
    const reads = await ctx.db.query<{ user_id: string; last_read_at: Date | null }>('SELECT user_id, last_read_at FROM thread_members WHERE thread_id = $1', [threadId]);
    return {
      messages: rows.map((m) => ({
        id: m.id,
        senderId: m.sender_id,
        clientId: m.client_id,
        body: ctx.cipher.decrypt(m.body_enc, `msg:${threadId}`),
        createdAt: m.created_at,
      })),
      readReceipts: reads.rows.map((r) => ({ userId: r.user_id, lastReadAt: r.last_read_at })),
    };
  });

  app.post('/v1/threads/:threadId/messages', { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, async (req) => {
    const { threadId } = parse(z.object({ threadId: z.string().uuid() }), req.params);
    const body = parse(z.object({ clientId: z.string().min(8).max(64), body: z.string().trim().min(1).max(2000) }), req.body);
    const thread = await requireThread(threadId, req.auth.id);
    // clientId makes sending idempotent when the app retries on a flaky connection.
    const { rows } = await ctx.db.query<{ id: string; created_at: Date; inserted: boolean }>(
      `INSERT INTO messages (thread_id, sender_id, client_id, body_enc) VALUES ($1, $2, $3, $4)
       ON CONFLICT (sender_id, client_id) DO UPDATE SET client_id = EXCLUDED.client_id
       RETURNING id, created_at, (xmax = 0) AS inserted`,
      [threadId, req.auth.id, body.clientId, ctx.cipher.encrypt(body.body, `msg:${threadId}`)],
    );
    const msg = rows[0]!;
    if (!msg.inserted) return { id: msg.id, createdAt: msg.created_at };
    await ctx.db.query('UPDATE threads SET last_message_at = $2 WHERE id = $1', [threadId, msg.created_at]);
    await ctx.db.query('UPDATE thread_members SET last_read_at = $3 WHERE thread_id = $1 AND user_id = $2', [threadId, req.auth.id, msg.created_at]);

    const members = await ctx.db.query<{ user_id: string }>('SELECT user_id FROM thread_members WHERE thread_id = $1', [threadId]);
    const payload = { threadId, circleId: thread.circle_id, message: { id: msg.id, senderId: req.auth.id, clientId: body.clientId, body: body.body, createdAt: msg.created_at } };
    for (const m of members.rows) ctx.io?.to(userRoom(m.user_id)).emit('message', payload);

    const me = await ctx.db.query<{ first_name: string }>('SELECT first_name FROM users WHERE id = $1', [req.auth.id]);
    const preview = body.body.length > 120 ? `${body.body.slice(0, 117)}…` : body.body;
    await notifyUsers(ctx, members.rows.map((m) => m.user_id).filter((u) => u !== req.auth.id), {
      kind: 'message',
      title: me.rows[0]!.first_name,
      body: preview,
      data: { threadId, circleId: thread.circle_id },
    });
    return { id: msg.id, createdAt: msg.created_at };
  });

  app.post('/v1/threads/:threadId/read', async (req) => {
    const { threadId } = parse(z.object({ threadId: z.string().uuid() }), req.params);
    await requireThread(threadId, req.auth.id);
    const { rows } = await ctx.db.query<{ last_read_at: Date }>(
      'UPDATE thread_members SET last_read_at = now() WHERE thread_id = $1 AND user_id = $2 RETURNING last_read_at',
      [threadId, req.auth.id],
    );
    const members = await ctx.db.query<{ user_id: string }>('SELECT user_id FROM thread_members WHERE thread_id = $1', [threadId]);
    for (const m of members.rows) ctx.io?.to(userRoom(m.user_id)).emit('read', { threadId, userId: req.auth.id, lastReadAt: rows[0]!.last_read_at });
    return { status: 'ok' };
  });
}
