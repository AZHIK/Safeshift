// deno-lint-ignore-file require-await
import { assertEquals } from 'jsr:@std/assert@1.0.14';
import { ProviderError, ProviderUnavailableError } from '../_shared/errors.ts';
import { createHandler } from '../_shared/handler.ts';
import type { PaymentGateway } from '../_shared/payment_gateways.ts';
import { handle } from '../wallet-topup-initiate/handler.ts';
import { fakeAuthDeps, jsonRequest } from './fixtures.ts';
import { createSupabaseMock } from './mocks.ts';

async function topup(failure: Error) {
  const rpcs: string[] = [];
  const service = createSupabaseMock({
    tables: {
      wallet_topups: { select: () => ({ data: { status: 'pending', provider_reference: null } }) },
    },
    rpc: (name) => {
      rpcs.push(name);
      if (name !== 'wallet_topup_create') return { data: null, error: null };
      return {
        data: [
          {
            topup_id: 'top-1',
            order_reference: 'TU1',
            provider_code: 'snippe',
            currency_code: 'TZS',
            amount: 5000,
          },
        ],
        error: null,
      };
    },
  });
  const gateway = {
    collect: async () => {
      throw failure;
    },
  } as unknown as PaymentGateway;
  const handler = createHandler('wallet-topup-initiate', (req, ctx) =>
    handle(req, ctx, {
      auth: fakeAuthDeps(),
      service,
      userClient: () => service,
      gateway: async () => gateway,
    }),
  );
  const response = await handler(
    jsonRequest('http://x/wallet-topup-initiate', {
      body: { amount: 5000, phone: '255712345678' },
      headers: { 'x-idempotency-key': 'k' },
    }),
  );
  return { code: response.status, data: (await response.json()).data, rpcs };
}

Deno.test('a top-up stays pending when the gateway does not answer', async () => {
  const { code, data, rpcs } = await topup(new ProviderUnavailableError('snippe', 'timed out'));
  assertEquals(code, 201);
  assertEquals(data.status, 'pending');
  assertEquals(rpcs.includes('wallet_topup_complete'), false);
});

Deno.test('a top-up the gateway refuses is closed as failed', async () => {
  const { code, rpcs } = await topup(
    new ProviderError('snippe', 'The number is not valid', { status: 400 }),
  );
  assertEquals(code >= 400, true);
  assertEquals(rpcs.includes('wallet_topup_complete'), true);
});
