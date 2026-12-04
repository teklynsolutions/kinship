import { randomBytes } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { FieldCipher, Hasher, inviteCode } from './crypto.js';
import { geofenceState, obfuscatedCenter, distanceMeters } from './geo.js';

describe('FieldCipher', () => {
  const k1 = randomBytes(32);
  const k2 = randomBytes(32);
  it('round-trips and binds context', () => {
    const c = new FieldCipher(new Map([['v1', k1]]), 'v1');
    const enc = c.encrypt('secret', 'loc:a');
    expect(c.decrypt(enc, 'loc:a')).toBe('secret');
    expect(() => c.decrypt(enc, 'loc:b')).toThrow();
  });
  it('reads old key versions after rotation', () => {
    const old = new FieldCipher(new Map([['v1', k1]]), 'v1').encrypt('x', 'c');
    const rotated = new FieldCipher(new Map([['v1', k1], ['v2', k2]]), 'v2');
    expect(rotated.decrypt(old, 'c')).toBe('x');
    expect(rotated.needsRotation(old)).toBe(true);
  });
});

describe('helpers', () => {
  it('hashes per purpose', () => {
    const h = new Hasher(randomBytes(32));
    expect(h.hash('a', 'x')).not.toBe(h.hash('a', 'y'));
  });
  it('makes unambiguous invite codes', () => {
    expect(inviteCode()).toMatch(/^[A-HJKMNP-Z2-9]{6}$/);
  });
  it('applies geofence hysteresis', () => {
    const c = { lat: 0, lng: 0 };
    const edge = { lat: 0.00145, lng: 0, accuracy: 20 }; // ~161 m
    expect(geofenceState(edge, c, 150, false)).toBe(false);
    expect(geofenceState(edge, c, 150, true)).toBe(true);
  });
  it('obfuscates bubble centres within the radius', () => {
    const p = { lat: 40, lng: -73 };
    const o = obfuscatedCenter(p, 2000, 123456789);
    const d = distanceMeters(p, o);
    expect(d).toBeGreaterThan(400);
    expect(d).toBeLessThan(2000);
  });
});
