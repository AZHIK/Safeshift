/**
 * One interface over every payment gateway, so the Edge Functions never
 * branch on a provider name. Which gateway is used is data: the
 * payment_providers row that is active (and default) for the country.
 *
 * Adding a gateway: write its client in providers/, add an adapter here, and
 * register its code in `paymentGateway()`.
 */
import { ProviderError, ValidationError } from './errors.ts';
import {
  clickPesaClient,
  flutterwaveClient,
  selcomClient,
  snippeClient,
} from './provider_factory.ts';
import { type ClickPesaClient, mapClickPesaStatus } from './providers/clickpesa.ts';
import type { FlutterwaveClient } from './providers/flutterwave.ts';
import type { SelcomClient } from './providers/selcom.ts';
import { mapSnippeStatus, type SnippeClient } from './providers/snippe.ts';
import type { SupabaseClient } from './db.ts';
import type { RefundResult } from './types/index.ts';
import { parseFlutterwaveWebhook, parseSelcomWebhook } from './webhooks.ts';

export const GATEWAY_CODES = ['selcom', 'flutterwave', 'clickpesa', 'snippe'] as const;
export type GatewayCode = (typeof GATEWAY_CODES)[number];

export type TerminalStatus = 'succeeded' | 'failed' | 'cancelled';
export type GatewayStatus = 'pending' | TerminalStatus;

export interface CollectInput {
  amount: number;
  currency: string;
  phone: string;
  /** Ours, alphanumeric, at most 20 characters, unique per attempt. */
  orderReference: string;
  description: string;
  customer: { name: string | null; email: string | null };
}

export interface CollectResult {
  provider_reference: string;
  status: GatewayStatus;
  redirect_url: string | null;
}

export interface PayoutInput {
  amount: number;
  currency: string;
  phone: string;
  orderReference: string;
  recipientName: string;
  description: string;
}

export interface PayoutResult {
  provider_reference: string;
  status: 'pending' | 'succeeded' | 'failed';
}

export interface GatewayEvent {
  kind: 'payment' | 'payout' | 'refund';
  eventType: string;
  eventId: string;
  /** The gateway's id for the transaction, as returned by collect(). */
  providerReference: string | null;
  /** Our order reference, when the gateway echoes it. */
  orderReference: string | null;
  status: GatewayStatus;
  amount: number | null;
  failureReason: string | null;
}

export interface PaymentGateway {
  readonly code: GatewayCode;
  collect(input: CollectInput): Promise<CollectResult>;
  verifyWebhook(
    headers: Headers,
    rawBody: string,
    payload: Record<string, unknown>,
  ): Promise<boolean>;
  parseWebhook(payload: Record<string, unknown>): GatewayEvent;
  /**
   * Asks the gateway for the transaction's real status. Used before money is
   * credited, so a forged or replayed webhook alone cannot credit anything.
   */
  confirm?(providerReference: string): Promise<GatewayStatus>;
  /** The same check for a payout, so a lost webhook cannot leave it open. */
  confirmPayout?(providerReference: string): Promise<PayoutResult['status']>;
  refund?(providerReference: string, amount: number, reason: string): Promise<RefundResult>;
  payout?(input: PayoutInput): Promise<PayoutResult>;
}

/** An alphanumeric reference of 20 characters: a 2-letter prefix + 18 hex. */
export function orderReference(
  prefix: 'PY' | 'TU' | 'PO' | 'WD',
  id: string = crypto.randomUUID(),
): string {
  return `${prefix}${id.replace(/-/g, '').slice(0, 18).toUpperCase()}`;
}

export function webhookUrl(code: GatewayCode): string | undefined {
  const base =
    Deno.env.get('PAYMENT_WEBHOOK_BASE_URL') ??
    (Deno.env.get('SUPABASE_URL') ? `${Deno.env.get('SUPABASE_URL')}/functions/v1` : undefined);
  return base ? `${base.replace(/\/$/, '')}/payment-webhook/${code}` : undefined;
}

