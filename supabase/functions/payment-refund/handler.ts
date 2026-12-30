/**
 * payment-refund — staff record a refund. Snippe has no refund API, so this
 * books the refund (clawbacks from the driver and platform) and leaves it
 * 'processing'. Staff then send the money and mark it paid with the transfer
 * reference (admin_complete_refund), or cancel it (admin_fail_refund).
 */
import { type AuthDeps, defaultAuthDeps, requireAdmin } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient, userClient } from '../_shared/db.ts';
import { NotFoundError, ValidationError } from '../_shared/errors.ts';
import {
  checkIdempotencyKey,
  getIdempotencyKey,
  hashRequest,
  type IdempotencyStore,
  storeIdempotencyKey,
  SupabaseIdempotencyStore,
} from '../_shared/idempotency.ts';
import { success } from '../_shared/response.ts';
import { parseJsonBody, refundSchema } from '../_shared/validation.ts';
import type { RequestContext } from '../_shared/types/index.ts';

export interface PaymentRefundDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  userClient?: (jwt: string) => SupabaseClient;
  idempotency?: IdempotencyStore;
}

export async function handle(
  req: Request,
  _ctx: RequestContext,
  deps: PaymentRefundDeps = {},
): Promise<Response> {
  const auth = await requireAdmin(req, 'process_refunds', deps.auth ?? defaultAuthDeps());
  const body = await parseJsonBody(req, refundSchema);
  const idempotencyKey = getIdempotencyKey(req);
  if (!idempotencyKey) throw new ValidationError('X-Idempotency-Key header is required');

  const service = deps.service ?? serviceClient();
  const store = deps.idempotency ?? new SupabaseIdempotencyStore(service);
  const scope = 'payment-refund';
  const cached = await checkIdempotencyKey(idempotencyKey, scope, store);
  if (cached) return success(cached.response);

  // The database checks the charge, the amount left to refund and the caller.
  const client = deps.userClient ? deps.userClient(auth.token) : userClient(auth.token);
  const { data: refundPaymentId, error: refundError } = await client.rpc('payment_refund', {
    p_payment_id: body.payment_id,
    p_refund_amount: body.amount,
    p_refund_type: body.refund_type,
    p_reason: body.reason,
  });
  if (refundError) throw refundError;

  const { data: refund, error: rowError } = await service
    .from('refunds')
    .select('id')
    .eq('refund_payment_id', refundPaymentId)
    .maybeSingle();
  if (rowError) throw rowError;
  if (!refund) throw new NotFoundError('Refund row not found');

  const response = {
    refund_id: refund.id,
    refund_payment_id: refundPaymentId,
    status: 'processing' as const,
  };
  await storeIdempotencyKey(idempotencyKey, scope, response, await hashRequest(body), store);
  return success(response, 201);
}
