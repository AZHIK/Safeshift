/**
 * payment-webhook/<code> — one webhook endpoint for every gateway.
 *
 *   https://<project>.supabase.co/functions/v1/payment-webhook/clickpesa
 *   https://<project>.supabase.co/functions/v1/payment-webhook/snippe
 *   (also /selcom and /flutterwave; ?provider=<code> works too)
 *
 * Order of work:
 * 1. Verify the signature (or ClickPesa checksum) before touching the database.
 * 2. Find what the event is about: a job payment, a wallet top-up, or (for
 *    payout events) a driver wallet withdrawal.
 * 3. Record the raw event once (duplicate deliveries stop here).
 * 4. For a success, ask the gateway for the real status before money moves.
 * 5. Finish the payment (job_pay_complete) or top-up (wallet_topup_complete).
 *    A withdrawal finishes with wallet_withdrawal_complete; a failed transfer
 *    returns the held money to the wallet.
 */
import { serviceClient, type SupabaseClient } from '../_shared/db.ts';
import { ProviderUnavailableError, UnauthorizedError, ValidationError } from '../_shared/errors.ts';
import {
  type GatewayEvent,
  isGatewayCode,
  type PaymentGateway,
  paymentGateway,
} from '../_shared/payment_gateways.ts';
import { success } from '../_shared/response.ts';
import { insertWebhook, markWebhook } from '../_shared/webhooks.ts';
import type { RequestContext } from '../_shared/types/index.ts';

export interface PaymentWebhookDeps {
  service?: SupabaseClient;
  gateway?: (code: string) => Promise<PaymentGateway>;
  insertEvent?: typeof insertWebhook;
  markEvent?: typeof markWebhook;
}

interface Target {
  type: 'payment' | 'topup' | 'refund' | 'withdrawal';
  id: string;
  providerId: string;
  amount: number;
}

export function gatewayCodeFrom(req: Request): string {
  const url = new URL(req.url);
  const fromQuery = url.searchParams.get('provider');
  if (fromQuery) return fromQuery.trim().toLowerCase();
  const segments = url.pathname.split('/').filter(Boolean);
  const index = segments.lastIndexOf('payment-webhook');
  return (index >= 0 ? (segments[index + 1] ?? '') : '').trim().toLowerCase();
}

async function findTarget(service: SupabaseClient, event: GatewayEvent): Promise<Target | null> {
  // References go into a PostgREST filter: accept only plain identifiers.
  const refs = [event.providerReference, event.orderReference].filter(
    (value, i, all): value is string =>
      !!value && /^[A-Za-z0-9_:.-]{1,100}$/.test(value) && all.indexOf(value) === i,
  );
  if (refs.length === 0) return null;

  if (event.kind === 'payout') {
    for (const ref of refs) {
      const { data, error } = await service
        .from('wallet_withdrawals')
        .select('id, provider_id, amount')
        .or(`provider_reference.eq.${ref},order_reference.eq.${ref}`)
        .limit(1)
        .maybeSingle();
      if (error) throw error;
      if (data) {
        return {
          type: 'withdrawal',
          id: data.id,
          providerId: data.provider_id,
          amount: Number(data.amount),
        };
      }
    }
    // Otherwise a staff payout batch transfer: handled below without a target.
    return null;
  }

  if (event.kind === 'refund') {
    for (const ref of refs) {
      const { data, error } = await service
        .from('refunds')
        .select('id, amount, payment_id')
        .eq('provider_reference', ref)
        .maybeSingle();
      if (error) throw error;
      if (data) {
        const { data: original, error: originalError } = await service
          .from('payments')
          .select('provider_id')
          .eq('id', data.payment_id)
          .maybeSingle();
        if (originalError) throw originalError;
        return {
          type: 'refund',
          id: data.id,
          providerId: original?.provider_id ?? '',
          amount: Number(data.amount),
        };
      }
    }
    return null;
  }

  for (const ref of refs) {
    const { data, error } = await service
      .from('payments')
      .select('id, provider_id, amount')
      .eq('payment_type', 'charge')
      .or(`provider_reference.eq.${ref},metadata->>order_reference.eq.${ref}`)
      .limit(1)
      .maybeSingle();
    if (error) throw error;
    if (data) {
      return {
        type: 'payment',
        id: data.id,
        providerId: data.provider_id,
        amount: Number(data.amount),
      };
    }
  }

  for (const ref of refs) {
    const { data, error } = await service
      .from('wallet_topups')
      .select('id, provider_id, amount')
      .or(`provider_reference.eq.${ref},order_reference.eq.${ref}`)
      .limit(1)
      .maybeSingle();
    if (error) throw error;
    if (data) {
      return {
        type: 'topup',
        id: data.id,
        providerId: data.provider_id,
        amount: Number(data.amount),
      };
    }
  }
  return null;
}

async function anyProviderId(service: SupabaseClient, code: string): Promise<string | null> {
  const { data, error } = await service
    .from('payment_providers')
    .select('id')
    .eq('code', code)
    .order('is_active', { ascending: false })
    .limit(1)
    .maybeSingle();
  if (error) throw error;
  return data?.id ?? null;
}

