/**
 * payment-webhook/snippe — where Snippe reports what happened.
 *
 *   https://<project>.supabase.co/functions/v1/payment-webhook/snippe
 *   (?provider=snippe works too)
 *
 * Order of work:
 * 1. Verify the signature before touching the database.
 * 2. Find what the event is about: a job payment, a wallet top-up, or (for
 *    payout events) a wallet withdrawal or a staff payout.
 * 3. Record the raw event once (duplicate deliveries stop here).
 * 4. For a success, ask the gateway for the real status before money moves.
 * 5. Finish the payment (job_pay_complete) or top-up (wallet_topup_complete).
 *    A withdrawal finishes with wallet_withdrawal_complete; a failed transfer
 *    returns the held money to the wallet. A payout finishes with
 *    payout_finish, which debits the wallet only on success.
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
  type: 'payment' | 'topup' | 'withdrawal' | 'payout';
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
    for (const ref of refs) {
      const { data, error } = await service
        .from('payouts')
        .select('id, payment_provider_id, net_amount')
        .or(`provider_reference.eq.${ref},order_reference.eq.${ref}`)
        .limit(1)
        .maybeSingle();
      if (error) throw error;
      if (data) {
        return {
          type: 'payout',
          id: data.id,
          providerId: data.payment_provider_id ?? '',
          amount: Number(data.net_amount),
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
    signatureHeader: req.headers.get('x-webhook-signature'),
  });
  if (inserted.duplicate) return success({ duplicate: true });

  try {
    if (event.kind === 'payout' && target) {
      if (event.status === 'pending') {
        await markEvent(service, inserted.id, 'ignored', 'non_terminal_event');
        return success({ ignored: true, reason: 'non_terminal_event' });
      }
      const delivered = event.status === 'succeeded';
      const outcome = {
        p_provider_reference: event.providerReference ?? '',
        p_status: delivered ? 'succeeded' : 'failed',
      };
      const reason = delivered ? null : event.failureReason;
      const { data: finished, error } =
        target.type === 'withdrawal'
          ? await service.rpc('wallet_withdrawal_complete', {
              p_withdrawal_id: target.id,
              ...outcome,
              p_failure_reason: reason,
            })
          : await service.rpc('payout_finish', {
              p_payout_id: target.id,
              ...outcome,
              p_reason: reason,
            });
      if (error) throw error;
      const status = String(finished ?? event.status);
      if (!delivered && (status === 'succeeded' || status === 'completed')) {
        // Sent back after it was confirmed: the driver has not been paid and
        // the wallet was debited. A person has to correct it.
        await markEvent(
          service,
          inserted.id,
          'error',
          `${target.type} ${target.id} was returned by ${code} after it was completed: ${reason ?? 'no reason given'}`,
        );
        return success({ recorded: true, review: true });
      }
      await markEvent(service, inserted.id, 'processed');
      return success({ [`${target.type}_id`]: target.id, status });
    }

    if (!target) {
      await markEvent(service, inserted.id, 'ignored', 'no_matching_payment_or_topup');
      return success({ ignored: true, reason: 'no_matching_payment_or_topup' });
    }

    if (event.status === 'pending') {
      await markEvent(service, inserted.id, 'ignored', 'non_terminal_event');
      return success({ ignored: true, reason: 'non_terminal_event' });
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
