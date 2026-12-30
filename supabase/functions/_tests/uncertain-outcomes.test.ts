// deno-lint-ignore-file require-await
import { assertEquals, assertRejects } from 'jsr:@std/assert@1.0.14';
import { createHandler } from '../_shared/handler.ts';
import { isDefiniteRejection, SnippeGateway } from '../_shared/payment_gateways.ts';
import { SnippeClient } from '../_shared/providers/snippe.ts';
import { handle as initiateHandle } from '../payment-initiate/handler.ts';
import { fakeAuthDeps, jsonRequest } from './fixtures.ts';
import { createSupabaseMock, type QueryContext } from './mocks.ts';

const jobId = '66666666-6666-4666-8666-666666666666';
const userId = '00000000-0000-4000-8000-000000000001';

/** Snippe answering with these replies in turn; the last one repeats. */
function snippe(replies: Array<{ status: number; body?: unknown }>, sent: string[] = []) {
  return new SnippeGateway(
    new SnippeClient({
      apiKey: 'snp_test',
      baseUrl: 'https://snippe.test',
      sleep: async () => {},
      fetchImpl: (async (_url: string | URL | Request, init?: RequestInit) => {
        const reply = replies[Math.min(sent.length, replies.length - 1)];
        sent.push(init?.method ?? 'GET');
        return new Response(JSON.stringify(reply.body ?? {}), { status: reply.status });
      }) as typeof fetch,
    }),
  );
}

async function initiate(gateway: SnippeGateway, open: Record<string, unknown> | null = null) {
  const rpcs: string[] = [];
  const service = createSupabaseMock({
    tables: {
      jobs: {
        select: () => ({
          data: {
            id: jobId,
            customer_id: userId,
            status: 'delivered',
            payment_status: 'pending',
            quote_id: 'q',
            final_amount: 20000,
          },
        }),
      },
      quotes: { select: () => ({ data: { total: 20000, currency_code: 'TZS' } }) },
      payments: {
        select: (ctx: QueryContext) => ({
          data: ctx.filters.some(([column]) => column === 'job_id')
            ? open
            : { provider_status: 'pending', metadata: { order_reference: 'PY1' } },
        }),
      },
    },
    rpc: (name) => {
      rpcs.push(name);
      if (name === 'payment_provider_for_job') return { data: 'snippe' };
      return { data: name === 'job_payment_initiate' ? 'pay-1' : null };
    },
  });
  const handler = createHandler('payment-initiate', (req, ctx) =>
    initiateHandle(req, ctx, {
      auth: fakeAuthDeps(),
      service,
      userClient: () => service,
      gateway: async () => gateway,
      idempotency: { get: async () => null, put: async () => {} },
    }),
  );
  const response = await handler(
    jsonRequest('http://x/payment-initiate', {
      body: { job_id: jobId, phone: '255712345678' },
      headers: { 'x-idempotency-key': 'k' },
    }),
  );
  return { status: response.status, data: (await response.json()).data, rpcs };
}

Deno.test('payment-initiate keeps an attempt open when the gateway does not answer', async () => {
  const { status, data, rpcs } = await initiate(snippe([{ status: 503 }]));
  assertEquals(status, 201);
  assertEquals(data.status, 'pending');
  assertEquals(rpcs.includes('job_pay_complete'), false);
});

Deno.test('payment-initiate ends an attempt the gateway clearly refuses', async () => {
  const { status, rpcs } = await initiate(snippe([{ status: 400, body: { message: 'bad' } }]));
  assertEquals(status, 502);
  assertEquals(rpcs.includes('job_pay_complete'), true);
});

Deno.test('payment-initiate waits for an attempt that is still being sent', async () => {
  const sent: string[] = [];
  const { data } = await initiate(snippe([{ status: 200 }], sent), {
    id: 'pay-0',
    provider_reference: 'init:abc',
    provider_status: 'pending',
    metadata: { order_reference: 'PY0' },
    payment_providers: { code: 'snippe' },
  });
  assertEquals(data.payment_id, 'pay-0');
  assertEquals(data.status, 'pending');
  assertEquals(sent, []);
});

Deno.test('a refusal after a lost first try does not prove no money moved', async () => {
  const gateway = snippe([
    { status: 503 },
    { status: 400, body: { message: 'reference already used' } },
  ]);
  const error = await assertRejects(() =>
    gateway.payout({
      amount: 5000,
      currency: 'TZS',
      phone: '255712345678',
      orderReference: 'WD1',
      recipientName: 'Asha',
      description: 'x',
    }),
  );
  assertEquals(isDefiniteRejection(error), false);
});
