/**
 * payment-status — the customer app asks whether a job is paid and how the
 * latest mobile-money attempt is going. A pending attempt is re-checked with
 * the gateway, so a lost webhook does not leave a paid job unpaid.
 */
import { type AuthDeps, defaultAuthDeps, requireUser } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient } from '../_shared/db.ts';
import { ForbiddenError, NotFoundError } from '../_shared/errors.ts';
import {
  type PaymentGateway,
  paymentGateway,
  settleJobPayment,
} from '../_shared/payment_gateways.ts';
import { success } from '../_shared/response.ts';
import { parseJsonBody, paymentStatusSchema } from '../_shared/validation.ts';
import type { RequestContext } from '../_shared/types/index.ts';

export interface PaymentStatusDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  gateway?: (code: string) => Promise<PaymentGateway>;
}

/** Re-check with the gateway no sooner than this after the push. */
const RECHECK_AFTER_MS = 15_000;
/**
 * An attempt whose gateway answer was lost can still be approved for this long
 * (the prompt lifetime; payment-initiate and the database wait as long).
 */
const UNSENT_AFTER_MS = 10 * 60_000;

export async function handle(
  req: Request,
  ctx: RequestContext,
  deps: PaymentStatusDeps = {},
): Promise<Response> {
  const auth = await requireUser(req, [], deps.auth ?? defaultAuthDeps());
  const body = await parseJsonBody(req, paymentStatusSchema);
  const service = deps.service ?? serviceClient();

  const { data: job, error: jobError } = await service
    .from('jobs')
    .select('id, customer_id, payment_status')
    .eq('id', body.job_id)
    .maybeSingle();
  if (jobError) throw jobError;
  if (!job) throw new NotFoundError('Job not found');
  if (job.customer_id !== auth.userId) throw new ForbiddenError('You do not own this job');

  const reply = (paymentStatus: string, attemptStatus: string | null) =>
    success({ job_id: job.id, payment_status: paymentStatus, attempt_status: attemptStatus });

  if (job.payment_status !== 'pending') return reply(job.payment_status, null);

  const { data: attempt, error } = await service
    .from('payments')
    .select('id, provider_reference, provider_status, created_at, payment_providers(code)')
    .eq('job_id', job.id)
    .eq('payment_type', 'charge')
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle();
  if (error) throw error;
  if (!attempt) return reply('pending', null);
  if (attempt.provider_status !== 'pending') return reply('pending', attempt.provider_status);

  const age = Date.now() - new Date(attempt.created_at).getTime();
  const reference: string = attempt.provider_reference ?? '';
  if (!reference || reference.startsWith('init:')) {
    return reply('pending', age > UNSENT_AFTER_MS ? 'failed' : 'pending');
  }

  const provider = (attempt as Record<string, unknown>).payment_providers as {
    code?: string;
  } | null;
  if (!provider?.code || age < RECHECK_AFTER_MS) return reply('pending', 'pending');

  const gateway = deps.gateway
    ? await deps.gateway(provider.code)
    : await paymentGateway(provider.code, ctx.requestId);
  const status = await settleJobPayment(service, gateway, {
    id: attempt.id,
    provider_reference: reference,
  });
  return reply(status === 'succeeded' ? 'paid' : 'pending', status);
}
