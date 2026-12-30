// deno-lint-ignore-file require-await
import { assertEquals } from 'jsr:@std/assert@1.0.14';
import { ProviderError, ProviderUnavailableError } from '../_shared/errors.ts';
import { createHandler } from '../_shared/handler.ts';
import type { IdempotencyRecord, IdempotencyStore } from '../_shared/idempotency.ts';
import { handle as refundHandle } from '../payment-refund/handler.ts';
import { handle as payoutHandle } from '../payout-execute/handler.ts';
import { fakeAuthDeps, jsonRequest } from './fixtures.ts';
import { createSupabaseMock } from './mocks.ts';

const paymentId = '11111111-1111-4111-8111-111111111111';
const refundPaymentId = '22222222-2222-4222-8222-222222222222';
const refundId = '33333333-3333-4333-8333-333333333333';
const payoutId = '44444444-4444-4444-8444-444444444444';

class MemoryStore implements IdempotencyStore {
  readonly records = new Map<string, IdempotencyRecord>();
  async get(key: string, scope: string) {
    return this.records.get(`${scope}:${key}`) ?? null;
  }
  async put(key: string, scope: string, response: unknown, requestHash?: string) {
    this.records.set(`${scope}:${key}`, {
      response,
      request_hash: requestHash,
    } as IdempotencyRecord);
  }
}

function refundHandler(store = new MemoryStore(), calls: unknown[] = [], error: unknown = null) {
  return createHandler('payment-refund', (req, ctx) =>
    refundHandle(req, ctx, {
      auth: fakeAuthDeps(),
      service: createSupabaseMock({
        tables: { refunds: { select: () => ({ data: { id: refundId }, error: null }) } },
      }),
      idempotency: store,
      userClient: () =>
        createSupabaseMock({
          rpc: (name, args) => {
            calls.push({ name, args });
            return { data: error ? null : refundPaymentId, error: error as null };
          },
        }),
    }),
  );
}

function refundRequest(headers: Record<string, string> = { 'x-idempotency-key': 'refund-key-1' }) {
  return jsonRequest('http://localhost/functions/v1/payment-refund', {
    body: { payment_id: paymentId, amount: 20000, reason: 'Damaged item', refund_type: 'partial' },
    headers,
  });
}

Deno.test('payment-refund books the refund and leaves it for staff to pay', async () => {
  const calls: unknown[] = [];
  const res = await refundHandler(new MemoryStore(), calls)(refundRequest());
  assertEquals(res.status, 201);
  assertEquals((await res.json()).data, {
    refund_id: refundId,
    refund_payment_id: refundPaymentId,
    status: 'processing',
  });
  assertEquals(calls, [
    {
      name: 'payment_refund',
      args: {
        p_payment_id: paymentId,
        p_refund_amount: 20000,
        p_refund_type: 'partial',
        p_reason: 'Damaged item',
      },
    },
  ]);
});

Deno.test('payment-refund replays the stored response for a repeated key', async () => {
  const calls: unknown[] = [];
  const handler = refundHandler(new MemoryStore(), calls);
  await handler(refundRequest());
  const again = await handler(refundRequest());
  assertEquals(again.status, 200);
  assertEquals(calls.length, 1);
});

Deno.test('payment-refund passes on a refusal by the database', async () => {
  const refused = { code: '23514', message: 'payment is not a succeeded charge' };
  const res = await refundHandler(new MemoryStore(), [], refused)(refundRequest());
  assertEquals(res.status >= 400, true);
});

Deno.test('payment-refund requires an idempotency key', async () => {
  assertEquals((await refundHandler()(refundRequest({}))).status, 422);
});

type Rpc = { name: string; args: Record<string, unknown> };

/** `claimed: false` is a payout another request took first. */
function payoutService(rpcs: Rpc[], payout: Record<string, unknown> = {}, claimed = true) {
  return createSupabaseMock({
    rpc: (name, args) => {
      rpcs.push({ name, args });
      // The database decides where a payout goes (the fleet's phone for a
      // fleet payout, the driver's otherwise).
      if (name === 'payout_destination_phone') {
        return { data: payout.fleet_id ? '+255700000003' : '+255712345678', error: null };
      }
      if (name === 'payout_claim') return { data: claimed ? 'PO1' : null, error: null };
      return { data: args.p_status === 'succeeded' ? 'completed' : 'failed', error: null };
    },
    tables: {
      payouts: {
        select: () => ({
          data: {
            id: payoutId,
            driver_id: 'd1',
            net_amount: 120000,
            currency_code: 'TZS',
            status: 'pending',
            payment_provider_id: 'p1',
            provider_reference: null,
            ...payout,
          },
          error: null,
        }),
      },
      payment_providers: { select: () => ({ data: { code: 'snippe' }, error: null }) },
    },
  });
}

