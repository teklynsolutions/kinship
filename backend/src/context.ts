import type { FastifyBaseLogger } from 'fastify';
import type { Redis } from 'ioredis';
import type { Server as IoServer } from 'socket.io';
import type { Config } from './config.js';
import type { Db } from './db/pool.js';
import type { FieldCipher, Hasher } from './lib/crypto.js';
import type { TokenSigner } from './lib/tokens.js';
import type { Mailer, PushSender, SmsSender } from './services/delivery.js';

/** Everything a route or service needs, built once at startup and passed explicitly. */
export interface Ctx {
  cfg: Config;
  log: FastifyBaseLogger;
  db: Db;
  redis: Redis;
  cipher: FieldCipher;
  hasher: Hasher;
  tokens: TokenSigner;
  mailer: Mailer;
  sms: SmsSender;
  push: PushSender;
  /** Set once the HTTP server is listening. */
  io: IoServer | null;
}

export const userRoom = (id: string) => `user:${id}`;
export const circleRoom = (id: string) => `circle:${id}`;
