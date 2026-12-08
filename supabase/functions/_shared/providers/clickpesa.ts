/**
 * ClickPesa (https://docs.clickpesa.com) — Tanzanian mobile money aggregator.
 *
 * - Auth: POST /generate-token with `client-id` and `api-key` headers. The
 *   token is valid for one hour and already carries the "Bearer " prefix.
 *   ClickPesa allows one successful mint per client id per IP every three
 *   minutes, so tokens are cached per isolate.
 * - Collection: USSD push to the payer's phone. `orderReference` is ours:
 *   alphanumeric, at most 20 characters, never reused.
 * - Payouts: mobile money payout, one per merchant per 60 seconds.
 * - Checksum: when enabled on the ClickPesa application, every request body
 *   and every webhook carries `checksum` = HMAC-SHA256 (hex) of the
 *   canonical JSON (keys sorted recursively, compact) of the payload without
 *   `checksum` and `checksumMethod`, keyed with the checksum key.
 * - There is no sandbox and no refund API.
 */
import { ProviderError } from '../errors.ts';
import {
  constantTimeEqual,
  type FetchLike,
  hmacSha256Hex,
  requestJson,
  type SleepLike,
} from './base.ts';

export interface ClickPesaConfig {
  clientId: string;
  apiKey: string;
  checksumKey?: string;
  baseUrl?: string;
  fetchImpl?: FetchLike;
  sleep?: SleepLike;
  requestId?: string;
  /** Clock for token expiry; tests override it. */
  now?: () => number;
}

export type ClickPesaPaymentStatus =
  'SUCCESS' | 'SETTLED' | 'PROCESSING' | 'PENDING' | 'FAILED' | 'ON-HOLD' | 'REFUNDED' | 'REVERSED';

export const CLICKPESA_DEFAULT_BASE_URL = 'https://api.clickpesa.com/third-parties';

const tokenCache = new Map<string, { token: string; expiresAt: number }>();

/** Test hook: forget cached tokens. */
export function resetClickPesaTokenCache(): void {
  tokenCache.clear();
}

/** Recursively sort object keys; arrays keep their order. */
export function canonicalize(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(canonicalize);
  if (value && typeof value === 'object') {
    const out: Record<string, unknown> = {};
    for (const key of Object.keys(value as Record<string, unknown>).sort()) {
      out[key] = canonicalize((value as Record<string, unknown>)[key]);
    }
    return out;
  }
  return value;
}

export function clickPesaChecksum(payload: Record<string, unknown>, key: string): Promise<string> {
  const { checksum: _c, checksumMethod: _m, ...rest } = payload;
  return hmacSha256Hex(JSON.stringify(canonicalize(rest)), key);
}

/** ClickPesa wants the country code first and no plus sign: 255712345678. */
export function clickPesaPhone(phone: string): string {
  const digits = phone.replace(/[^0-9]/g, '');
  if (digits.startsWith('0') && digits.length === 10) return `255${digits.slice(1)}`;
  return digits;
}

/** An alphanumeric reference of at most 20 characters. */
export function assertOrderReference(reference: string): void {
  if (!/^[A-Za-z0-9]{1,20}$/.test(reference)) {
    throw new ProviderError(
      'clickpesa',
      'orderReference must be alphanumeric, at most 20 characters',
    );
  }
}

export function mapClickPesaStatus(raw: unknown): 'pending' | 'succeeded' | 'failed' | 'cancelled' {
  const value = String(raw ?? '').toUpperCase();
  if (value === 'SUCCESS' || value === 'SETTLED') return 'succeeded';
  if (value === 'FAILED') return 'failed';
  if (value === 'REFUNDED' || value === 'REVERSED') return 'cancelled';
  return 'pending';
}

export class ClickPesaClient {
  private readonly baseUrl: string;
  private readonly config: ClickPesaConfig;

  constructor(config: ClickPesaConfig) {
    this.config = config;
    this.baseUrl = (config.baseUrl ?? CLICKPESA_DEFAULT_BASE_URL).replace(/\/$/, '');
  }

  private options() {
    return {
      fetchImpl: this.config.fetchImpl,
      sleep: this.config.sleep,
      requestId: this.config.requestId,
    };
  }

  private now(): number {
    return this.config.now ? this.config.now() : Date.now();
  }

  async token(): Promise<string> {
    const cacheKey = `${this.baseUrl}|${this.config.clientId}`;
    const cached = tokenCache.get(cacheKey);
    if (cached && cached.expiresAt > this.now()) return cached.token;

    const { data } = await requestJson<{ success?: boolean; token?: string }>(
      'clickpesa',
      `${this.baseUrl}/generate-token`,
      {
        method: 'POST',
        headers: {
          'client-id': this.config.clientId,
          'api-key': this.config.apiKey,
          accept: 'application/json',
        },
      },
      this.options(),
    );
    const raw = typeof data?.token === 'string' ? data.token.trim() : '';
    if (!raw) throw new ProviderError('clickpesa', 'ClickPesa returned no token');
    const token = /^bearer\s/i.test(raw) ? raw : `Bearer ${raw}`;
    // Valid for an hour; renew five minutes early.
    tokenCache.set(cacheKey, { token, expiresAt: this.now() + 55 * 60_000 });
    return token;
  }

