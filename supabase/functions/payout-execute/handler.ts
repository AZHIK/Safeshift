import { type AuthDeps, defaultAuthDeps, requireAdmin } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient } from '../_shared/db.ts';
import { recordDeadLetter } from '../_shared/dead_letter.ts';
import { ConflictError, NotFoundError, ValidationError } from '../_shared/errors.ts';
import {
  checkIdempotencyKey,
  getIdempotencyKey,
  hashRequest,
  type IdempotencyStore,
  storeIdempotencyKey,
  SupabaseIdempotencyStore,
} from '../_shared/idempotency.ts';
import {
  gatewayErrorReason,
  isDefiniteRejection,
  paymentGateway,
  type PayoutInput,
  type PayoutResult,
  requirePayouts,
} from '../_shared/payment_gateways.ts';
import { success } from '../_shared/response.ts';
import { parseJsonBody, payoutSchema } from '../_shared/validation.ts';
import type { RequestContext } from '../_shared/types/index.ts';

export interface PayoutExecuteDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  idempotency?: IdempotencyStore;
  transfer?: (providerCode: string, input: PayoutInput) => Promise<PayoutResult>;
}

export async function handle(
  req: Request,
  ctx: RequestContext,
  deps: PayoutExecuteDeps = {},
): Promise<Response> {
  await requireAdmin(req, 'process_payouts', deps.auth ?? defaultAuthDeps());
  const body = await parseJsonBody(req, payoutSchema);
  const idempotencyKey = getIdempotencyKey(req);
  if (!idempotencyKey) throw new ValidationError('X-Idempotency-Key header is required');

  const service = deps.service ?? serviceClient();
  const store = deps.idempotency ?? new SupabaseIdempotencyStore(service);
  const scope = 'payout-execute';
  const cached = await checkIdempotencyKey(idempotencyKey, scope, store);
  if (cached) return success(cached.response);

  const { data: payout, error: payoutError } = await service
    .from('payouts')
    .select(
      'id, driver_id, net_amount, currency_code, status, payment_provider_id, provider_reference',
    )
    .eq('id', body.payout_id)
    .maybeSingle();
  if (payoutError) throw payoutError;
  if (!payout) throw new NotFoundError('Payout not found');
  // Finished, or already on its way: report it, never send it again.
  if (payout.status === 'completed' || payout.status === 'processing') {
    return success({
      payout_id: payout.id,
      status: payout.status,
      provider_reference: payout.provider_reference,
    });
  }
  if (['failed', 'cancelled'].includes(payout.status)) {
    throw new ValidationError(`Payout is ${payout.status}`);
  }
  // Checked before any money moves: the database also refuses on_hold →
  // processing, but only after the provider transfer would have been sent.
  if (payout.status === 'on_hold') {
    throw new ValidationError('Payout is on hold; release it before paying');
  }

  // Snippe sends every payout, also one first created for a retired gateway.
  const providerCode = 'snippe';

  // Where the money goes: the fleet's payout phone for a fleet payout (the
  // driver's earnings on that fleet's jobs), the driver's phone otherwise.
  const { data: destination, error: destinationError } = await service.rpc(
    'payout_destination_phone',
    {
      p_payout_id: payout.id,
    },
  );
  if (destinationError) throw destinationError;
  if (!destination) throw new ValidationError('Payout has no payout phone number');
  const { data: recipient } = await service
    .from('profiles')
    .select('full_name')
    .eq('id', payout.driver_id)
    .maybeSingle();
  const profile = { phone: String(destination), name: recipient?.full_name ?? 'SafeShift driver' };

  // Resolved first: a gateway that is not set up fails before anything is sent.
  const send = deps.transfer
    ? null
    : requirePayouts(await paymentGateway(providerCode, ctx.requestId));

  const finish = async (status: 'succeeded' | 'failed', reference: string, reason?: string) => {
    const { data, error } = await service.rpc('payout_finish', {
      p_payout_id: payout.id,
      p_status: status,
      p_provider_reference: reference,
      p_reason: reason ?? null,
    });
    if (error) throw error;
    return String(data ?? (status === 'succeeded' ? 'completed' : 'failed'));
  };

  // Only one request can take a pending payout, so it is never sent twice.
  const { data: reference, error: claimError } = await service.rpc('payout_claim', {
    p_payout_id: payout.id,
    p_provider_code: providerCode,
  });
  if (claimError) throw claimError;
  if (!reference) throw new ConflictError('This payout is already being sent');

  let result;
  try {
    const input = {
      amount: Number(payout.net_amount),
      currency: payout.currency_code,
      phone: profile.phone,
      orderReference: String(reference),
      recipientName: profile.name,
      description: 'SafeShift driver payout',
    };
    result = deps.transfer ? await deps.transfer(providerCode, input) : await send!(input);
  } catch (error) {
    await recordDeadLetter('payout-execute', { payout_id: payout.id }, error, 4, service);
    if (isDefiniteRejection(error)) {
      await finish('failed', '', gatewayErrorReason(error));
      throw error;
    }
    // The transfer may have gone through. It stays 'processing', which cannot
    // be sent again, until the gateway or a member of staff settles it.
    await service
      .from('payouts')
      .update({
        failure_reason: `No answer from ${providerCode}; waiting for its confirmation`,
      })
      .eq('id', payout.id)
      .eq('status', 'processing');
    return success({ payout_id: payout.id, status: 'processing', provider_reference: null });
  }

  if (result.status === 'failed') {
    await finish('failed', result.provider_reference, 'The payment provider declined the transfer');
    throw new ValidationError('Provider rejected the payout');
  }

  let status = 'processing';
  if (result.status === 'succeeded') {
    status = await finish('succeeded', result.provider_reference);
  } else {
    // The webhook may have finished it already; then there is nothing to add.
    const { error } = await service
      .from('payouts')
      .update({ provider_reference: result.provider_reference })
      .eq('id', payout.id)
      .eq('status', 'processing');
    if (error) {
      await recordDeadLetter('payout-execute', { payout_id: payout.id }, error, 1, service);
    }
  }

  const response = {
    payout_id: payout.id,
    status,
    provider_reference: result.provider_reference,
  };
  await storeIdempotencyKey(idempotencyKey, scope, response, await hashRequest(body), store);
  return success(response);
}
