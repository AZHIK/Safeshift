// deno-lint-ignore-file require-await
import { assertEquals } from 'jsr:@std/assert@1.0.14';
import { ProviderError } from '../_shared/errors.ts';
import { createHandler } from '../_shared/handler.ts';
import type { PaymentGateway, PayoutInput, PayoutResult } from '../_shared/payment_gateways.ts';
import { handle as webhookHandle } from '../payment-webhook/handler.ts';
import { handle as initiateHandle } from '../wallet-withdraw-initiate/handler.ts';
import { handle as statusHandle } from '../wallet-withdraw-status/handler.ts';
import { fakeAuthDeps, jsonRequest, rawRequest } from './fixtures.ts';
import { createSupabaseMock } from './mocks.ts';

const withdrawalId = '55555555-5555-4555-8555-555555555555';
const userId = '00000000-0000-4000-8000-000000000001';

type RpcCall = { name: string; args: Record<string, unknown> };

function gateway(payout?: (input: PayoutInput) => Promise<PayoutResult>): PaymentGateway {
  return {
    code: 'snippe',
    collect: async () => ({ provider_reference: 'r', status: 'pending', redirect_url: null }),
    verifyWebhook: async () => true,
    parseWebhook: () => ({
      kind: 'payout',
      eventType: 'payout.failed',
      eventId: 'evt_wd',
      providerReference: 'SNP-1',
      orderReference: 'WD0000000000000000AA',
      status: 'failed',
      amount: 20000,
      failureReason: 'recipient_invalid',
    }),
    payout,
  };
}

function initiateService(
  rpcCalls: RpcCall[],
  current: Record<string, unknown> = { status: 'pending', provider_reference: null },
) {
  return createSupabaseMock({
    tables: {
      wallet_withdrawals: {
        select: () => ({
          data: { phone: '255712345678', recipient_name: 'Asha Driver', ...current },
          error: null,
        }),
      },
      dead_letter_queue: { insert: () => ({ data: null, error: null }) },
    },
    rpc: (name, args) => {
      rpcCalls.push({ name, args });
      if (name === 'wallet_withdrawal_create') {
        return {
          data: [
            {
              withdrawal_id: withdrawalId,
              order_reference: 'WD0000000000000000AA',
              provider_code: 'snippe',
              currency_code: 'TZS',
              amount: 20000,
              status: 'pending',
            },
          ],
          error: null,
        };
      }
      if (name === 'wallet_withdrawal_mark_sent') return { data: 'processing', error: null };
      return { data: args.p_status ?? null, error: null };
    },
  });
}

function initiate(service: ReturnType<typeof initiateService>, gw: PaymentGateway) {
  const handler = createHandler('wallet-withdraw-initiate', (req, ctx) =>
    initiateHandle(req, ctx, {
      auth: fakeAuthDeps(),
      service,
      userClient: () => service,
      gateway: async () => gw,
    }),
  );
  return handler(
    jsonRequest('http://x/functions/v1/wallet-withdraw-initiate', {
      body: { amount: 20000, phone: '255712345678' },
      headers: { 'x-idempotency-key': 'key-1' },
    }),
  );
}

Deno.test('wallet-withdraw-initiate holds the money and sends it to the gateway', async () => {
  const rpcCalls: RpcCall[] = [];
  const sent: PayoutInput[] = [];
  const response = await initiate(
    initiateService(rpcCalls),
    gateway(async (input) => {
      sent.push(input);
      return { provider_reference: 'SNP-1', status: 'pending' };
    }),
  );
  assertEquals(response.status, 201);
  const body = await response.json();
  assertEquals(body.data.status, 'processing');
  assertEquals(
    rpcCalls.map((c) => c.name),
    ['wallet_withdrawal_create', 'wallet_withdrawal_mark_sent'],
  );
  assertEquals(sent.length, 1);
  assertEquals(sent[0].orderReference, 'WD0000000000000000AA');
  assertEquals(sent[0].phone, '255712345678');
});

Deno.test('wallet-withdraw-initiate returns the money when the gateway declines', async () => {
  const rpcCalls: RpcCall[] = [];
  const response = await initiate(
    initiateService(rpcCalls),
    gateway(async () => ({ provider_reference: 'SNP-1', status: 'failed' })),
  );
  const body = await response.json();
  assertEquals(body.data.status, 'failed');
  assertEquals(rpcCalls.at(-1)?.name, 'wallet_withdrawal_complete');
  assertEquals(rpcCalls.at(-1)?.args.p_status, 'failed');
});

Deno.test('wallet-withdraw-initiate keeps the money held when the outcome is unknown', async () => {
  const rpcCalls: RpcCall[] = [];
  const response = await initiate(
    initiateService(rpcCalls),
    gateway(async () => {
      throw new Error('socket hang up');
    }),
  );
  const body = await response.json();
  assertEquals(body.data.status, 'pending');
  assertEquals(
    rpcCalls.map((c) => c.name),
    ['wallet_withdrawal_create'],
  );
});

