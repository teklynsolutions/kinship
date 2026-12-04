import type { Ctx } from './context.js';

/**
 * Housekeeping, run on an interval by one instance at a time (Redis lock):
 *  - prune location history beyond what any of the user's circles' plans allow (max 30 days)
 *  - expire bubbles, old OTPs, sessions and notifications
 */
export function startJobs(ctx: Ctx): () => void {
  const run = async () => {
    if (!(await ctx.redis.set('jobs:lock', '1', 'EX', 300, 'NX'))) return;
    try {
      await ctx.db.query(`DELETE FROM locations WHERE recorded_at < now() - interval '31 days'`);
      // Users whose circles are all on the free plan keep only 2 days (plus a day of slack).
      await ctx.db.query(
        `DELETE FROM locations l WHERE recorded_at < now() - interval '3 days' AND NOT EXISTS (
           SELECT 1 FROM circle_members m JOIN circle_members a ON a.circle_id = m.circle_id AND a.role = 'admin'
           JOIN users u ON u.id = a.user_id
           WHERE m.user_id = l.user_id AND u.tier <> 'free' AND (u.tier_expires_at IS NULL OR u.tier_expires_at > now()))`,
      );
      await ctx.db.query(`DELETE FROM otp_codes WHERE created_at < now() - interval '1 day'`);
      await ctx.db.query(`DELETE FROM sessions WHERE (revoked_at IS NOT NULL AND revoked_at < now() - interval '30 days') OR expires_at < now() - interval '30 days'`);
      await ctx.db.query(`DELETE FROM notifications WHERE created_at < now() - interval '60 days'`);
      await ctx.db.query(`UPDATE bubbles SET burst_at = expires_at, burst_reason = 'expired' WHERE burst_at IS NULL AND expires_at < now()`);
      await ctx.db.query(`DELETE FROM audit_log WHERE created_at < now() - interval '400 days'`);
    } catch (err) {
      ctx.log.error({ err }, 'housekeeping failed');
    }
  };
  const timer = setInterval(run, 15 * 60_000);
  timer.unref();
  void run();
  return () => clearInterval(timer);
}
