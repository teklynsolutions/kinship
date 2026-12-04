import type { Ctx } from '../context.js';
import { userRoom } from '../context.js';

export interface Notice {
  kind: string;
  title: string;
  body: string;
  data?: Record<string, string>;
  critical?: boolean;
}

/** Stores an in-app notification, pushes it to every signed-in device, and emits it live. */
export async function notifyUsers(ctx: Ctx, userIds: string[], notice: Notice): Promise<void> {
  const ids = [...new Set(userIds)];
  if (ids.length === 0) return;
  await ctx.db.query(
    `INSERT INTO notifications (user_id, kind, title, body, data)
     SELECT unnest($1::uuid[]), $2, $3, $4, $5`,
    [ids, notice.kind, notice.title, notice.body, notice.data ?? {}],
  );
  for (const id of ids) ctx.io?.to(userRoom(id)).emit('notification', { kind: notice.kind, title: notice.title, body: notice.body, data: notice.data ?? {} });

  const { rows } = await ctx.db.query<{ push_token: string; user_id: string; settings: Record<string, unknown> }>(
    `SELECT s.push_token, s.user_id, u.settings FROM sessions s JOIN users u ON u.id = s.user_id
     WHERE s.user_id = ANY($1::uuid[]) AND s.revoked_at IS NULL AND s.expires_at > now() AND s.push_token IS NOT NULL`,
    [ids],
  );
  const tokens = rows
    .filter((r) => notice.critical || (r.settings as { mutedKinds?: string[] }).mutedKinds?.includes(notice.kind) !== true)
    .map((r) => r.push_token);
  const dead = await ctx.push.send(tokens, notice).catch((err: unknown) => {
    ctx.log.error({ err }, 'push failed');
    return [] as string[];
  });
  if (dead.length) await ctx.db.query('UPDATE sessions SET push_token = NULL WHERE push_token = ANY($1)', [dead]);
}

export function displayName(u: { first_name: string; last_name?: string | null }): string {
  return u.first_name;
}
