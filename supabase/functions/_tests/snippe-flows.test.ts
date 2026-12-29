// deno-lint-ignore-file require-await
import { assertEquals, assertRejects } from 'jsr:@std/assert@1.0.14';
import { createHandler } from '../_shared/handler.ts';
import { isDefiniteRejection, SnippeGateway } from '../_shared/payment_gateways.ts';
import { snippeClient } from '../_shared/provider_factory.ts';
import { mapSnippeStatus, SnippeClient, snippePhone } from '../_shared/providers/snippe.ts';
import { handle as initiateHandle } from '../payment-initiate/handler.ts';
import { handle as statusHandle } from '../payment-status/handler.ts';
import { handle as withdrawStatusHandle } from '../wallet-withdraw-status/handler.ts';
import { fakeAuthDeps, jsonRequest } from './fixtures.ts';
import { createSupabaseMock } from './mocks.ts';

const jobId = '66666666-6666-4666-8666-666666666666';
const withdrawalId = '55555555-5555-4555-8555-555555555555';
const userId = '00000000-0000-4000-8000-000000000001';
const old = new Date(Date.now() - 60_000).toISOString();

type RpcCall = { name: string; args: Record<string, unknown> };
type Sent = { method: string; url: string };

/** The real Snippe client and gateway over canned HTTP replies. */
function snippe(status: number, body: unknown, sent: Sent[] = []): SnippeGateway {
  return new SnippeGateway(
    new SnippeClient({
      apiKey: 'snp_test',
      baseUrl: 'https://snippe.test',
      sleep: async () => {},
      fetchImpl: (async (url: string | URL | Request, init?: RequestInit) => {
        sent.push({ method: init?.method ?? 'GET', url: String(url) });
        return new Response(JSON.stringify(body), { status });
      }) as typeof fetch,
    }),
  );
}

function jobService(rpcCalls: RpcCall[], attempt: Record<string, unknown> | null) {
  return createSupabaseMock({
    tables: {
      jobs: {
        select: () => ({
          data: {
            id: jobId,
            customer_id: userId,
            status: 'completed',
            payment_status: 'pending',
            quote_id: 'q',
            final_amount: 20000,
          },
        }),
      },
      quotes: { select: () => ({ data: { total: 20000, currency_code: 'TZS' } }) },
      payments: { select: () => ({ data: attempt }) },
    },
    rpc: (name, args) => {
      rpcCalls.push({ name, args });
      return { data: name === 'payment_provider_for_job' ? 'snippe' : null, error: null };
    },
  });
}

const waiting = {
  id: 'pay-1',
  provider_reference: 'pi_1',
  provider_status: 'pending',
  created_at: old,
  metadata: { order_reference: 'PY1' },
  payment_providers: { code: 'snippe' },
};

async function paymentStatus(gateway: SnippeGateway, rpcCalls: RpcCall[]) {
  const handler = createHandler('payment-status', (req, ctx) =>
    statusHandle(req, ctx, {
      auth: fakeAuthDeps(),
      service: jobService(rpcCalls, waiting),
      gateway: async () => gateway,
    }),
  );
  const response = await handler(
    jsonRequest('http://x/payment-status', { body: { job_id: jobId } }),
  );
  return (await response.json()).data;
}

Deno.test('Snippe cancelled is terminal and local numbers are normalised', () => {
  assertEquals(mapSnippeStatus('cancelled'), 'cancelled');
  assertEquals(mapSnippeStatus('completed'), 'succeeded');
  assertEquals(snippePhone('712345678'), '255712345678');
});

Deno.test('payment-status settles a paid job when the webhook was lost', async () => {
  const rpcCalls: RpcCall[] = [];
  const data = await paymentStatus(snippe(200, { data: { status: 'completed' } }), rpcCalls);
  assertEquals(data.payment_status, 'paid');
  assertEquals(rpcCalls[0].name, 'job_pay_complete');
  assertEquals(rpcCalls[0].args.p_provider_status, 'succeeded');
});

Deno.test('payment-status reports a declined prompt', async () => {
  const data = await paymentStatus(snippe(200, { data: { status: 'cancelled' } }), []);
  assertEquals(data, { job_id: jobId, payment_status: 'pending', attempt_status: 'cancelled' });
});

