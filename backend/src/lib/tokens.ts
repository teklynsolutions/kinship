import { SignJWT, jwtVerify, importPKCS8, exportSPKI, type CryptoKey, type KeyObject } from 'jose';
import { createPublicKey } from 'node:crypto';

export interface AccessClaims {
  sub: string;
  sid: string;
  tier: string;
}

/** Short-lived Ed25519-signed access tokens. Refresh tokens are opaque random strings (see auth service). */
export class TokenSigner {
  private constructor(
    private readonly privateKey: CryptoKey | KeyObject,
    private readonly publicKey: KeyObject,
    private readonly issuer: string,
    private readonly ttlSeconds: number,
  ) {}

  static async create(pkcs8Pem: string, issuer: string, ttlSeconds: number): Promise<TokenSigner> {
    const privateKey = await importPKCS8(pkcs8Pem, 'EdDSA');
    const publicKey = createPublicKey(pkcs8Pem);
    return new TokenSigner(privateKey, publicKey, issuer, ttlSeconds);
  }

  get accessTtl(): number {
    return this.ttlSeconds;
  }

  async sign(claims: AccessClaims): Promise<string> {
    return new SignJWT({ sid: claims.sid, tier: claims.tier })
      .setProtectedHeader({ alg: 'EdDSA', typ: 'at+jwt' })
      .setSubject(claims.sub)
      .setIssuer(this.issuer)
      .setAudience('kinship-app')
      .setIssuedAt()
      .setExpirationTime(`${this.ttlSeconds}s`)
      .sign(this.privateKey);
  }

  async verify(token: string): Promise<AccessClaims> {
    const { payload } = await jwtVerify(token, this.publicKey, {
      issuer: this.issuer,
      audience: 'kinship-app',
      algorithms: ['EdDSA'],
      typ: 'at+jwt',
      clockTolerance: 30,
    });
    if (typeof payload.sub !== 'string' || typeof payload.sid !== 'string') throw new Error('malformed token');
    return { sub: payload.sub, sid: payload.sid, tier: String(payload.tier ?? 'free') };
  }

  publicKeyPem(): Promise<string> {
    return exportSPKI(this.publicKey);
  }
}
