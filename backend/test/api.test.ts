import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { makeApp } from './helpers.js';

type Built = Awaited<ReturnType<typeof makeApp>>;
let t: Built;

const device = (id: string) => ({ id: `device-${id}-0000`, name: `${id}'s phone`, platform: 'ios' });

async function call(method: string, url: string, body?: unknown, token?: string) {
  const res = await t.app.inject({
    method: method as 'GET',
    url,
    payload: body as object,
    headers: { ...(token ? { authorization: `Bearer ${token}` } : {}), 'x-forwarded-for': '10.0.0.1' },
  });
  return { status: res.statusCode, json: res.json() as any };
}

async function signUp(email: string, first: string) {
  const reg = await call('POST', '/v1/auth/register', { email, password: 'correct horse battery', firstName: first });
  expect(reg.status).toBe(200);
  const code = t.mail.filter((m) => m.to === email).at(-1)!.text.match(/\d{6}/)![0];
  const ver = await call('POST', '/v1/auth/verify-email', { email, code, device: device(first) });
  expect(ver.status).toBe(200);
  return ver.json as { accessToken: string; refreshToken: string; userId: string };
}

beforeAll(async () => {
  t = await makeApp();
});
afterAll(async () => {
  await t?.app.close();
});

describe('auth', () => {
  it('rejects weak passwords and unauthenticated calls', async () => {
    const weak = await call('POST', '/v1/auth/register', { email: 'weak@example.com', password: 'short', firstName: 'W' });
    expect(weak.status).toBe(400);
    expect((await call('GET', '/v1/me')).status).toBe(401);
  });

  it('signs up, rotates refresh tokens and detects reuse', async () => {
    const a = await signUp('ana@example.com', 'Ana');
    const me = await call('GET', '/v1/me', undefined, a.accessToken);
    expect(me.json.firstName).toBe('Ana');
    expect(me.json.tier).toBe('free');

    const r1 = await call('POST', '/v1/auth/refresh', { refreshToken: a.refreshToken });
    expect(r1.status).toBe(200);
    // The old access token's session was rotated away, so it no longer works.
    expect((await call('GET', '/v1/me', undefined, a.accessToken)).status).toBe(401);
    expect((await call('GET', '/v1/me', undefined, r1.json.accessToken)).status).toBe(200);

    // Reusing the first refresh token after the grace window ends the whole family.
    await t.ctx.db.query(`UPDATE sessions SET rotated_at = now() - interval '1 minute' WHERE rotated_at IS NOT NULL`);
    expect((await call('POST', '/v1/auth/refresh', { refreshToken: a.refreshToken })).status).toBe(401);
    expect((await call('GET', '/v1/me', undefined, r1.json.accessToken)).status).toBe(401);
    expect((await call('POST', '/v1/auth/refresh', { refreshToken: r1.json.refreshToken })).status).toBe(401);
  });

  it('locks the account after repeated failures without revealing which emails exist', async () => {
    const unknown = await call('POST', '/v1/auth/login', { email: 'nobody@example.com', password: 'whatever-123', device: device('x') });
    expect(unknown.status).toBe(401);
    for (let i = 0; i < 5; i++) {
      const r = await call('POST', '/v1/auth/login', { email: 'ana@example.com', password: 'wrong password!', device: device('Ana') });
      expect(r.status).toBe(401);
    }
    const locked = await call('POST', '/v1/auth/login', { email: 'ana@example.com', password: 'correct horse battery', device: device('Ana') });
    expect(locked.status).toBe(429);
  });
});