Deno.test('wallet-withdraw-initiate never sends a retried withdrawal twice', async () => {
  const rpcCalls: RpcCall[] = [];
  let sends = 0;
  const response = await initiate(
    initiateService(rpcCalls, { status: 'processing', provider_reference: 'SNP-1' }),
    gateway(async () => {
      sends++;
      return { provider_reference: 'SNP-2', status: 'pending' };
    }),
  );
  const body = await response.json();
  assertEquals(body.data.status, 'processing');
  assertEquals(sends, 0);
});

Deno.test('wallet-withdraw-initiate fails cleanly when the gateway has no payouts', async () => {
  const rpcCalls: RpcCall[] = [];
  const response = await initiate(initiateService(rpcCalls), gateway(undefined));
  const body = await response.json();
  assertEquals(body.data.status, 'failed');
  assertEquals(rpcCalls.at(-1)?.name, 'wallet_withdrawal_complete');
});

Deno.test('wallet-withdraw-status hides other drivers withdrawals', async () => {
  const service = createSupabaseMock({
    tables: {
      wallet_withdrawals: {
        select: () => ({
          data: {
            id: withdrawalId,
            profile_id: 'someone-else',
            created_by: 'someone-else',
            status: 'processing',
            amount: 20000,
            currency_code: 'TZS',
            failure_reason: null,
          },
          error: null,
        }),
      },
    },
  });
  const handler = createHandler('wallet-withdraw-status', (req, ctx) =>
    statusHandle(req, ctx, { auth: fakeAuthDeps(), service }),
  );
  const response = await handler(
    jsonRequest('http://x/functions/v1/wallet-withdraw-status', {
      body: { withdrawal_id: withdrawalId },
    }),
  );
  assertEquals(response.status, 403);
});

Deno.test('wallet-withdraw-status reports the driver their own withdrawal', async () => {
  const service = createSupabaseMock({
    tables: {
      wallet_withdrawals: {
        select: () => ({
          data: {
            id: withdrawalId,
            profile_id: userId,
            created_by: userId,
            status: 'failed',
            amount: 20000,
            currency_code: 'TZS',
            failure_reason: 'provider reported failed',
          },
          error: null,
        }),
      },
    },
  });
  const handler = createHandler('wallet-withdraw-status', (req, ctx) =>
    statusHandle(req, ctx, { auth: fakeAuthDeps(), service }),
  );
  const response = await handler(
    jsonRequest('http://x/functions/v1/wallet-withdraw-status', {
      body: { withdrawal_id: withdrawalId },
    }),
  );
  assertEquals(response.status, 200);
  const body = await response.json();
  assertEquals(body.data.status, 'failed');
  assertEquals(body.data.failure_reason, 'provider reported failed');
});

Deno.test('payment-webhook returns a failed withdrawal to the wallet', async () => {
  const rpcCalls: RpcCall[] = [];
  const marked: string[] = [];
  const service = createSupabaseMock({
    tables: {
      wallet_withdrawals: {
        select: () => ({
          data: { id: withdrawalId, provider_id: 'prov-1', amount: 20000 },
          error: null,
        }),
      },
    },
    rpc: (name, args) => {
      rpcCalls.push({ name, args });
      return { data: 'failed', error: null };
    },
  });
  const handler = createHandler('payment-webhook', (req, ctx) =>
    webhookHandle(req, ctx, {
      service,
      gateway: async () => gateway(),
      insertEvent: async () => ({ id: 9, duplicate: false }),
      markEvent: async (_s, _id, status) => {
        marked.push(status);
      },
    }),
  );
  const response = await handler(
    rawRequest('http://x/functions/v1/payment-webhook/snippe', '{"id":"evt_wd"}'),
  );
  assertEquals(response.status, 200);
  assertEquals(
    rpcCalls.map((c) => c.name),
    ['wallet_withdrawal_complete'],
  );
  assertEquals(rpcCalls[0].args.p_status, 'failed');
  assertEquals(rpcCalls[0].args.p_withdrawal_id, withdrawalId);
  assertEquals(marked, ['processed']);
});

Deno.test('a refused withdrawal returns the money and keeps the gateway reason', async () => {
  const rpcCalls: RpcCall[] = [];
  const response = await initiate(
    initiateService(rpcCalls),
    gateway(async () => {
      throw new ProviderError('snippe', 'snippe rejected the request', {
        status: 400,
        provider_message: 'insufficient balance: available 5850, required 7500',
      });
    }),
  );
  assertEquals((await response.json()).data.status, 'failed');
  assertEquals(rpcCalls.at(-1)?.name, 'wallet_withdrawal_complete');
  assertEquals(
    rpcCalls.at(-1)?.args.p_failure_reason,
    'snippe rejected the request: insufficient balance: available 5850, required 7500',
  );
});