Deno.test('payment-status keeps waiting while Snippe is down, without retrying', async () => {
  const sent: Sent[] = [];
  const rpcCalls: RpcCall[] = [];
  const data = await paymentStatus(snippe(503, {}, sent), rpcCalls);
  assertEquals(data.attempt_status, 'pending');
  assertEquals(sent.length, 1);
  assertEquals(rpcCalls, []);
});

Deno.test('payment-initiate does not send a second prompt while one is waiting', async () => {
  const sent: Sent[] = [];
  const rpcCalls: RpcCall[] = [];
  const service = jobService(rpcCalls, waiting);
  const handler = createHandler('payment-initiate', (req, ctx) =>
    initiateHandle(req, ctx, {
      auth: fakeAuthDeps(),
      service,
      userClient: () => service,
      gateway: async () => snippe(200, { data: { status: 'pending' } }, sent),
      idempotency: { get: async () => null, set: async () => {} } as never,
    }),
  );
  const response = await handler(
    jsonRequest('http://x/payment-initiate', {
      body: { job_id: jobId, phone: '255712345678' },
      headers: { 'x-idempotency-key': 'k' },
    }),
  );
  const { data } = await response.json();
  assertEquals(data.payment_id, 'pay-1');
  assertEquals(data.status, 'pending');
  assertEquals(
    sent.map((s) => s.method),
    ['GET'],
  );
});

Deno.test('a refused payout is final; an outage or conflict is not', async () => {
  const payout = (status: number, body: unknown, sent: Sent[] = []) =>
    snippe(status, body, sent).payout({
      amount: 5000,
      currency: 'TZS',
      phone: '255712345678',
      orderReference: 'WD1',
      recipientName: 'Asha',
      description: 'x',
    });
  const sent: Sent[] = [];
  const low = await assertRejects(() =>
    payout(500, { error_code: 'payment_failed', message: 'insufficient balance' }, sent),
  );
  assertEquals(isDefiniteRejection(low), true);
  assertEquals(sent.length, 1);
  const cases: Array<[number, boolean]> = [
    [400, true],
    [401, true],
    [403, true],
    [409, false],
    [429, false],
    [503, false],
  ];
  for (const [status, expected] of cases) {
    const error = await assertRejects(() => payout(status, { message: 'no' }));
    assertEquals(isDefiniteRejection(error), expected, String(status));
  }
});

Deno.test('wallet-withdraw-status finishes a payout when the webhook was lost', async () => {
  const sent: Sent[] = [];
  const rpcCalls: RpcCall[] = [];
  const service = createSupabaseMock({
    tables: {
      wallet_withdrawals: {
        select: () => ({
          data: {
            id: withdrawalId,
            profile_id: userId,
            created_by: userId,
            status: 'processing',
            amount: 20000,
            currency_code: 'TZS',
            failure_reason: null,
            provider_reference: 'po_1',
            sent_at: old,
            payment_providers: { code: 'snippe' },
          },
        }),
      },
    },
    rpc: (name, args) => {
      rpcCalls.push({ name, args });
      return { data: args.p_status, error: null };
    },
  });
  const handler = createHandler('wallet-withdraw-status', (req, ctx) =>
    withdrawStatusHandle(req, ctx, {
      auth: fakeAuthDeps(),
      service,
      gateway: async () => snippe(200, { data: { status: 'completed' } }, sent),
    }),
  );
  const response = await handler(
    jsonRequest('http://x/wallet-withdraw-status', { body: { withdrawal_id: withdrawalId } }),
  );
  assertEquals((await response.json()).data.status, 'succeeded');
  assertEquals(sent[0].url, 'https://snippe.test/v1/payouts/po_1');
  assertEquals(rpcCalls[0].name, 'wallet_withdrawal_complete');
});

Deno.test('a badly pasted Snippe key is named as the problem', async () => {
  const before = Deno.env.get('SNIPPE_API_KEY');
  try {
    for (const bad of ['snp_a\nsnp_b', 'snp_\u2022\u2022\u2022', 'snp_a b']) {
      Deno.env.set('SNIPPE_API_KEY', bad);
      await assertRejects(() => snippeClient(), Error, 'SNIPPE_API_KEY has a space');
    }
    Deno.env.set('SNIPPE_API_KEY', ' snp_good\n');
    await snippeClient();
  } finally {
    if (before === undefined) Deno.env.delete('SNIPPE_API_KEY');
    else Deno.env.set('SNIPPE_API_KEY', before);
  }
});