function str(value: unknown): string | null {
  return typeof value === 'string' && value.trim() ? value.trim() : null;
}

// ---------------------------------------------------------------------------
// ClickPesa
// ---------------------------------------------------------------------------
export class ClickPesaGateway implements PaymentGateway {
  readonly code = 'clickpesa' as const;
  constructor(private readonly client: ClickPesaClient) {}

  async collect(input: CollectInput): Promise<CollectResult> {
    const result = await this.client.initiateUssdPush({
      amount: input.amount,
      currency: input.currency,
      phone: input.phone,
      orderReference: input.orderReference,
    });
    const status = mapClickPesaStatus(result.status);
    // ClickPesa is queried by orderReference, so that is the provider reference.
    return {
      provider_reference: result.orderReference,
      status: status === 'cancelled' ? 'failed' : status,
      redirect_url: null,
    };
  }

  verifyWebhook(_headers: Headers, _rawBody: string, payload: Record<string, unknown>) {
    return this.client.verifyWebhookChecksum(payload);
  }

  parseWebhook(payload: Record<string, unknown>): GatewayEvent {
    const event = (str(payload.event) ?? 'UNKNOWN').toUpperCase();
    const data = (payload.data ?? {}) as Record<string, unknown>;
    const ref = str(data.orderReference);
    const kind: GatewayEvent['kind'] = event.startsWith('PAYOUT') ? 'payout' : 'payment';
    let status: GatewayStatus;
    if (event === 'PAYMENT RECEIVED') status = 'succeeded';
    else if (event === 'PAYMENT FAILED') status = 'failed';
    else if (event === 'PAYOUT REFUNDED' || event === 'PAYOUT REVERSED') status = 'failed';
    else if (event === 'PAYOUT INITIATED') status = 'pending';
    else status = mapClickPesaStatus(data.status);
    const amount = Number(data.collectedAmount ?? data.amount ?? NaN);
    return {
      kind,
      eventType: event,
      // ClickPesa sends no event id: transaction id + event is unique.
      eventId: `${event}:${str(data.id) ?? ref ?? 'unknown'}`,
      providerReference: ref,
      orderReference: ref,
      status,
      amount: Number.isFinite(amount) ? amount : null,
      failureReason: status === 'failed' ? (str(data.message) ?? event.toLowerCase()) : null,
    };
  }

  async confirm(providerReference: string): Promise<GatewayStatus> {
    const result = await this.client.queryPayment(providerReference);
    return result?.status ?? 'pending';
  }

  async payout(input: PayoutInput): Promise<PayoutResult> {
    const result = await this.client.createMobileMoneyPayout(input);
    return { provider_reference: input.orderReference, status: result.status };
  }
}

// ---------------------------------------------------------------------------
// Snippe
// ---------------------------------------------------------------------------
export class SnippeGateway implements PaymentGateway {
  readonly code = 'snippe' as const;
  constructor(private readonly client: SnippeClient) {}

  async collect(input: CollectInput): Promise<CollectResult> {
    const result = await this.client.createMobilePayment({
      amount: input.amount,
      currency: input.currency,
      phone: input.phone,
      orderReference: input.orderReference,
      customer: input.customer,
      webhookUrl: webhookUrl('snippe'),
    });
    return {
      provider_reference: result.reference,
      status: result.status === 'cancelled' ? 'failed' : result.status,
      redirect_url: null,
    };
  }

  verifyWebhook(headers: Headers, rawBody: string) {
    return this.client.verifyWebhookSignature(headers, rawBody);
  }

