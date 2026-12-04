import type { Ctx } from '../context.js';
import { numericCode } from '../lib/crypto.js';
import { tooMany } from '../lib/errors.js';

export type OtpPurpose = 'verify_email' | 'reset_password' | 'verify_phone' | 'login_2fa';

const TTL_MINUTES = 10;
const MAX_ATTEMPTS = 5;

/** Issues a one-time code. Throttled per target: one per minute, six per hour. */
export async function issueOtp(ctx: Ctx, target: string, purpose: OtpPurpose, userId: string | null): Promise<string> {
  const targetHash = ctx.hasher.hash(target.toLowerCase(), 'otp-target');
  const minuteKey = `otp:min:${purpose}:${targetHash}`;
  const hourKey = `otp:hour:${purpose}:${targetHash}`;
  if (!(await ctx.redis.set(minuteKey, '1', 'EX', 60, 'NX'))) throw tooMany('Please wait a minute before requesting another code.');
  const hourly = await ctx.redis.incr(hourKey);
  if (hourly === 1) await ctx.redis.expire(hourKey, 3600);
  if (hourly > 6) throw tooMany('Too many codes requested. Try again in an hour.');

  const code = numericCode(6);
  await ctx.db.query(
    `UPDATE otp_codes SET consumed_at = now() WHERE target_hash = $1 AND purpose = $2 AND consumed_at IS NULL`,
    [targetHash, purpose],
  );
  await ctx.db.query(
    `INSERT INTO otp_codes (target_hash, purpose, user_id, code_hash, expires_at)
     VALUES ($1, $2, $3, $4, now() + make_interval(mins => $5))`,
    [targetHash, purpose, userId, ctx.hasher.hash(code, `otp:${purpose}`), TTL_MINUTES],
  );
  return code;
}

/** Checks a code. Each wrong guess counts; after five the code is burned. */
export async function consumeOtp(ctx: Ctx, target: string, purpose: OtpPurpose, code: string): Promise<boolean> {
  const targetHash = ctx.hasher.hash(target.toLowerCase(), 'otp-target');
  const { rows } = await ctx.db.query<{ id: string; code_hash: string; attempts: number }>(
    `SELECT id, code_hash, attempts FROM otp_codes
     WHERE target_hash = $1 AND purpose = $2 AND consumed_at IS NULL AND expires_at > now()
     ORDER BY created_at DESC LIMIT 1`,
    [targetHash, purpose],
  );
  const row = rows[0];
  if (!row) return false;
  if (row.attempts >= MAX_ATTEMPTS) return false;
  if (!ctx.hasher.equals(row.code_hash, ctx.hasher.hash(code, `otp:${purpose}`))) {
    await ctx.db.query(
      `UPDATE otp_codes SET attempts = attempts + 1,
         consumed_at = CASE WHEN attempts + 1 >= $2 THEN now() ELSE NULL END WHERE id = $1`,
      [row.id, MAX_ATTEMPTS],
    );
    return false;
  }
  const { rowCount } = await ctx.db.query('UPDATE otp_codes SET consumed_at = now() WHERE id = $1 AND consumed_at IS NULL', [row.id]);
  return rowCount === 1;
}
