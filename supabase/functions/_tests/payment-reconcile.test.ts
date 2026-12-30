// deno-lint-ignore-file require-await
import { assertEquals } from 'jsr:@std/assert@1.0.14';
import { createHandler } from '../_shared/handler.ts';
import type { PaymentGateway } from '../_shared/payment_gateways.ts';
import { handle as webhookHandle } from '../payment-webhook/handler.ts';
import { handle } from '../scheduled-payment-reconcile/handler.ts';
import { fakeAuthDeps, jsonRequest } from './fixtures.ts';
import { createSupabaseMock } from './mocks.ts';

const NOW = Date.parse('2026-12-30T12:00:00Z');
const ago = (minutes: number) => new Date(NOW - minutes * 60_000).toISOString();
const provider = { payment_providers: { code: 'snippe' } };

type Rpc = { name: string; args: Record<string, unknown> };

function run(
  tables: Record<string, unknown[]>,
  gateway: Partial<PaymentGateway>,
  rpcs: Rpc[],
  secret = 'cron-secret',
) {
  const handler = createHandler('scheduled-payment-reconcile', (req, ctx) =>
    handle(req, ctx, {
      auth: { ...fakeAuthDeps(), getCronSecret: async () => 'cron-secret' },
      now: () => NOW,
      gateway: async () => gateway as PaymentGateway,
      service: createSupabaseMock({
        tables: Object.fromEntries(
          Object.entries(tables).map(([name, data]) => [
            name,
            { select: () => ({ data, error: null }) },
          ]),
        ),
        rpc: (name, args) => {
          rpcs.push({ name, args });
          return { data: null, error: null };
        },
      }),
    }),
  );
  return handler(
    jsonRequest('http://x/scheduled-payment-reconcile', {
      body: {},
      headers: { 'x-cron-secret': secret },
    }),
  );
}

Deno.test('reconcile finishes everything whose webhook was lost', async () => {
  const rpcs: Rpc[] = [];
  const asked: string[] = [];
  const res = await run(
    {
      payments: [{ id: 'pay', provider_reference: 'P1', created_at: ago(5), ...provider }],
      wallet_topups: [
        {
          id: 'top',
          provider_reference: 'TU1',
          created_at: ago(5),
          ...provider,
        },
      ],
      wallet_withdrawals: [{ id: 'wd', provider_reference: 'W1', created_at: ago(5), ...provider }],
      payouts: [{ id: 'po', provider_reference: 'O1', created_at: ago(5), ...provider }],
    },
    {
      confirm: async (reference) => {
        asked.push(reference);
        return 'succeeded';
      },
      confirmPayout: async (reference) => {
        asked.push(reference);
        return 'failed';
      },
    },
    rpcs,
  );
  assertEquals((await res.json()).data, { checked: 4, finished: 4, still_open: 0, errors: 0 });
  assertEquals(asked, ['P1', 'TU1', 'W1', 'O1']);
  assertEquals(
    rpcs.map((r) => [r.name, r.args.p_status ?? r.args.p_provider_status]),
    [
      ['job_pay_complete', 'succeeded'],
      ['wallet_topup_complete', 'succeeded'],
      ['wallet_withdrawal_complete', 'failed'],
      ['payout_finish', 'failed'],
    ],
  );
});

Deno.test('reconcile gives up old prompts but never money that may have left', async () => {
  const rpcs: Rpc[] = [];
  const old = { provider_reference: null, created_at: ago(25 * 60), ...provider };
  await run(
    { payments: [{ id: 'pay', ...old }], payouts: [{ id: 'po', ...old }] },
    { confirm: async () => 'pending', confirmPayout: async () => 'pending' },
    rpcs,
  );
  assertEquals(
    rpcs.map((r) => r.name),
    ['job_pay_complete'],
  );
});

Deno.test('reconcile changes nothing while the gateway is down', async () => {
  const rpcs: Rpc[] = [];
  const res = await run(
    {
      payments: [
        { id: 'a', provider_reference: 'P1', created_at: ago(26 * 60), ...provider },
        { id: 'b', provider_reference: 'P2', created_at: ago(5), ...provider },
      ],
    },
    {
      confirm: async () => {
        throw new Error('down');
      },
    },
    rpcs,
  );
  assertEquals((await res.json()).data.errors, 2);
  assertEquals(rpcs, []);
});

Deno.test('reconcile needs the cron secret', async () => {
  assertEquals((await run({}, {}, [], 'wrong')).status, 401);
});

async function payoutWebhook(finished: string) {
  const marked: string[] = [];
  const rpcs: Rpc[] = [];
  const handler = createHandler('payment-webhook', (req, ctx) =>
    webhookHandle(req, ctx, {
      service: createSupabaseMock({
        tables: {
          payouts: {
            select: () => ({ data: { id: 'po', payment_provider_id: 'p', net_amount: 5000 } }),
          },
        },
        rpc: (name, args) => {
          rpcs.push({ name, args });
          return { data: finished, error: null };
        },
      }),
      gateway: async () =>
        ({
          code: 'snippe',
          verifyWebhook: async () => true,
          parseWebhook: () => ({
            kind: 'payout',
            eventType: 'PAYOUT REVERSED',
            eventId: 'e1',
            providerReference: 'PO1',
            orderReference: 'PO1',
            status: 'failed',
            amount: 5000,
            failureReason: 'wrong number',
          }),
        }) as unknown as PaymentGateway,
      insertEvent: async () => ({ id: 1, duplicate: false }),
      markEvent: async (_s, _id, status) => {
        marked.push(status);
      },
    }),
  );
  await handler(jsonRequest('http://x/functions/v1/payment-webhook/snippe', { body: {} }));
  return { marked, rpcs };
}

Deno.test(
  'a payout webhook finishes the payout; a return after completion needs staff',
  async () => {
    const open = await payoutWebhook('failed');
    assertEquals(open.rpcs[0].name, 'payout_finish');
    assertEquals(open.marked, ['processed']);
    assertEquals((await payoutWebhook('completed')).marked, ['error']);
  },
);