function payoutHandler(
  service: ReturnType<typeof createSupabaseMock>,
  outcome: 'pending' | 'succeeded' | 'failed' | Error,
  sent: unknown[] = [],
) {
  return createHandler('payout-execute', (req, ctx) =>
    payoutHandle(req, ctx, {
      auth: fakeAuthDeps(),
      service,
      idempotency: new MemoryStore(),
      transfer: async (_code, input) => {
        sent.push(input);
        if (outcome instanceof Error) throw outcome;
        return { provider_reference: 'T-1', status: outcome };
      },
    }),
  );
}

function payoutRequest() {
  return jsonRequest('http://localhost/functions/v1/payout-execute', {
    body: { payout_id: payoutId },
    headers: { 'x-idempotency-key': 'payout-key-1' },
  });
}

const finishes = (rpcs: Rpc[]) =>
  rpcs.filter((r) => r.name === 'payout_finish').map((r) => r.args.p_status);

Deno.test('payout-execute leaves an accepted payout processing until it is confirmed', async () => {
  const rpcs: Rpc[] = [];
  const sent: unknown[] = [];
  const res = await payoutHandler(payoutService(rpcs), 'pending', sent)(payoutRequest());
  assertEquals(res.status, 200);
  assertEquals((await res.json()).data.status, 'processing');
  assertEquals(sent, [
    {
      amount: 120000,
      currency: 'TZS',
      phone: '+255712345678',
      orderReference: 'PO1',
      recipientName: 'SafeShift driver',
      description: 'SafeShift driver payout',
    },
  ]);
  assertEquals(finishes(rpcs), []);
});

Deno.test('payout-execute completes a payout the gateway confirms at once', async () => {
  const rpcs: Rpc[] = [];
  const res = await payoutHandler(payoutService(rpcs), 'succeeded')(payoutRequest());
  assertEquals((await res.json()).data.status, 'completed');
  assertEquals(finishes(rpcs), ['succeeded']);
});

Deno.test("payout-execute sends a fleet payout to the fleet's payout phone", async () => {
  const sent: unknown[] = [];
  const service = payoutService([], { fleet_id: 'fleet-1' });
  const res = await payoutHandler(service, 'pending', sent)(payoutRequest());
  assertEquals(res.status, 200);
  assertEquals((sent[0] as { phone: string }).phone, '+255700000003');
});

Deno.test('payout-execute marks a rejected transfer as failed', async () => {
  for (const outcome of ['failed', new ProviderError('snippe', 'no', { status: 400 })] as const) {
    const rpcs: Rpc[] = [];
    const res = await payoutHandler(payoutService(rpcs), outcome)(payoutRequest());
    assertEquals(res.status >= 400, true);
    assertEquals(finishes(rpcs), ['failed']);
  }
});

Deno.test('payout-execute keeps a payout processing when the gateway does not answer', async () => {
  const rpcs: Rpc[] = [];
  const timeout = new ProviderUnavailableError('snippe', 'timed out');
  const res = await payoutHandler(payoutService(rpcs), timeout)(payoutRequest());
  assertEquals(res.status, 200);
  assertEquals((await res.json()).data.status, 'processing');
  assertEquals(finishes(rpcs), []);
});

Deno.test('payout-execute never sends a payout that is taken or on its way', async () => {
  const sent: unknown[] = [];
  const taken = await payoutHandler(
    payoutService([], {}, false),
    'succeeded',
    sent,
  )(payoutRequest());
  assertEquals(taken.status, 409);
  const onItsWay = await payoutHandler(
    payoutService([], { status: 'processing' }),
    'succeeded',
    sent,
  )(payoutRequest());
  assertEquals((await onItsWay.json()).data.status, 'processing');
  assertEquals(sent, []);
});

Deno.test('payout-execute does not pay a completed payout twice', async () => {
  const calls: unknown[] = [];
  const res = await payoutHandler(
    payoutService([], { status: 'completed', provider_reference: 'T-0' }),
    'succeeded',
    calls,
  )(payoutRequest());
  assertEquals(res.status, 200);
  assertEquals((await res.json()).data.status, 'completed');
  assertEquals(calls, []);
});

Deno.test('payout-execute refuses a cancelled payout', async () => {
  const res = await payoutHandler(
    payoutService([], { status: 'cancelled' }),
    'succeeded',
  )(payoutRequest());
  assertEquals(res.status, 422);
});

Deno.test('payout-execute refuses a held payout before any transfer', async () => {
  const calls: unknown[] = [];
  const res = await payoutHandler(
    payoutService([], { status: 'on_hold' }),
    'succeeded',
    calls,
  )(payoutRequest());
  assertEquals(res.status, 422);
  assertEquals(calls, []);
});
