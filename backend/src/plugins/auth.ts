import type { FastifyReply, FastifyRequest } from 'fastify';
import type { Ctx } from '../context.js';
import { unauthorized } from '../lib/errors.js';

export interface AuthUser {
  id: string;
  sessionId: string;
  tier: string;
}

declare module 'fastify' {
  interface FastifyRequest {
    auth: AuthUser;
  }
}

export const revokedKey = (sid: string) => `revoked-session:${sid}`;

/**
 * Verifies the Ed25519 access token and rejects tokens whose session was revoked
 * (sign-out, password reset, refresh-token reuse) even before the token expires.
 */
export function authenticate(ctx: Ctx) {
  return async (req: FastifyRequest, _reply: FastifyReply): Promise<void> => {
    const header = req.headers.authorization;
    if (!header?.startsWith('Bearer ')) throw unauthorized();
    let claims;
    try {
      claims = await ctx.tokens.verify(header.slice(7));
    } catch {
      throw unauthorized('Your session has expired');
    }
    if (await ctx.redis.exists(revokedKey(claims.sid))) throw unauthorized('Your session has ended');
    req.auth = { id: claims.sub, sessionId: claims.sid, tier: claims.tier };
  };
}

/** Marks a session revoked for the remaining lifetime of any access token minted for it. */
export async function markRevoked(ctx: Ctx, sessionIds: string[]): Promise<void> {
  if (sessionIds.length === 0) return;
  const pipe = ctx.redis.pipeline();
  for (const sid of sessionIds) pipe.set(revokedKey(sid), '1', 'EX', ctx.tokens.accessTtl + 60);
  await pipe.exec();
  for (const sid of sessionIds) ctx.io?.in(`session:${sid}`).disconnectSockets(true);
}
