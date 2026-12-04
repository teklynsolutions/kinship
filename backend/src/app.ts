import Fastify, { type FastifyInstance } from 'fastify';
import helmet from '@fastify/helmet';
import cors from '@fastify/cors';
import rateLimit from '@fastify/rate-limit';
import { Redis } from 'ioredis';
import type { Config } from './config.js';
import type { Ctx } from './context.js';
import { createPool } from './db/pool.js';
import { FieldCipher, Hasher } from './lib/crypto.js';
import { AppError } from './lib/errors.js';
import { TokenSigner } from './lib/tokens.js';
import { authRoutes } from './modules/auth.js';
import { chatRoutes } from './modules/chat.js';
import { circleRoutes } from './modules/circles.js';
import { locationRoutes } from './modules/locations.js';
import { placeRoutes } from './modules/places.js';
import { sosRoutes } from './modules/sos.js';
import { userRoutes } from './modules/users.js';
import { Mailer, PushSender, SmsSender } from './services/delivery.js';

export async function buildApp(cfg: Config): Promise<{ app: FastifyInstance; ctx: Ctx }> {
  const app = Fastify({
    trustProxy: cfg.TRUST_PROXY,
    bodyLimit: 256 * 1024,
    logger: {
      level: cfg.NODE_ENV === 'test' ? 'silent' : 'info',
      // Never log credentials, tokens or coordinates.
      redact: {
        paths: ['req.headers.authorization', 'req.headers.cookie', '*.password', '*.refreshToken', '*.accessToken', '*.code', '*.lat', '*.lng'],
        censor: '[redacted]',
      },
    },
    genReqId: () => crypto.randomUUID(),
  });

  const redis = new Redis(cfg.REDIS_URL, { maxRetriesPerRequest: 3 });
  const ctx: Ctx = {
    cfg,
    log: app.log,
    db: createPool(cfg.DATABASE_URL),
    redis,
    cipher: new FieldCipher(cfg.DATA_KEYS.keys, cfg.DATA_KEYS.current),
    hasher: new Hasher(cfg.HMAC_KEY),
    tokens: await TokenSigner.create(cfg.JWT_PRIVATE_KEY, cfg.JWT_ISSUER, cfg.ACCESS_TOKEN_TTL_SECONDS),
    mailer: new Mailer(cfg, app.log),
    sms: new SmsSender(cfg, app.log),
    push: new PushSender(cfg, app.log),
    io: null,
  };

  await app.register(helmet, {
    contentSecurityPolicy: { directives: { defaultSrc: ["'none'"], frameAncestors: ["'none'"] } },
    hsts: { maxAge: 63072000, includeSubDomains: true, preload: true },
  });
  await app.register(cors, { origin: cfg.CORS_ORIGINS ? cfg.CORS_ORIGINS.split(',') : false });
  await app.register(rateLimit, {
    global: true,
    max: 300,
    timeWindow: '1 minute',
    redis,
    nameSpace: 'rl:',
    // Per signed-in user where possible, otherwise per IP.
    keyGenerator: (req) => {
      const h = req.headers.authorization;
      return h?.startsWith('Bearer ') ? `t:${ctx.hasher.hash(h.slice(7), 'rl').slice(0, 24)}` : `ip:${req.ip}`;
    },
    errorResponseBuilder: (_req, c) => ({ statusCode: 429, error: { code: 'rate_limited', message: `Too many requests. Try again in ${Math.ceil(c.ttl / 1000)}s.` } }),
  });

  app.addHook('onSend', async (_req, reply) => {
    reply.header('cache-control', 'no-store');
  });

  app.setErrorHandler((err, req, reply) => {
    if (err instanceof AppError) {
      return reply.status(err.status).send({ error: { code: err.code, message: err.message, details: err.details } });
    }
    const status = (err as { statusCode?: number }).statusCode;
    if (status === 429) return reply.status(429).send({ error: { code: 'rate_limited', message: 'Too many requests' } });
    if (status && status >= 400 && status < 500) {
      return reply.status(status).send({ error: { code: 'bad_request', message: 'The request could not be processed' } });
    }
    req.log.error({ err }, 'unhandled error');
    return reply.status(500).send({ error: { code: 'internal', message: 'Something went wrong. Please try again.' } });
  });
  app.setNotFoundHandler((_req, reply) => reply.status(404).send({ error: { code: 'not_found', message: 'Not found' } }));

  app.get('/healthz', { config: { rateLimit: false } }, async () => {
    await ctx.db.query('SELECT 1');
    await redis.ping();
    return { ok: true };
  });

  await app.register(async (scope) => authRoutes(scope, ctx));
  await app.register(async (scope) => userRoutes(scope, ctx));
  await app.register(async (scope) => circleRoutes(scope, ctx));
  await app.register(async (scope) => locationRoutes(scope, ctx));
  await app.register(async (scope) => placeRoutes(scope, ctx));
  await app.register(async (scope) => chatRoutes(scope, ctx));
  await app.register(async (scope) => sosRoutes(scope, ctx));

  app.addHook('onClose', async () => {
    await ctx.io?.close();
    await ctx.db.end();
    redis.disconnect();
  });
  return { app, ctx };
}
