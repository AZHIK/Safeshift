/**
 * Snippe (https://docs.snippe.sh, API version 2026-01-25) — Tanzanian
 * mobile money collections and payouts.
 *
 * - Auth: `Authorization: Bearer snp_...` (an API key with the collection
 *   and disbursement scopes).
 * - Amounts are integers in TZS. Payments: at least 500. Payouts: at least 5,000.
 * - POST requests carry an `Idempotency-Key` (at most 30 characters).
 * - Webhooks: `X-Webhook-Signature` = hex HMAC-SHA256 of
 *   `${X-Webhook-Timestamp}.${raw body}` keyed with the webhook secret.
 *   Timestamps older than five minutes are refused (replay protection).
 * - No refund API.
 */
import { ProviderError } from '../errors.ts';
import {
  constantTimeEqual,
  type FetchLike,
  hmacSha256Hex,
  requestJson,
  type SleepLike,
} from './base.ts';

export interface SnippeConfig {
  apiKey: string;
  webhookSecret?: string;
  baseUrl?: string;
  fetchImpl?: FetchLike;
  sleep?: SleepLike;
  requestId?: string;
  now?: () => number;
}

export const SNIPPE_DEFAULT_BASE_URL = 'https://api.snippe.sh';
export const SNIPPE_WEBHOOK_TOLERANCE_SECONDS = 300;

/** 255XXXXXXXXX, the format Snippe's examples use. */
export function snippePhone(phone: string): string {
  const digits = phone.replace(/[^0-9]/g, '');
  if (digits.startsWith('0') && digits.length === 10) return `255${digits.slice(1)}`;
  if (/^[67]\d{8}$/.test(digits)) return `255${digits}`;
  return digits;
}

export function mapSnippeStatus(raw: unknown): 'pending' | 'succeeded' | 'failed' | 'cancelled' {
  const value = String(raw ?? '').toLowerCase();
  if (value === 'completed') return 'succeeded';
  if (value === 'failed') return 'failed';
  // A customer who declines the prompt, or lets it expire, is 'cancelled'.
  if (value === 'cancelled' || value === 'canceled') return 'cancelled';
  if (value === 'voided' || value === 'expired' || value === 'reversed') return 'cancelled';
  return 'pending';
}

function splitName(name: string | null | undefined): { firstname: string; lastname: string } {
  const parts = (name ?? '').trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return { firstname: 'SafeShift', lastname: 'Customer' };
  if (parts.length === 1) return { firstname: parts[0], lastname: parts[0] };
  return { firstname: parts[0], lastname: parts.slice(1).join(' ') };
}

export class SnippeClient {
  private readonly baseUrl: string;
  private readonly config: SnippeConfig;

  constructor(config: SnippeConfig) {
    this.config = config;
    this.baseUrl = (config.baseUrl ?? SNIPPE_DEFAULT_BASE_URL).replace(/\/$/, '');
  }

  private options() {
    return {
      fetchImpl: this.config.fetchImpl,
      sleep: this.config.sleep,
      requestId: this.config.requestId,
    };
  }

  private headers(idempotencyKey?: string): Record<string, string> {
    return {
      authorization: `Bearer ${this.config.apiKey}`,
      'content-type': 'application/json',
      accept: 'application/json',
      ...(idempotencyKey ? { 'idempotency-key': idempotencyKey.slice(0, 30) } : {}),
    };
  }