describe('circles, location, places, chat, sos', () => {
  it('runs the core family-safety flow end to end', async () => {
    const mom = await signUp('mom@example.com', 'Maya');
    const kid = await signUp('kid@example.com', 'Leo');
    const stranger = await signUp('stranger@example.com', 'Sam');

    const circle = await call('POST', '/v1/circles', { name: 'Family' }, mom.accessToken);
    expect(circle.status).toBe(200);
    const circleId = circle.json.id as string;
    const join = await call('POST', '/v1/circles/join', { code: circle.json.invite.code }, kid.accessToken);
    expect(join.status).toBe(200);

    // Outsiders cannot see the circle.
    expect((await call('GET', `/v1/circles/${circleId}`, undefined, stranger.accessToken)).status).toBe(404);

    const home = await call('POST', `/v1/circles/${circleId}/places`, { name: 'Home', icon: 'home', lat: 37.7749, lng: -122.4194, radiusM: 150 }, mom.accessToken);
    expect(home.status).toBe(200);
    const alerts = await call('PUT', `/v1/circles/${circleId}/places/${home.json.id}/alerts`, { alerts: [{ subjectId: kid.userId, onArrive: true, onLeave: true }] }, mom.accessToken);
    expect(alerts.status).toBe(200);

    const at = (mins: number) => new Date(Date.now() - mins * 60_000).toISOString();
    // Away from home -> baseline. Then arrives home -> mom is notified.
    await call('POST', '/v1/locations', { points: [{ lat: 37.80, lng: -122.41, accuracy: 10, recordedAt: at(10), battery: 80 }] }, kid.accessToken);
    const arrive = await call('POST', '/v1/locations', { points: [{ lat: 37.7750, lng: -122.4195, accuracy: 10, recordedAt: at(1), battery: 79 }] }, kid.accessToken);
    expect(arrive.status).toBe(200);
    const notes = await call('GET', '/v1/notifications', undefined, mom.accessToken);
    expect(notes.json.notifications.some((n: any) => n.kind === 'place_arrived' && n.body.includes('Leo arrived at Home'))).toBe(true);

    let view = await call('GET', `/v1/circles/${circleId}`, undefined, mom.accessToken);
    const leo = view.json.members.find((m: any) => m.userId === kid.userId);
    expect(leo.location.state).toBe('live');
    expect(leo.location.placeId).toBe(home.json.id);

    // Coordinates are encrypted at rest.
    const raw = await t.ctx.db.query('SELECT point_enc FROM latest_locations WHERE user_id = $1', [kid.userId]);
    expect(raw.rows[0].point_enc).not.toContain('37.77');

    // Bubble: only an approximate area is visible, and history is hidden.
    expect((await call('POST', `/v1/circles/${circleId}/bubble`, { radiusM: 2000, hours: 2 }, kid.accessToken)).status).toBe(200);
    view = await call('GET', `/v1/circles/${circleId}`, undefined, mom.accessToken);
    const bubbled = view.json.members.find((m: any) => m.userId === kid.userId);
    expect(bubbled.location.state).toBe('bubble');
    expect(bubbled.location.point).toBeUndefined();

    // Pause sharing.
    await call('PUT', `/v1/circles/${circleId}/sharing`, { enabled: false }, kid.accessToken);
    view = await call('GET', `/v1/circles/${circleId}`, undefined, mom.accessToken);
    expect(view.json.members.find((m: any) => m.userId === kid.userId).location.state).toBe('paused');

    // History is limited and readable by circle members.
    await call('PUT', `/v1/circles/${circleId}/sharing`, { enabled: true }, kid.accessToken);
    await call('DELETE', `/v1/circles/${circleId}/bubble`, undefined, kid.accessToken);
    const hist = await call('GET', `/v1/circles/${circleId}/members/${kid.userId}/history?from=${encodeURIComponent(at(60 * 24 * 10))}&to=${encodeURIComponent(new Date().toISOString())}`, undefined, mom.accessToken);
    expect(hist.status).toBe(200);
    expect(hist.json.events.some((e: any) => e.kind === 'arrived' && e.placeName === 'Home')).toBe(true);

    // Chat, with idempotent retries.
    const threads = await call('GET', `/v1/circles/${circleId}/threads`, undefined, kid.accessToken);
    const threadId = threads.json.threads[0].id;
    const send = { clientId: 'msg-00000001', body: 'Home safe!' };
    const m1 = await call('POST', `/v1/threads/${threadId}/messages`, send, kid.accessToken);
    const m2 = await call('POST', `/v1/threads/${threadId}/messages`, send, kid.accessToken);
    expect(m1.json.id).toBe(m2.json.id);
    const msgs = await call('GET', `/v1/threads/${threadId}/messages`, undefined, mom.accessToken);
    expect(msgs.json.messages).toHaveLength(1);
    expect((await call('GET', `/v1/threads/${threadId}/messages`, undefined, stranger.accessToken)).status).toBe(404);

    // SOS with PIN-protected cancel.
    const login = await call('PUT', '/v1/me/sos-pin', { pin: '4321', password: 'correct horse battery' }, kid.accessToken);
    expect(login.status).toBe(200);
    const sos = await call('POST', '/v1/sos', { lat: 37.775, lng: -122.4195, accuracy: 15 }, kid.accessToken);
    expect(sos.json.status).toBe('active');
    const active = await call('GET', '/v1/sos/active', undefined, mom.accessToken);
    expect(active.json.alerts).toHaveLength(1);
    expect((await call('POST', `/v1/sos/${sos.json.id}/cancel`, { pin: '0000' }, kid.accessToken)).status).toBe(400);
    expect((await call('POST', `/v1/sos/${sos.json.id}/cancel`, { pin: '4321' }, kid.accessToken)).status).toBe(200);

    // Only admins remove members.
    expect((await call('DELETE', `/v1/circles/${circleId}/members/${mom.userId}`, undefined, kid.accessToken)).status).toBe(403);

    // Data export and account deletion.
    const exp = await call('GET', '/v1/me/export', undefined, kid.accessToken);
    expect(exp.json.locations.length).toBeGreaterThan(0);
    expect((await call('DELETE', '/v1/me', { password: 'correct horse battery' }, kid.accessToken)).status).toBe(200);
    view = await call('GET', `/v1/circles/${circleId}`, undefined, mom.accessToken);
    expect(view.json.members).toHaveLength(1);
  });
});
