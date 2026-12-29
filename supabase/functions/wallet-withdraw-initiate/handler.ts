/**
 * wallet-withdraw-initiate — a driver (own wallet) or fleet owner (fleet_id
 * given: the fleet wallet) withdraws to mobile money.
 *
 * 1. wallet_withdrawal_create (as the caller) checks the rules and holds the
 *    amount from the wallet. It is idempotent on (caller, key).
 * 2. The payout gateway is asked to send the money.
 * 3. The withdrawal finishes when the gateway says so, here or through
 *    payment-webhook/<code>. A failed transfer returns the money to the wallet.
 *
 * If the gateway refuses the transfer outright, the money goes straight back.
 * If the gateway call errors any other way, the transfer may or may not have left,
 * so the money stays held (status pending) for staff to resolve instead of
 * being returned automatically: returning it could pay the driver twice.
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
  requirePayouts,
} from '../_shared/payment_gateways.ts';
import { success } from '../_shared/response.ts';
import { parseJsonBody, walletWithdrawSchema } from '../_shared/validation.ts';
import type { RequestContext } from '../_shared/types/index.ts';

export interface WalletWithdrawDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  userClient?: (jwt: string) => SupabaseClient;
  gateway?: (code: string) => Promise<PaymentGateway>;
}

interface CreatedRow {
  withdrawal_id: string;
  order_reference: string;
  provider_code: string;
  currency_code: string;
  amount: number;
  status: string;
}

async function finish(
  service: SupabaseClient,
  id: string,
  status: 'succeeded' | 'failed',
  reference: string,
  reason: string | null,
): Promise<string> {
  const { data, error } = await service.rpc('wallet_withdrawal_complete', {
    p_withdrawal_id: id,
    p_provider_reference: reference,
    p_status: status,
    p_failure_reason: reason,
  });
  if (error) throw error;
  return String(data ?? status);
}

export async function handle(
  req: Request,
  ctx: RequestContext,
  deps: WalletWithdrawDeps = {},
): Promise<Response> {
  const auth = await requireUser(req, [], deps.auth ?? defaultAuthDeps());
  const body = await parseJsonBody(req, walletWithdrawSchema);
  const idempotencyKey = getIdempotencyKey(req);
  if (!idempotencyKey) throw new ValidationError('X-Idempotency-Key header is required');

  const service = deps.service ?? serviceClient();
  const client = deps.userClient ? deps.userClient(auth.token) : userClient(auth.token);

  const { data, error } = await client.rpc('wallet_withdrawal_create', {
    p_amount: body.amount,
    p_phone: body.phone,
    p_idempotency_key: idempotencyKey,
    p_provider_code: body.provider_code ?? null,
    p_fleet_id: body.fleet_id ?? null,
  });
  if (error) throw error;
  const row = (Array.isArray(data) ? data[0] : data) as CreatedRow | undefined;
  if (!row?.withdrawal_id) throw new ValidationError('Withdrawal could not be created');

  const { data: current, error: readError } = await service
    .from('wallet_withdrawals')
    .select('status, provider_reference, phone, recipient_name')
    .eq('id', row.withdrawal_id)
    .maybeSingle();
  if (readError) throw readError;
  if (!current) throw new ValidationError('Withdrawal could not be created');

  const reply = (status: string, code = 200) =>
    success(
      {
        withdrawal_id: row.withdrawal_id,
        order_reference: row.order_reference,
        provider_code: row.provider_code,
        amount: Number(row.amount),
        currency_code: row.currency_code,
        status,
      },
      code,
    );

  // A retried request: it was already sent (or finished). Never send twice.
  if (current.status !== 'pending' || current.provider_reference) {
    return reply(current.status);
  }

  // Nothing has left yet: a gateway that cannot be reached at all is a
  // clean failure, and the held money goes straight back.
  let send: NonNullable<PaymentGateway['payout']>;
  try {
    const gateway = deps.gateway
      ? await deps.gateway(row.provider_code)
      : await paymentGateway(row.provider_code, ctx.requestId);
    send = requirePayouts(gateway);
  } catch (error) {
    const reason = error instanceof Error ? error.message.slice(0, 500) : 'gateway_unavailable';
    const status = await finish(service, row.withdrawal_id, 'failed', '', reason);
    await recordDeadLetter(
      'wallet-withdraw-initiate',
      { withdrawal_id: row.withdrawal_id, provider_code: row.provider_code, stage: 'gateway' },
      error,
      4,
      service,
    );
    return reply(status);
  }

  try {
    const result = await send({
      amount: Number(row.amount),
      currency: row.currency_code,
      phone: current.phone,
      orderReference: row.order_reference,
      recipientName: current.recipient_name ?? 'SafeShift Driver',
      description: 'SafeShift wallet withdrawal',
    });

    if (result.status === 'failed') {
      const status = await finish(
        service,
        row.withdrawal_id,
        'failed',
        result.provider_reference ?? '',
        'The payment provider declined the transfer',
      );
      return reply(status);
    }

    const { data: marked, error: markError } = await service.rpc('wallet_withdrawal_mark_sent', {
      p_withdrawal_id: row.withdrawal_id,
      p_provider_reference: result.provider_reference,
    });
    if (markError) throw markError;

    if (result.status === 'succeeded') {
      const status = await finish(
        service,
        row.withdrawal_id,
        'succeeded',
        result.provider_reference,
        null,
      );
      return reply(status, 201);
    }
    return reply(String(marked ?? 'processing'), 201);
  } catch (error) {
    const refused = isDefiniteRejection(error);
    // Unknown outcome: keep the money held and flag it for staff.
    await recordDeadLetter(
      'wallet-withdraw-initiate',
      { withdrawal_id: row.withdrawal_id, provider_code: row.provider_code, stage: 'payout' },
      error,
      4,
      service,
    );
    if (refused) {
      return reply(
        await finish(service, row.withdrawal_id, 'failed', '', gatewayErrorReason(error)),
      );
    }
    return reply('pending');
  }
}