  async createMobilePayment(input: {
    amount: number;
    currency: string;
    phone: string;
    orderReference: string;
    customer: { name: string | null; email: string | null };
    webhookUrl?: string;
    metadata?: Record<string, string>;
  }): Promise<{ reference: string; status: 'pending' | 'succeeded' | 'failed' | 'cancelled' }> {
    if (input.currency !== 'TZS') {
      throw new ProviderError('snippe', 'Snippe collects TZS only');
    }
    const { firstname, lastname } = splitName(input.customer.name);
    const { data } = await requestJson<{ data?: Record<string, unknown> }>(
      'snippe',
      `${this.baseUrl}/v1/payments`,
      {
        method: 'POST',
        headers: this.headers(input.orderReference),
        body: JSON.stringify({
          payment_type: 'mobile',
          details: { amount: Math.round(input.amount), currency: 'TZS' },
          phone_number: snippePhone(input.phone),
          customer: {
            firstname,
            lastname,
            email: input.customer.email ?? 'payments@safeshift.app',
          },
          ...(input.webhookUrl ? { webhook_url: input.webhookUrl } : {}),
          metadata: { order_reference: input.orderReference, ...(input.metadata ?? {}) },
        }),
      },
      this.options(),
    );
    const payment = data?.data ?? {};
    const reference = typeof payment.reference === 'string' ? payment.reference : '';
    if (!reference) throw new ProviderError('snippe', 'Snippe returned no payment reference');
    return { reference, status: mapSnippeStatus(payment.status) };
  }

  async getPayment(
    reference: string,
  ): Promise<{ status: 'pending' | 'succeeded' | 'failed' | 'cancelled'; amount: number | null }> {
    const { data } = await requestJson<{ data?: Record<string, unknown> }>(
      'snippe',
      `${this.baseUrl}/v1/payments/${encodeURIComponent(reference)}`,
      { method: 'GET', headers: this.headers() },
      // Apps poll this: the next poll is the retry.
      { ...this.options(), maxRetries: 0 },
    );
    const payment = data?.data ?? {};
    const amount =
      payment.amount && typeof payment.amount === 'object'
        ? Number((payment.amount as Record<string, unknown>).value)
        : Number(payment.amount);
    return {
      status: mapSnippeStatus(payment.status),
      amount: Number.isFinite(amount) ? amount : null,
    };
  }

  async sendMobilePayout(input: {
    amount: number;
    phone: string;
    recipientName: string;
    orderReference: string;
    narration: string;
    webhookUrl?: string;
  }): Promise<{ reference: string; status: 'pending' | 'succeeded' | 'failed' }> {
    const { data } = await requestJson<{ data?: Record<string, unknown> }>(
      'snippe',
      `${this.baseUrl}/v1/payouts/send`,
      {
        method: 'POST',
        headers: this.headers(input.orderReference),
        body: JSON.stringify({
          amount: Math.round(input.amount),
          channel: 'mobile',
          recipient_phone: snippePhone(input.phone),
          recipient_name: input.recipientName,
          narration: input.narration,
          ...(input.webhookUrl ? { webhook_url: input.webhookUrl } : {}),
          metadata: { order_reference: input.orderReference },
        }),
      },
      this.options(),
    );
    const payout = data?.data ?? {};
    const status = mapSnippeStatus(payout.status);
    return {
      reference: String(payout.reference ?? input.orderReference),
      status: status === 'succeeded' ? 'succeeded' : status === 'pending' ? 'pending' : 'failed',
    };
  }

  /** A payout's real status. `reference` is the one sendMobilePayout returned. */
  async getPayout(reference: string): Promise<'pending' | 'succeeded' | 'failed'> {
    const { data } = await requestJson<{ data?: Record<string, unknown> }>(
      'snippe',
      `${this.baseUrl}/v1/payouts/${encodeURIComponent(reference)}`,
      { method: 'GET', headers: this.headers() },
      { ...this.options(), maxRetries: 0 },
    );
    const status = mapSnippeStatus(data?.data?.status);
    return status === 'cancelled' ? 'failed' : status;
  }

  async verifyWebhookSignature(headers: Headers, rawBody: string): Promise<boolean> {
    const secret = this.config.webhookSecret;
    if (!secret) return false;
    const signature = headers.get('x-webhook-signature');
    const timestamp = headers.get('x-webhook-timestamp');
    if (!signature || !timestamp || !/^\d+$/.test(timestamp)) return false;
    const nowSeconds = Math.floor((this.config.now ? this.config.now() : Date.now()) / 1000);
    if (Math.abs(nowSeconds - Number(timestamp)) > SNIPPE_WEBHOOK_TOLERANCE_SECONDS) return false;
    const expected = await hmacSha256Hex(`${timestamp}.${rawBody}`, secret);
    return constantTimeEqual(signature.trim().toLowerCase(), expected);
  }
}
