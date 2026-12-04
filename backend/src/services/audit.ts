import type { Queryable } from '../db/pool.js';

export async function audit(
  db: Queryable,
  userId: string | null,
  action: string,
  ip: string | null,
  meta: Record<string, unknown> = {},
): Promise<void> {
  await db.query('INSERT INTO audit_log (user_id, action, ip, meta) VALUES ($1, $2, $3, $4)', [userId, action, ip, meta]);
}