  parseWebhook(payload: Record<string, unknown>): GatewayEvent {
    // 2026-01-25 envelope { id, type, data }; legacy 2026-01-01 is flat { event, ... }.
    const type = (str(payload.type) ?? str(payload.event) ?? 'unknown').toLowerCase();
    const data = (
      payload.data && typeof payload.data === 'object' ? payload.data : payload
    ) as Record<string, unknown>;
    const ref = str(data.reference);
    const metadata = (data.metadata ?? {}) as Record<string, unknown>;
    const amountValue =
      data.amount && typeof data.amount === 'object'
        ? Number((data.amount as Record<string, unknown>).value)
        : Number(data.amount);
    const status = mapSnippeStatus(data.status ?? type.split('.')[1]);
    return {
      kind: type.startsWith('payout') ? 'payout' : 'payment',
      eventType: type,
      eventId: str(payload.id) ?? `${type}:${ref ?? 'unknown'}:${status}`,
      providerReference: ref,
      orderReference: str(metadata.order_reference),
      status,
      amount: Number.isFinite(amountValue) ? amountValue : null,
      failureReason:
        status === 'pending' || status === 'succeeded' ? null : (str(data.failure_reason) ?? type),
    };
  }

  async confirm(providerReference: string): Promise<GatewayStatus> {
    return (await this.client.getPayment(providerReference)).status;
  }

  confirmPayout(providerReference: string): Promise<PayoutResult['status']> {
    return this.client.getPayout(providerReference);
  }

  payout(input: PayoutInput): Promise<PayoutResult> {
    return this.client
      .sendMobilePayout({
        amount: input.amount,
        phone: input.phone,
        recipientName: input.recipientName,
        orderReference: input.orderReference,
        narration: input.description,
        webhookUrl: webhookUrl('snippe'),
      })
      .then((r) => ({ provider_reference: r.reference, status: r.status }));
  }
}

// ---------------------------------------------------------------------------
// Selcom and Flutterwave: the existing clients behind the same interface
// ---------------------------------------------------------------------------
export class SelcomGateway implements PaymentGateway {
  readonly code = 'selcom' as const;
  constructor(private readonly client: SelcomClient) {}

  async collect(input: CollectInput): Promise<CollectResult> {
    return await this.client.initiatePayment(
      input.amount,
      input.currency,
      input.phone,
      input.orderReference,
      input.description,
    );
  }

  verifyWebhook(headers: Headers, rawBody: string) {
    return this.client.verifyWebhookSignature(headers, rawBody);
  }

  parseWebhook(payload: Record<string, unknown>): GatewayEvent {
    const event = parseSelcomWebhook(payload);
    return {
      kind: event.eventType.toLowerCase().includes('refund') ? 'refund' : 'payment',
      eventType: event.eventType,
      eventId: event.eventId ?? `${event.eventType}:${event.providerReference}:${event.status}`,
      providerReference: event.providerReference,
      orderReference: null,
      status: event.status,
      amount: event.amount,
      failureReason: event.status === 'failed' ? 'provider reported failure' : null,
    };
  }

  async confirm(providerReference: string): Promise<GatewayStatus> {
    return (await this.client.verifyPayment(providerReference)).status;
  }

  refund(providerReference: string, amount: number, reason: string) {
    return this.client.refundPayment(providerReference, amount, reason);
  }

  payout(input: PayoutInput): Promise<PayoutResult> {
    return this.client.initiatePayout(
      input.amount,
      input.currency,
      input.phone,
      input.orderReference,
      input.description,
    );
  }
}

export class FlutterwaveGateway implements PaymentGateway {
  readonly code = 'flutterwave' as const;
  constructor(private readonly client: FlutterwaveClient) {}

  async collect(input: CollectInput): Promise<CollectResult> {
    return await this.client.initiatePayment(
      input.amount,
      input.currency,
      input.phone,
      input.orderReference,
      input.description,
    );
  }

  verifyWebhook(headers: Headers, rawBody: string) {
    return this.client.verifyWebhookSignature(headers, rawBody);
  }

  parseWebhook(payload: Record<string, unknown>): GatewayEvent {
    const event = parseFlutterwaveWebhook(payload);
    const data = (payload.data ?? payload) as Record<string, unknown>;
    return {
      kind: event.eventType.toLowerCase().includes('refund') ? 'refund' : 'payment',
      eventType: event.eventType,
      eventId: event.eventId ?? `${event.eventType}:${event.providerReference}:${event.status}`,
      providerReference: event.providerReference,
      orderReference: str(data.tx_ref),
      status: event.status,
      amount: event.amount,
      failureReason: event.status === 'failed' ? 'provider reported failure' : null,
    };
  }

