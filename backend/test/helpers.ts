import { generateKeyPairSync, randomBytes } from 'node:crypto';
import pg from 'pg';
import { buildApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { migrate } from '../src/db/migrate.js';

export const TEST_DB = process.env.TEST_DATABASE_URL ?? 'postgres://kinship:kinship@localhost:5432/kinship_test';

export async function makeApp() {
  const admin = new pg.Client({ connectionString: TEST_DB });
  await admin.connect();
  await admin.query('DROP SCHEMA public CASCADE; CREATE SCHEMA public;');
  await admin.query('DROP TYPE IF EXISTS membership_tier, circle_role CASCADE');
  await admin.end();
  const { privateKey } = generateKeyPairSync('ed25519');
  const cfg = loadConfig({
    NODE_ENV: 'test',
    DATABASE_URL: TEST_DB,
    REDIS_URL: process.env.TEST_REDIS_URL ?? 'redis://localhost:6379/15',
    DATA_KEYS: `v1:${randomBytes(32).toString('base64')}`,
    HMAC_KEY: randomBytes(32).toString('base64'),
    JWT_PRIVATE_KEY: privateKey.export({ type: 'pkcs8', format: 'pem' }).toString(),
  });
  const built = await buildApp(cfg);
  await built.ctx.redis.flushdb();
  await migrate(built.ctx.db, () => {});
  // Capture outgoing mail so tests can read verification codes.
  const mail: { to: string; text: string }[] = [];
  built.ctx.mailer.send = async (to, _subject, text) => {
    mail.push({ to, text });
  };
  return { ...built, mail };
}
