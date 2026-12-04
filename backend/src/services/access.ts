import type { Queryable } from '../db/pool.js';
import { forbidden, notFound } from '../lib/errors.js';

export type Role = 'admin' | 'member';

/** Every circle-scoped request goes through here: membership is checked server-side on each call. */
export async function requireMember(db: Queryable, circleId: string, userId: string): Promise<Role> {
  const { rows } = await db.query<{ role: Role }>(
    'SELECT role FROM circle_members WHERE circle_id = $1 AND user_id = $2',
    [circleId, userId],
  );
  if (!rows[0]) throw notFound('Circle not found');
  return rows[0].role;
}

export async function requireAdmin(db: Queryable, circleId: string, userId: string): Promise<void> {
  if ((await requireMember(db, circleId, userId)) !== 'admin') throw forbidden('Only circle admins can do this');
}

/** True if the two users share at least one circle. */
export async function sharesCircle(db: Queryable, a: string, b: string): Promise<boolean> {
  if (a === b) return true;
  const { rowCount } = await db.query(
    `SELECT 1 FROM circle_members x JOIN circle_members y ON x.circle_id = y.circle_id
     WHERE x.user_id = $1 AND y.user_id = $2 LIMIT 1`,
    [a, b],
  );
  return (rowCount ?? 0) > 0;
}

export async function circleIdsOf(db: Queryable, userId: string): Promise<string[]> {
  const { rows } = await db.query<{ circle_id: string }>('SELECT circle_id FROM circle_members WHERE user_id = $1', [userId]);
  return rows.map((r) => r.circle_id);
}
