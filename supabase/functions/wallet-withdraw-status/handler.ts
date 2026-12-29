/**
 * wallet-withdraw-status — the app asks how a withdrawal is going. One the
 * gateway accepted is re-checked there, so a lost webhook does not leave it
 * open (which would also block the next withdrawal).
 */
import { type AuthDeps, defaultAuthDeps, requireUser } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient } from '../_shared/db.ts';
import { ForbiddenError, NotFoundError } from '../_shared/errors.ts';
import { type PaymentGateway, paymentGateway } from '../_shared/payment_gateways.ts';
import { success } from '../_shared/response.ts';
import { parseJsonBody, walletWithdrawStatusSchema } from '../_shared/validation.ts';
import type { RequestContext } from '../_shared/types/index.ts';

export interface WalletWithdrawStatusDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  gateway?: (code: string) => Promise<PaymentGateway>;
}

/** Re-check with the gateway no sooner than this after sending. */
const RECHECK_AFTER_MS = 20_000;

export async function handle(
  req: Request,
  ctx: RequestContext,
  deps: WalletWithdrawStatusDeps = {},
): Promise<Response> {
  const auth = await requireUser(req, [], deps.auth ?? defaultAuthDeps());
  const body = await parseJsonBody(req, walletWithdrawStatusSchema);
  const service = deps.service ?? serviceClient();

  const { data: row, error } = await service
    .from('wallet_withdrawals')
    .select(
      'id, profile_id, created_by, status, amount, currency_code, failure_reason, provider_reference, sent_at, payment_providers(code)',
    )
    .eq('id', body.withdrawal_id)
    .maybeSingle();
  if (error) throw error;
  if (!row) throw new NotFoundError('Withdrawal not found');
  if (row.created_by !== auth.userId && row.profile_id !== auth.userId) {
    throw new ForbiddenError('This withdrawal is not yours');
  }

  let status: string = row.status;
  let reason: string | null = row.failure_reason;
  const provider = (row as Record<string, unknown>).payment_providers as { code?: string } | null;
  const sentAt = row.sent_at ? new Date(row.sent_at).getTime() : Date.now();
  if (
    status === 'processing' &&
    provider?.code &&
    row.provider_reference &&
    Date.now() - sentAt > RECHECK_AFTER_MS
  ) {
    const gateway = deps.gateway
      ? await deps.gateway(provider.code)
      : await paymentGateway(provider.code, ctx.requestId);
    const confirmed = gateway.confirmPayout
      ? await gateway.confirmPayout(row.provider_reference).catch(() => 'pending' as const)
      : 'pending';
    if (confirmed !== 'pending') {
      reason = confirmed === 'failed' ? 'provider reported failed' : null;
      const { data: finished, error: completeError } = await service.rpc(
        'wallet_withdrawal_complete',
        {
          p_withdrawal_id: row.id,
          p_provider_reference: row.provider_reference,
          p_status: confirmed,
          p_failure_reason: reason,
        },
      );
      if (completeError) throw completeError;
      status = String(finished ?? confirmed);
    }
  }

  const finished = status === 'failed' || status === 'cancelled';
  return success({
    withdrawal_id: row.id,
    status,
    amount: Number(row.amount),
    currency_code: row.currency_code,
    failure_reason: finished ? reason : null,
  });
}
