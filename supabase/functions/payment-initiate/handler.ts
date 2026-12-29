/**
 * payment-initiate — the customer pays a job through whichever gateway is
 * active (and default) for the job's country. The gateway is chosen from
 * payment_providers, so switching provider is a console change, not an app
 * release. The payment finishes when the gateway's webhook arrives at
 * payment-webhook/<code>.
 */
import { type AuthDeps, defaultAuthDeps, requireUser } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient, userClient } from '../_shared/db.ts';
import { recordDeadLetter } from '../_shared/dead_letter.ts';
import { ForbiddenError, NotFoundError, ValidationError } from '../_shared/errors.ts';
import {
  checkIdempotencyKey,
  getIdempotencyKey,
  hashRequest,
  type IdempotencyStore,
  storeIdempotencyKey,
  SupabaseIdempotencyStore,
} from '../_shared/idempotency.ts';
import {
  orderReference,
  type PaymentGateway,
  paymentGateway,
  settleJobPayment,
} from '../_shared/payment_gateways.ts';
import { success } from '../_shared/response.ts';
import { gatewayPaymentInitiateSchema, parseJsonBody } from '../_shared/validation.ts';
import type { RequestContext } from '../_shared/types/index.ts';

/** Snippe prompts expire after 10 minutes. */
const PROMPT_LIFETIME_MS = 10 * 60_000;

export interface PaymentInitiateDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  userClient?: (jwt: string) => SupabaseClient;
  gateway?: (code: string) => Promise<PaymentGateway>;
  idempotency?: IdempotencyStore;
}

export async function handle(
  req: Request,
  ctx: RequestContext,
  deps: PaymentInitiateDeps = {},
): Promise<Response> {
  const auth = await requireUser(req, [], deps.auth ?? defaultAuthDeps());
  const body = await parseJsonBody(req, gatewayPaymentInitiateSchema);

  const idempotencyKey = getIdempotencyKey(req);
  if (!idempotencyKey) throw new ValidationError('X-Idempotency-Key header is required');

  const service = deps.service ?? serviceClient();
  const store = deps.idempotency ?? new SupabaseIdempotencyStore(service);
  const scope = 'payment-initiate';
  const cached = await checkIdempotencyKey(idempotencyKey, scope, store);
  if (cached) return success(cached.response);

  const { data: job, error: jobError } = await service
    .from('jobs')
    .select('id, customer_id, status, payment_status, quote_id, final_amount')
    .eq('id', body.job_id)
    .maybeSingle();
  if (jobError) throw jobError;
  if (!job) throw new NotFoundError('Job not found');
  if (job.customer_id !== auth.userId) throw new ForbiddenError('You do not own this job');
  if (!['delivered', 'completed'].includes(job.status)) {
    throw new ValidationError(`Job is not payable in status ${job.status}`);
  }
  if (job.payment_status !== 'pending') {
    throw new ValidationError(`Job payment is already ${job.payment_status}`);
  }

  const { data: quote, error: quoteError } = await service
    .from('quotes')
    .select('total, currency_code')
    .eq('id', job.quote_id)
    .maybeSingle();
  if (quoteError) throw quoteError;
  if (!quote) throw new NotFoundError('Quote not found');

  // Gateway routing belongs to operations. A customer selects a mobile-money
  // rail, never an aggregator; this always resolves the country's single
  // default provider so failover is controlled and auditable.
  const { data: providerCode, error: providerError } = await service.rpc(
    'payment_provider_for_job',
    { p_job_id: body.job_id, p_code: null },
  );
  if (providerError) throw providerError;
  if (typeof providerCode !== 'string' || !providerCode) {
    throw new ValidationError('No payment provider is active for this job');
  }

  const gateway = deps.gateway
    ? await deps.gateway(providerCode)
    : await paymentGateway(providerCode, ctx.requestId);

  // A prompt that is still waiting on the phone must not be joined by a second
  // one: approving both would charge the customer twice.
  const { data: open, error: openError } = await service
    .from('payments')
    .select('id, provider_reference, provider_status, metadata')
    .eq('job_id', body.job_id)
    .eq('payment_type', 'charge')
    .eq('provider_status', 'pending')
    .gt('created_at', new Date(Date.now() - PROMPT_LIFETIME_MS).toISOString())
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle();
  if (openError) throw openError;
  if (open?.provider_reference && !open.provider_reference.startsWith('init:')) {
    const status = await settleJobPayment(service, gateway, open);
    if (status === 'pending' || status === 'succeeded') {
      const openReference = (open.metadata as Record<string, unknown> | null)?.order_reference;
      return success({
        payment_id: open.id,
        provider_code: providerCode,
        order_reference: String(openReference ?? open.provider_reference),
        redirect_url: null,
        status,
      });
    }
  }

  const amount = Number(job.final_amount ?? quote.total);
  const newReference = orderReference('PY');
  const client = deps.userClient ? deps.userClient(auth.token) : userClient(auth.token);
  const { data: paymentId, error: initiateError } = await client.rpc('job_payment_initiate', {
    p_job_id: body.job_id,
    p_provider_code: providerCode,
    p_amount: amount,
    p_idempotency_key: idempotencyKey,
    p_metadata: { order_reference: newReference },
    p_payment_method_id: body.payment_method_id ?? null,
  });
  if (initiateError) throw initiateError;
  if (!paymentId) throw new ValidationError('Payment initiation returned no identifier');

  // The same idempotency key can return an earlier attempt: reuse its
  // reference so the gateway sees the same order, and never re-push a
  // finished payment.
  const { data: payment, error: paymentError } = await service
    .from('payments')
    .select('provider_status, metadata')
    .eq('id', paymentId)
    .maybeSingle();
  if (paymentError) throw paymentError;
  if (payment && payment.provider_status !== 'pending') {
    throw new ValidationError(
      `This payment attempt is already ${payment.provider_status}; start a new one`,
    );
  }
  const existingReference = (payment?.metadata as Record<string, unknown> | null)?.order_reference;
  const reference = typeof existingReference === 'string' ? existingReference : newReference;

  try {
    const { data: profile } = await service
      .from('profiles')
      .select('full_name, email')
      .eq('id', auth.userId)
      .maybeSingle();

    const result = await gateway.collect({
      amount,
      currency: quote.currency_code,
      phone: body.phone,
      orderReference: reference,
      description: 'SafeShift job payment',
      customer: { name: profile?.full_name ?? null, email: profile?.email ?? null },
    });
    if (result.status === 'failed')
      throw new ValidationError('The payment provider declined the request');

    const { error: updateError } = await service
      .from('payments')
      .update({ provider_reference: result.provider_reference })
      .eq('id', paymentId);
    if (updateError) throw updateError;

    const response = {
      payment_id: paymentId,
      provider_code: providerCode,
      order_reference: reference,
      redirect_url: result.redirect_url,
      status: 'pending' as const,
    };
    await storeIdempotencyKey(idempotencyKey, scope, response, await hashRequest(body), store);
    return success(response, 201);
  } catch (error) {
    await service.rpc('job_pay_complete', {
      p_payment_id: paymentId,
      p_provider_reference: '',
      p_provider_status: 'failed',
    });
    await recordDeadLetter(
      'payment-initiate',
      { payment_id: paymentId, job_id: body.job_id, provider_code: providerCode },
      error,
      4,
      service,
    );
    throw error;
  }
}