  async confirm(providerReference: string): Promise<GatewayStatus> {
    return (await this.client.verifyPayment(providerReference)).status;
  }

  refund(providerReference: string, amount: number, reason: string) {
    return this.client.refundPayment(providerReference, amount, reason);
  }

  payout(input: PayoutInput): Promise<PayoutResult> {
    return this.client.initiateTransfer(
      input.amount,
      input.currency,
      input.phone,
      input.orderReference,
      input.description,
    );
  }
}

export function isGatewayCode(code: string): code is GatewayCode {
  return (GATEWAY_CODES as readonly string[]).includes(code);
}

export async function paymentGateway(code: string, requestId?: string): Promise<PaymentGateway> {
  switch (code) {
    case 'clickpesa':
      return new ClickPesaGateway(await clickPesaClient(requestId));
    case 'snippe':
      return new SnippeGateway(await snippeClient(requestId));
    case 'selcom':
      return new SelcomGateway(await selcomClient(requestId));
    case 'flutterwave':
      return new FlutterwaveGateway(await flutterwaveClient(requestId));
    default:
      throw new ValidationError(`Payment provider ${code} is not supported`);
  }
}

/** An error with the gateway's own explanation, for staff to act on. */
export function gatewayErrorReason(error: unknown): string {
  if (!(error instanceof Error)) return 'gateway_error';
  const details = (error as { details?: { provider_message?: unknown } }).details;
  const reason = typeof details?.provider_message === 'string' ? details.provider_message : '';
  return (reason ? `${error.message}: ${reason}` : error.message).slice(0, 500);
}

/**
 * True when the gateway definitely refused a request, so no money moved.
 * Timeouts, outages and conflicts are not: the request may have gone through.
 */
export function isDefiniteRejection(error: unknown): boolean {
  if (!(error instanceof ProviderError)) return false;
  const details = error.details as
    | {
        status?: number;
        provider_status?: string;
        provider_message?: string;
        earlier_try_uncertain?: boolean;
      }
    | undefined;
  if (details?.provider_status === 'payment_failed') return true;
  if (details?.earlier_try_uncertain) return false;
  if (/idempotency/i.test(details?.provider_message ?? '')) return false;
  const status = details?.status ?? 0;
  return status >= 400 && status < 500 && ![408, 409, 429].includes(status);
}

/**
 * Asks the gateway how a pending job payment ended and finishes it. Returns
 * 'pending' when the gateway has no final answer or cannot be reached.
 */
export async function settleJobPayment(
  service: SupabaseClient,
  gateway: PaymentGateway,
  payment: { id: string; provider_reference: string },
): Promise<GatewayStatus> {
  if (!gateway.confirm) return 'pending';
  let status: GatewayStatus;
  try {
    status = await gateway.confirm(payment.provider_reference);
  } catch {
    return 'pending';
  }
  if (status === 'pending') return status;
  const { error } = await service.rpc('job_pay_complete', {
    p_payment_id: payment.id,
    p_provider_reference: payment.provider_reference,
    p_provider_status: status,
  });
  if (error) throw error;
  return status;
}

export function requireRefunds(gateway: PaymentGateway): NonNullable<PaymentGateway['refund']> {
  if (!gateway.refund) {
    throw new ProviderError(
      gateway.code,
      `${gateway.code} has no refund API; complete the refund manually`,
    );
  }
  return gateway.refund.bind(gateway);
}

export function requirePayouts(gateway: PaymentGateway): NonNullable<PaymentGateway['payout']> {
  if (!gateway.payout) {
    throw new ProviderError(gateway.code, `${gateway.code} does not support payouts`);
  }
  return gateway.payout.bind(gateway);
}
