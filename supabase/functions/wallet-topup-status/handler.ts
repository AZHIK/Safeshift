/**
 * wallet-topup-status — the app asks how a top-up is going. A pending
 * top-up is re-checked with the gateway, so a lost webhook does not leave
 * the money uncredited.
 */
import { type AuthDeps, defaultAuthDeps, requireUser } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient } from '../_shared/db.ts';
import { ForbiddenError, NotFoundError } from '../_shared/errors.ts';
import { type PaymentGateway, paymentGateway } from '../_shared/payment_gateways.ts';
import { success } from '../_shared/response.ts';
import { parseJsonBody, walletTopupStatusSchema } from '../_shared/validation.ts';
import type { RequestContext } from '../_shared/types/index.ts';

export interface WalletTopupStatusDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  gateway?: (code: string) => Promise<PaymentGateway>;
}

/** Re-check with the gateway no sooner than this after the push. */
const RECHECK_AFTER_MS = 20_000;

export async function handle(
  req: Request,
  ctx: RequestContext,
  deps: WalletTopupStatusDeps = {},
): Promise<Response> {
  const auth = await requireUser(req, [], deps.auth ?? defaultAuthDeps());
  const body = await parseJsonBody(req, walletTopupStatusSchema);
  const service = deps.service ?? serviceClient();

  const { data: topup, error } = await service
    .from('wallet_topups')
    .select(
      'id, profile_id, created_by, status, amount, currency_code, provider_reference, order_reference, failure_reason, created_at, payment_providers(code)',
    )
    .eq('id', body.topup_id)
    .maybeSingle();
  if (error) throw error;
  if (!topup) throw new NotFoundError('Top-up not found');
  if (topup.created_by !== auth.userId && topup.profile_id !== auth.userId) {
    throw new ForbiddenError('This top-up is not yours');
  }

  let status: string = topup.status;
  const provider = (topup as Record<string, unknown>).payment_providers as { code?: string } | null;
  const reference = topup.provider_reference ?? topup.order_reference;
  const age = Date.now() - new Date(topup.created_at).getTime();

  if (status === 'pending' && provider?.code && reference && age > RECHECK_AFTER_MS) {
    const gateway = deps.gateway
      ? await deps.gateway(provider.code)
      : await paymentGateway(provider.code, ctx.requestId);
    if (gateway.confirm) {
      // The gateway being unreachable is not a failed top-up: ask again later.
      const confirmed = await gateway.confirm(reference).catch(() => 'pending' as const);
      if (confirmed !== 'pending') {
        const { data: finished, error: completeError } = await service.rpc(
          'wallet_topup_complete',
          {
            p_topup_id: topup.id,
            p_provider_reference: topup.provider_reference ?? '',
            p_status: confirmed,
            p_failure_reason: confirmed === 'succeeded' ? null : `provider reported ${confirmed}`,
          },
        );
        if (completeError) throw completeError;
        status = String(finished ?? confirmed);
      }
    }
  }

  return success({
    topup_id: topup.id,
    status,
    amount: Number(topup.amount),
    currency_code: topup.currency_code,
    failure_reason: status === 'pending' || status === 'succeeded' ? null : topup.failure_reason,
  });
}
