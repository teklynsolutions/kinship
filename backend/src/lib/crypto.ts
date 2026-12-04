import { createCipheriv, createDecipheriv, createHmac, randomBytes, timingSafeEqual, randomInt } from 'node:crypto';

/**
 * Field-level encryption for sensitive data at rest (coordinates, addresses, messages, phone numbers).
 *
 * Format: "<keyVersion>.<base64(iv | tag | ciphertext)>". AES-256-GCM with a random 96-bit IV.
 * The `context` string is bound as additional authenticated data, so a ciphertext copied from
 * one row or user to another fails to decrypt instead of silently leaking data.
 * Keys are versioned: new data uses the current key, old data stays readable until re-encrypted.
 */
export class FieldCipher {
  constructor(
    private readonly keys: Map<string, Buffer>,
    private readonly current: string,
  ) {
    if (!keys.has(current)) throw new Error('current data key missing');
  }

  encrypt(plaintext: string, context: string): string {
    const key = this.keys.get(this.current)!;
    const iv = randomBytes(12);
    const cipher = createCipheriv('aes-256-gcm', key, iv);
    cipher.setAAD(Buffer.from(context, 'utf8'));
    const ct = Buffer.concat([cipher.update(plaintext, 'utf8'), cipher.final()]);
    const tag = cipher.getAuthTag();
    return `${this.current}.${Buffer.concat([iv, tag, ct]).toString('base64')}`;
  }

  decrypt(payload: string, context: string): string {
    const dot = payload.indexOf('.');
    const key = this.keys.get(payload.slice(0, dot));
    if (dot < 1 || !key) throw new Error('unknown data key version');
    const raw = Buffer.from(payload.slice(dot + 1), 'base64');
    const decipher = createDecipheriv('aes-256-gcm', key, raw.subarray(0, 12));
    decipher.setAAD(Buffer.from(context, 'utf8'));
    decipher.setAuthTag(raw.subarray(12, 28));
    return Buffer.concat([decipher.update(raw.subarray(28)), decipher.final()]).toString('utf8');
  }

  encryptJson(value: unknown, context: string): string {
    return this.encrypt(JSON.stringify(value), context);
  }

  decryptJson<T>(payload: string, context: string): T {
    return JSON.parse(this.decrypt(payload, context)) as T;
  }

  needsRotation(payload: string): boolean {
    return !payload.startsWith(`${this.current}.`);
  }
}

/** Keyed hash for secrets we only need to compare (refresh tokens, OTPs, invite codes). */
export class Hasher {
  constructor(private readonly key: Buffer) {}

  hash(value: string, purpose: string): string {
    return createHmac('sha256', this.key).update(purpose).update('\0').update(value).digest('base64url');
  }

  equals(a: string, b: string): boolean {
    const ab = Buffer.from(a);
    const bb = Buffer.from(b);
    return ab.length === bb.length && timingSafeEqual(ab, bb);
  }
}

export function randomToken(bytes = 32): string {
  return randomBytes(bytes).toString('base64url');
}

export function numericCode(length = 6): string {
  let out = '';
  for (let i = 0; i < length; i++) out += randomInt(0, 10).toString();
  return out;
}

// Unambiguous alphabet: no 0/O, 1/I/L.
const INVITE_ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
export function inviteCode(length = 6): string {
  let out = '';
  for (let i = 0; i < length; i++) out += INVITE_ALPHABET[randomInt(0, INVITE_ALPHABET.length)];
  return out;
}