  private async post<T>(path: string, body: Record<string, unknown>): Promise<T> {
    const payload = this.config.checksumKey
      ? { ...body, checksum: await clickPesaChecksum(body, this.config.checksumKey) }
      : body;
    const { data } = await requestJson<T>(
      'clickpesa',
      `${this.baseUrl}${path}`,
      {
        method: 'POST',
        headers: {
          authorization: await this.token(),
          'content-type': 'application/json',
          accept: 'application/json',
        },
        body: JSON.stringify(payload),
      },
      this.options(),
    );
    return data;
  }

  /** Sends a USSD push to the payer's phone. */
  async initiateUssdPush(input: {
    amount: number;
    currency: string;
    phone: string;
    orderReference: string;
  }): Promise<{
    id: string;
    status: ClickPesaPaymentStatus;
    orderReference: string;
    channel?: string;
  }> {
    assertOrderReference(input.orderReference);
    if (input.currency !== 'TZS') {
      throw new ProviderError('clickpesa', 'ClickPesa mobile money collects TZS only');
    }
    const data = await this.post<Record<string, unknown>>('/payments/initiate-ussd-push-request', {
      amount: String(Math.round(input.amount)),
      currency: 'TZS',
      orderReference: input.orderReference,
      phoneNumber: clickPesaPhone(input.phone),
    });
    return {
      id: String(data.id ?? ''),
      status: String(data.status ?? 'PROCESSING').toUpperCase() as ClickPesaPaymentStatus,
      orderReference: String(data.orderReference ?? input.orderReference),
      channel: typeof data.channel === 'string' ? data.channel : undefined,
    };
  }

  /** The payment's current status, straight from ClickPesa. */
  async queryPayment(
    orderReference: string,
  ): Promise<{
    status: 'pending' | 'succeeded' | 'failed' | 'cancelled';
    amount: number | null;
  } | null> {
    const { data } = await requestJson<unknown>(
      'clickpesa',
      `${this.baseUrl}/payments/${encodeURIComponent(orderReference)}`,
      {
        method: 'GET',
        headers: { authorization: await this.token(), accept: 'application/json' },
      },
      this.options(),
    );
    const rows = Array.isArray(data) ? data : data ? [data] : [];
    if (rows.length === 0) return null;
    // A reference can carry several attempts; a success anywhere wins.
    const mapped = rows.map((row) => {
      const r = row as Record<string, unknown>;
      return {
        status: mapClickPesaStatus(r.status),
        amount: Number(r.collectedAmount ?? NaN),
      };
    });
    const winner =
      mapped.find((m) => m.status === 'succeeded') ??
      mapped.find((m) => m.status === 'pending') ??
      mapped[0];
    return { status: winner.status, amount: Number.isFinite(winner.amount) ? winner.amount : null };
  }

  async createMobileMoneyPayout(input: {
    amount: number;
    currency: string;
    phone: string;
    orderReference: string;
  }): Promise<{ id: string; status: 'pending' | 'succeeded' | 'failed' }> {
    assertOrderReference(input.orderReference);
    const data = await this.post<Record<string, unknown>>('/payouts/create-mobile-money-payout', {
      amount: Math.round(input.amount),
      currency: input.currency === 'USD' ? 'USD' : 'TZS',
      orderReference: input.orderReference,
      phoneNumber: clickPesaPhone(input.phone),
    });
    const status = String(data.status ?? 'AUTHORIZED').toUpperCase();
    return {
      id: String(data.id ?? input.orderReference),
      // SUCCESS means "initiated successfully"; final failure arrives later as
      // PAYOUT REFUNDED / PAYOUT REVERSED.
      status: status === 'REFUNDED' || status === 'REVERSED' ? 'failed' : 'pending',
    };
  }

  /**
   * Webhooks carry the same checksum as requests. Where ClickPesa puts it is
   * not documented, so both the envelope and `data` are checked.
   */
  async verifyWebhookChecksum(payload: Record<string, unknown>): Promise<boolean> {
    const key = this.config.checksumKey;
    if (!key) return false;
    const candidates: Record<string, unknown>[] = [payload];
    if (payload.data && typeof payload.data === 'object') {
      candidates.push(payload.data as Record<string, unknown>);
    }
    for (const candidate of candidates) {
      const provided = candidate.checksum;
      if (typeof provided !== 'string' || !provided) continue;
      const expected = await clickPesaChecksum(candidate, key);
      if (constantTimeEqual(provided.toLowerCase(), expected)) return true;
    }
    return false;
  }
}
