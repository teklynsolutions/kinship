import nodemailer, { type Transporter } from 'nodemailer';
import { SignJWT, importPKCS8 } from 'jose';
import type { FastifyBaseLogger } from 'fastify';
import type { Config } from '../config.js';

/** Email: SMTP in production, written to the log in development. */
export class Mailer {
  private readonly transport: Transporter | null;
  constructor(private readonly cfg: Config, private readonly log: FastifyBaseLogger) {
    this.transport = cfg.SMTP_URL ? nodemailer.createTransport(cfg.SMTP_URL) : null;
  }

  async send(to: string, subject: string, text: string): Promise<void> {
    if (!this.transport) {
      this.log.info({ to: '[redacted]', subject, text }, 'dev mail (no SMTP_URL configured)');
      return;
    }
    await this.transport.sendMail({ from: this.cfg.MAIL_FROM, to, subject, text });
  }
}

/** SMS through Twilio's REST API. Used for SOS alerts to emergency contacts and phone verification. */
export class SmsSender {
  constructor(private readonly cfg: Config, private readonly log: FastifyBaseLogger) {}

  get enabled(): boolean {
    return Boolean(this.cfg.TWILIO_ACCOUNT_SID && this.cfg.TWILIO_AUTH_TOKEN && this.cfg.TWILIO_FROM);
  }

  async send(to: string, body: string): Promise<void> {
    if (!this.enabled) {
      this.log.info({ to: '[redacted]', body }, 'dev sms (Twilio not configured)');
      return;
    }
    const auth = Buffer.from(`${this.cfg.TWILIO_ACCOUNT_SID}:${this.cfg.TWILIO_AUTH_TOKEN}`).toString('base64');
    const res = await fetch(`https://api.twilio.com/2010-04-01/Accounts/${this.cfg.TWILIO_ACCOUNT_SID}/Messages.json`, {
      method: 'POST',
      headers: { authorization: `Basic ${auth}`, 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ To: to, From: this.cfg.TWILIO_FROM, Body: body }),
      signal: AbortSignal.timeout(10_000),
    });
    if (!res.ok) this.log.error({ status: res.status }, 'sms delivery failed');
  }
}

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

export interface PushMessage {
  title: string;
  body: string;
  data?: Record<string, string>;
  /** Critical pushes (SOS, crash) bypass quiet hours where the platform allows. */
  critical?: boolean;
}

/** Firebase Cloud Messaging HTTP v1. Covers Android and iOS (through APNs) with no SDK dependency. */
export class PushSender {
  private readonly account: ServiceAccount | null;
  private cachedToken: { value: string; expires: number } | null = null;

  constructor(cfg: Config, private readonly log: FastifyBaseLogger) {
    this.account = cfg.FCM_SERVICE_ACCOUNT_B64
      ? (JSON.parse(Buffer.from(cfg.FCM_SERVICE_ACCOUNT_B64, 'base64').toString('utf8')) as ServiceAccount)
      : null;
  }

  private async accessToken(): Promise<string> {
    if (this.cachedToken && this.cachedToken.expires > Date.now() + 60_000) return this.cachedToken.value;
    const acct = this.account!;
    const key = await importPKCS8(acct.private_key, 'RS256');
    const assertion = await new SignJWT({ scope: 'https://www.googleapis.com/auth/firebase.messaging' })
      .setProtectedHeader({ alg: 'RS256', typ: 'JWT' })
      .setIssuer(acct.client_email)
      .setAudience('https://oauth2.googleapis.com/token')
      .setIssuedAt()
      .setExpirationTime('1h')
      .sign(key);
    const res = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
      signal: AbortSignal.timeout(10_000),
    });
    if (!res.ok) throw new Error(`FCM auth failed: ${res.status}`);
    const json = (await res.json()) as { access_token: string; expires_in: number };
    this.cachedToken = { value: json.access_token, expires: Date.now() + json.expires_in * 1000 };
    return json.access_token;
  }

  /** Returns tokens that FCM reported as no longer valid, so callers can forget them. */
  async send(tokens: string[], msg: PushMessage): Promise<string[]> {
    if (tokens.length === 0) return [];
    if (!this.account) {
      this.log.info({ count: tokens.length, title: msg.title }, 'dev push (FCM not configured)');
      return [];
    }
    const bearer = await this.accessToken();
    const dead: string[] = [];
    await Promise.all(
      tokens.map(async (token) => {
        const res = await fetch(`https://fcm.googleapis.com/v1/projects/${this.account!.project_id}/messages:send`, {
          method: 'POST',
          headers: { authorization: `Bearer ${bearer}`, 'content-type': 'application/json' },
          body: JSON.stringify({
            message: {
              token,
              notification: { title: msg.title, body: msg.body },
              data: msg.data ?? {},
              android: { priority: msg.critical ? 'HIGH' : 'NORMAL', notification: { channel_id: msg.critical ? 'kinship_critical' : 'kinship_default' } },
              apns: {
                headers: { 'apns-priority': msg.critical ? '10' : '5' },
                payload: {
                  aps: msg.critical
                    ? { sound: { critical: 1, name: 'default', volume: 1 }, 'interruption-level': 'critical' }
                    : { sound: 'default', 'interruption-level': 'active' },
                },
              },
            },
          }),
          signal: AbortSignal.timeout(10_000),
        }).catch((err: unknown) => {
          this.log.warn({ err }, 'push request failed');
          return null;
        });
        if (res && (res.status === 404 || res.status === 400)) dead.push(token);
      }),
    );
    return dead;
  }
}