export async function handle(
  req: Request,
  ctx: RequestContext,
  deps: PaymentWebhookDeps = {},
): Promise<Response> {
  if (req.method !== 'POST') throw new ValidationError('Webhooks must be POSTed');
  const code = gatewayCodeFrom(req);
  if (!isGatewayCode(code)) throw new ValidationError('Unknown payment provider in webhook URL');

  const service = deps.service ?? serviceClient();
  const gateway = deps.gateway
    ? await deps.gateway(code)
    : await paymentGateway(code, ctx.requestId);
  const rawBody = await req.text();

  let payload: Record<string, unknown>;
  try {
    const parsed = JSON.parse(rawBody);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
      throw new Error('not an object');
    }
    payload = parsed as Record<string, unknown>;
  } catch {
    throw new ValidationError('Webhook body must be a JSON object');
  }

  if (!(await gateway.verifyWebhook(req.headers, rawBody, payload))) {
    throw new UnauthorizedError(`Invalid ${code} webhook signature`);
  }

  const event = gateway.parseWebhook(payload);
  const target = await findTarget(service, event);
  const providerId = target?.providerId || (await anyProviderId(service, code));
  if (!providerId) throw new ValidationError(`${code} is not configured`);

  const insertEvent = deps.insertEvent ?? insertWebhook;
  const markEvent = deps.markEvent ?? markWebhook;
  const inserted = await insertEvent(service, {
    providerId,
    eventType: event.eventType,
    eventId: event.eventId,
    providerReference: event.providerReference ?? event.orderReference,
    payload,
    signatureHeader:
      req.headers.get('x-webhook-signature') ??
      req.headers.get('x-selcom-signature') ??
      req.headers.get('verif-hash') ??
      (typeof payload.checksum === 'string' ? 'checksum' : null),
  });
  if (inserted.duplicate) return success({ duplicate: true });

  try {
    if (event.kind === 'payout' && target?.type === 'withdrawal') {
      if (event.status === 'pending') {
        await markEvent(service, inserted.id, 'ignored', 'non_terminal_event');
        return success({ ignored: true, reason: 'non_terminal_event' });
      }
      const { data: finished, error } = await service.rpc('wallet_withdrawal_complete', {
        p_withdrawal_id: target.id,
        p_provider_reference: event.providerReference ?? '',
        p_status: event.status === 'succeeded' ? 'succeeded' : 'failed',
        p_failure_reason: event.status === 'succeeded' ? null : event.failureReason,
      });
      if (error) throw error;
      await markEvent(service, inserted.id, 'processed');
      return success({ withdrawal_id: target.id, status: String(finished ?? event.status) });
    }

    if (event.kind === 'payout') {
      // Payouts are marked completed when the gateway accepts them. A later
      // failure means the money came back to our balance: staff must review.
      if (event.status === 'failed' || event.status === 'cancelled') {
        await markEvent(
          service,
          inserted.id,
          'error',
          `payout failed at ${code}: ${event.failureReason ?? 'unknown'}; review the payout`,
        );
        return success({ recorded: true, review: true });
      }
      await markEvent(service, inserted.id, 'processed');
      return success({ recorded: true });
    }

    if (!target) {
      await markEvent(service, inserted.id, 'ignored', 'no_matching_payment_or_topup');
      return success({ ignored: true, reason: 'no_matching_payment_or_topup' });
    }

    if (event.status === 'pending') {
      await markEvent(service, inserted.id, 'ignored', 'non_terminal_event');
      return success({ ignored: true, reason: 'non_terminal_event' });
    }

    if (target.type === 'refund') {
      const rpc =
        event.status === 'succeeded'
          ? service.rpc('complete_refund', {
              p_refund_id: target.id,
              p_provider_reference: event.providerReference,
            })
          : service.rpc('reverse_failed_refund', {
              p_refund_id: target.id,
              p_reason: event.failureReason,
            });
      const { error } = await rpc;
      if (error) throw error;
      await markEvent(service, inserted.id, 'processed');
      return success({ refund_id: target.id, status: event.status });
    }

    let status = event.status;
    if (status === 'succeeded') {
      // Never credit on the webhook's word alone.
      const reference = event.providerReference ?? event.orderReference;
      const confirmed =
        gateway.confirm && reference ? await gateway.confirm(reference) : 'succeeded';
      if (confirmed === 'pending') {
        // Not a 200: the gateway must deliver this again, or a paid job stays
        // unpaid. The catch below records it as an error, which reopens it.
        throw new ProviderUnavailableError(code, 'provider_has_not_confirmed');
      }
      status = confirmed;
      if (
        status === 'succeeded' &&
        event.amount !== null &&
        Math.round(event.amount) < Math.round(target.amount)
      ) {
        await markEvent(
          service,
          inserted.id,
          'error',
          `amount ${event.amount} is less than expected ${target.amount}`,
        );
        return success({ review: true, reason: 'amount_mismatch' });
      }
    }

    if (target.type === 'payment') {
      const { error } = await service.rpc('job_pay_complete', {
        p_payment_id: target.id,
        p_provider_reference: event.providerReference ?? '',
        p_provider_status: status,
      });
      if (error) throw error;
    } else {
      const { error } = await service.rpc('wallet_topup_complete', {
        p_topup_id: target.id,
        p_provider_reference: event.providerReference ?? '',
        p_status: status,
        p_failure_reason: event.failureReason,
      });
      if (error) throw error;
    }

    await markEvent(service, inserted.id, 'processed');
    return success({ [target.type === 'payment' ? 'payment_id' : 'topup_id']: target.id, status });
  } catch (error) {
    await markEvent(
      service,
      inserted.id,
      'error',
      error instanceof Error ? error.message.slice(0, 2_000) : 'processing_failed',
    ).catch(() => undefined);
    throw error;
  }
}
