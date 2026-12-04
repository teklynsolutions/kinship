import argon2 from 'argon2';

// OWASP-recommended argon2id parameters (19 MiB, 2 iterations) raised for a server-side workload.
const OPTIONS = { type: argon2.argon2id, memoryCost: 65536, timeCost: 3, parallelism: 1 } as const;

export const hashPassword = (password: string) => argon2.hash(password, OPTIONS);

export async function verifyPassword(hash: string, password: string): Promise<boolean> {
  try {
    return await argon2.verify(hash, password);
  } catch {
    return false;
  }
}

export const needsRehash = (hash: string) => argon2.needsRehash(hash, OPTIONS);

// Used to equalise timing when the account does not exist (prevents user enumeration).
let dummy: Promise<string> | undefined;
export async function burnPasswordCheck(password: string): Promise<void> {
  dummy ??= hashPassword('kinship-timing-equaliser');
  await verifyPassword(await dummy, password);
}

const COMMON = new Set([
  'password', 'password1', '12345678', '123456789', '1234567890', 'qwertyuiop', 'iloveyou', 'sunshine1',
  'princess1', 'football1', 'baseball1', 'welcome1', 'letmein1', 'passw0rd', 'abc12345', 'qwerty123',
]);

/** Length-first policy (NIST 800-63B): at least 10 characters, not a well-known password, not the email. */
export function passwordProblem(password: string, email: string): string | null {
  if (password.length < 10) return 'Use at least 10 characters.';
  if (password.length > 128) return 'Use at most 128 characters.';
  const lower = password.toLowerCase();
  if (COMMON.has(lower)) return 'That password is too common.';
  if (lower.includes(email.split('@')[0]!.toLowerCase()) && email.split('@')[0]!.length >= 4) {
    return 'Do not include your email in your password.';
  }
  if (new Set(password).size < 4) return 'Use a less repetitive password.';
  return null;
}
