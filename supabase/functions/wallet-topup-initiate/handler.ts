/**
 * wallet-topup-initiate — a driver (own wallet) or fleet owner (fleet_id
 * given: the fleet owner's wallet) loads money through the active gateway.
 * The wallet is credited when payment-webhook/<code> confirms the payment;
 * wallet-topup-status can re-check a top-up whose webhook went missing.
 */
import { type AuthDeps, defaultAuthDeps, requireUser } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient, userClient } from '../_shared/db.ts';
import { recordDeadLetter } from '../_shared/dead_letter.ts';
import { ValidationError } from '../_shared/errors.ts';
import { getIdempotencyKey } from '../_shared/idempotency.ts';
import {
  gatewayErrorReason,
  isDefiniteRejection,
  type PaymentGateway,
  paymentGateway,
} from '../_shared/payment_gateways.ts';
import { success } from '../_shared/response.ts';
import { parseJsonBody, walletTopupSchema } from '../_shared/validation.ts';
import type { RequestContext } from '../_shared/types/index.ts';

export interface WalletTopupDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  userClient?: (jwt: string) => SupabaseClient;
  gateway?: (code: string) => Promise<PaymentGateway>;
}

export async function handle(
  req: Request,
  ctx: RequestContext,
  deps: WalletTopupDeps = {},
): Promise<Response> {
  const auth = await requireUser(req, [], deps.auth ?? defaultAuthDeps());
  const body = await parseJsonBody(req, walletTopupSchema);
  const idempotencyKey = getIdempotencyKey(req);
  if (!idempotencyKey) throw new ValidationError('X-Idempotency-Key header is required');

  const service = deps.service ?? serviceClient();
  const client = deps.userClient ? deps.userClient(auth.token) : userClient(auth.token);

  // Checks who may top up which wallet, picks the gateway, and is idempotent
  // on (caller, key): a retry returns the same top-up.
  const { data, error } = await client.rpc('wallet_topup_create', {
    p_amount: body.amount,
    p_phone: body.phone,
    p_idempotency_key: idempotencyKey,
    p_provider_code: body.provider_code ?? null,
    p_fleet_id: body.fleet_id ?? null,
  });
  if (error) throw error;
  const row = (Array.isArray(data) ? data[0] : data) as
    | {
        topup_id: string;
        order_reference: string;
        provider_code: string;
        currency_code: string;
        amount: number;
      }
    | undefined;
  if (!row?.topup_id) throw new ValidationError('Top-up could not be created');

  const { data: topup, error: topupError } = await service
    .from('wallet_topups')
    .select('status, provider_reference')
    .eq('id', row.topup_id)
    .maybeSingle();
  if (topupError) throw topupError;
  if (topup && (topup.status !== 'pending' || topup.provider_reference)) {
    // Already sent to the gateway (a retried request): do not push again.
    return success({
      topup_id: row.topup_id,
      provider_code: row.provider_code,
      order_reference: row.order_reference,
      status: topup.status,
    });
  }

  let promptMayBeOut = false;
  try {
    const gateway = deps.gateway
      ? await deps.gateway(row.provider_code)
      : await paymentGateway(row.provider_code, ctx.requestId);
    const { data: profile } = await service
      .from('profiles')
      .select('full_name, email')
      .eq('id', auth.userId)
      .maybeSingle();

    promptMayBeOut = true;
    const result = await gateway.collect({
      amount: Number(row.amount),
      currency: row.currency_code,
      phone: body.phone,
      orderReference: row.order_reference,
      description: 'SafeShift wallet top-up',
      customer: { name: profile?.full_name ?? null, email: profile?.email ?? null },
    });
    if (result.status === 'failed') {
      promptMayBeOut = false;
      throw new ValidationError('The payment provider declined the top-up');
    }

    const { error: updateError } = await service
      .from('wallet_topups')
      .update({ provider_reference: result.provider_reference })
      .eq('id', row.topup_id)
      .eq('status', 'pending');
    if (updateError) throw updateError;

    return success(
      {
        topup_id: row.topup_id,
        provider_code: row.provider_code,
        order_reference: row.order_reference,
        status: 'pending',
        message: 'Approve the payment on your phone to finish the top-up.',
      },
      201,
    );
  } catch (error) {
    // After a timeout the prompt may still be approved: leave the top-up
    // pending for the webhook instead of calling a paid one failed.
    const uncertain = promptMayBeOut && !isDefiniteRejection(error);
    if (!uncertain) {
      await service.rpc('wallet_topup_complete', {
        p_topup_id: row.topup_id,
        p_provider_reference: '',
        p_status: 'failed',
        p_failure_reason: gatewayErrorReason(error),
      });
    }
    await recordDeadLetter(
      'wallet-topup-initiate',
      { topup_id: row.topup_id, provider_code: row.provider_code },
      error,
      4,
      service,
    );
    if (uncertain) {
      return success(
        {
          topup_id: row.topup_id,
          provider_code: row.provider_code,
          order_reference: row.order_reference,
          status: 'pending',
        },
        201,
      );
    }
    throw error;
  }
}
