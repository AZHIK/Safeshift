/**
 * wallet-withdraw-status — the app asks how a withdrawal is going. Status is
 * moved on by wallet-withdraw-initiate and payment-webhook/<code>.
 */
import { type AuthDeps, defaultAuthDeps, requireUser } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient } from '../_shared/db.ts';
import { ForbiddenError, NotFoundError } from '../_shared/errors.ts';
import { success } from '../_shared/response.ts';
import { parseJsonBody, walletWithdrawStatusSchema } from '../_shared/validation.ts';
import type { RequestContext } from '../_shared/types/index.ts';

export interface WalletWithdrawStatusDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
}

export async function handle(
  req: Request,
  _ctx: RequestContext,
  deps: WalletWithdrawStatusDeps = {},
): Promise<Response> {
  const auth = await requireUser(req, [], deps.auth ?? defaultAuthDeps());
  const body = await parseJsonBody(req, walletWithdrawStatusSchema);
  const service = deps.service ?? serviceClient();

  const { data: row, error } = await service
    .from('wallet_withdrawals')
    .select('id, profile_id, created_by, status, amount, currency_code, failure_reason')
    .eq('id', body.withdrawal_id)
    .maybeSingle();
  if (error) throw error;
  if (!row) throw new NotFoundError('Withdrawal not found');
  if (row.created_by !== auth.userId && row.profile_id !== auth.userId) {
    throw new ForbiddenError('This withdrawal is not yours');
  }

  const finished = row.status === 'failed' || row.status === 'cancelled';
  return success({
    withdrawal_id: row.id,
    status: row.status,
    amount: Number(row.amount),
    currency_code: row.currency_code,
    failure_reason: finished ? row.failure_reason : null,
  });
}
