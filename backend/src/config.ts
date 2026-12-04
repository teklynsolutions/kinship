import { z } from 'zod';

const keyList = z
  .string()
  .min(1)
  .transform((raw, ctx) => {
    const keys = new Map<string, Buffer>();
    let current = '';
    for (const part of raw.split(',').map((p) => p.trim()).filter(Boolean)) {
      const idx = part.indexOf(':');
      const version = part.slice(0, idx);
      const key = Buffer.from(part.slice(idx + 1), 'base64');
      if (idx < 1 || key.length !== 32) {
        ctx.addIssue({ code: 'custom', message: `DATA_KEYS entry "${version || part}" must be "<version>:<32-byte base64>"` });
        return z.NEVER;
      }
      keys.set(version, key);
      current = version;
    }
    return { keys, current };
  });

const schema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  PORT: z.coerce.number().int().default(8080),
  PUBLIC_BASE_URL: z.string().url().default('http://localhost:8080'),
  DATABASE_URL: z.string().min(1),
  REDIS_URL: z.string().min(1),
  CORS_ORIGINS: z.string().default(''),
  DATA_KEYS: keyList,
  HMAC_KEY: z
    .string()
    .transform((v) => Buffer.from(v, 'base64'))
    .refine((b) => b.length >= 32, 'HMAC_KEY must be at least 32 bytes (base64)'),
  JWT_PRIVATE_KEY: z.string().min(1).transform((v) => v.replace(/\\n/g, '\n')),
  JWT_ISSUER: z.string().default('kinship-api'),
  ACCESS_TOKEN_TTL_SECONDS: z.coerce.number().int().min(60).max(3600).default(600),
  REFRESH_TOKEN_TTL_DAYS: z.coerce.number().int().min(1).max(365).default(60),
  SMTP_URL: z.string().default(''),
  MAIL_FROM: z.string().default('Kinship <no-reply@example.com>'),
  TWILIO_ACCOUNT_SID: z.string().default(''),
  TWILIO_AUTH_TOKEN: z.string().default(''),
  TWILIO_FROM: z.string().default(''),
  FCM_SERVICE_ACCOUNT_B64: z.string().default(''),
  TRUST_PROXY: z
    .string()
    .default('false')
    .transform((v) => v === 'true'),
});

export type Config = z.infer<typeof schema>;

export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  const parsed = schema.safeParse(env);
  if (!parsed.success) {
    const issues = parsed.error.issues.map((i) => `  ${i.path.join('.')}: ${i.message}`).join('\n');
    throw new Error(`Invalid configuration:\n${issues}`);
  }
  const cfg = parsed.data;
  if (cfg.NODE_ENV === 'production') {
    if (!cfg.SMTP_URL) throw new Error('SMTP_URL is required in production');
    if (!cfg.DATABASE_URL.includes('sslmode=')) {
      throw new Error('DATABASE_URL must set sslmode in production (e.g. sslmode=verify-full)');
    }
  }
  return cfg;
}
