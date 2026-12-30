// deno-lint-ignore-file require-await
import { assert, assertEquals, assertRejects } from 'jsr:@std/assert@1.0.14';
import { createHandler } from '../_shared/handler.ts';
import { hmacSha256Hex } from '../_shared/providers/base.ts';
import {
  canonicalize,
  ClickPesaClient,
  clickPesaChecksum,
  clickPesaPhone,
  resetClickPesaTokenCache,
} from '../_shared/providers/clickpesa.ts';
import { SnippeClient, snippePhone } from '../_shared/providers/snippe.ts';
import {
  ClickPesaGateway,
  orderReference,
  type PaymentGateway,
  SnippeGateway,
} from '../_shared/payment_gateways.ts';
import { gatewayCodeFrom, handle as webhookHandle } from '../payment-webhook/handler.ts';
import { rawRequest } from './fixtures.ts';
import { createSupabaseMock } from './mocks.ts';

const noSleep = async () => {};

function recordingFetch(
  responses: Array<{ status?: number; body: unknown }>,
  calls: Array<{ url: string; init: RequestInit }>,
): typeof fetch {
  let i = 0;
  return (async (input: RequestInfo | URL, init?: RequestInit) => {
    calls.push({ url: String(input), init: init ?? {} });
    const next = responses[Math.min(i++, responses.length - 1)];
    return new Response(JSON.stringify(next.body), { status: next.status ?? 200 });
  }) as typeof fetch;
}

// ---------------------------------------------------------------------------
// References and phone formats
// ---------------------------------------------------------------------------
Deno.test('orderReference is alphanumeric, 20 characters, and stable for an id', () => {
  const id = '9b2f4c1e-0d3a-4e5b-8c7d-112233445566';
  const ref = orderReference('PO', id);
  assertEquals(ref, 'PO9B2F4C1E0D3A4E5B8C');
  assertEquals(ref.length, 20);
  assert(/^[A-Z0-9]+$/.test(orderReference('PY')));
});

Deno.test('phone numbers are sent as 255XXXXXXXXX', () => {
  assertEquals(clickPesaPhone('+255 712 345 678'), '255712345678');
  assertEquals(clickPesaPhone('0712345678'), '255712345678');
  assertEquals(snippePhone('+255712345678'), '255712345678');
});

// ---------------------------------------------------------------------------
// ClickPesa
// ---------------------------------------------------------------------------
Deno.test('ClickPesa checksum signs canonical JSON without checksum fields', async () => {
  const payload = {
    b: { z: 1, a: [2, { y: 1, x: 2 }] },
    a: 'x',
    checksum: 'old',
    checksumMethod: 'm',
  };
  assertEquals(
    JSON.stringify(canonicalize({ b: { z: 1, a: [2, { y: 1, x: 2 }] }, a: 'x' })),
    '{"a":"x","b":{"a":[2,{"x":2,"y":1}],"z":1}}',
  );
  assertEquals(
    await clickPesaChecksum(payload, 'key'),
    await hmacSha256Hex('{"a":"x","b":{"a":[2,{"x":2,"y":1}],"z":1}}', 'key'),
  );
});

Deno.test('ClickPesa mints one token, reuses it, and sends a checksummed USSD push', async () => {
  resetClickPesaTokenCache();
  const calls: Array<{ url: string; init: RequestInit }> = [];
  const client = new ClickPesaClient({
    clientId: 'client-1',
    apiKey: 'api-1',
    checksumKey: 'sum-key',
    baseUrl: 'https://cp.test/third-parties',
    sleep: noSleep,
    fetchImpl: recordingFetch(
      [
        { body: { success: true, token: 'Bearer jwt-1' } },
        {
          body: { id: 'TX1', status: 'PROCESSING', orderReference: 'PYABC123', channel: 'M-PESA' },
        },
        { body: { id: 'TX2', status: 'PROCESSING', orderReference: 'PYABC124' } },
      ],
      calls,
    ),
  });

  const gateway = new ClickPesaGateway(client);
  const first = await gateway.collect({
    amount: 15000,
    currency: 'TZS',
    phone: '+255712345678',
    orderReference: 'PYABC123',
    description: 'x',
    customer: { name: null, email: null },
  });
  await client.initiateUssdPush({
    amount: 1,
    currency: 'TZS',
    phone: '0712345678',
    orderReference: 'PYABC124',
  });

  assertEquals(first, { provider_reference: 'PYABC123', status: 'pending', redirect_url: null });
  assertEquals(calls.length, 3, 'token minted once');
  assertEquals(calls[0].url, 'https://cp.test/third-parties/generate-token');
  assertEquals((calls[0].init.headers as Record<string, string>)['client-id'], 'client-1');
  assertEquals((calls[1].init.headers as Record<string, string>).authorization, 'Bearer jwt-1');

  const sent = JSON.parse(String(calls[1].init.body));
  assertEquals(sent.amount, '15000');
  assertEquals(sent.phoneNumber, '255712345678');
  assertEquals(sent.checksum, await clickPesaChecksum(sent, 'sum-key'));
});

Deno.test('ClickPesa refuses references it would reject', async () => {
  resetClickPesaTokenCache();
  const client = new ClickPesaClient({
    clientId: 'c',
    apiKey: 'k',
    fetchImpl: recordingFetch([{ body: {} }], []),
  });
  await assertRejects(() =>
    client.initiateUssdPush({
      amount: 1,
      currency: 'TZS',
      phone: '255712345678',
      orderReference: 'safeshift:abc',
    }),
  );
});

Deno.test('ClickPesa webhook checksum is verified and parsed', async () => {
  const client = new ClickPesaClient({ clientId: 'c', apiKey: 'k', checksumKey: 'sum-key' });
  const gateway = new ClickPesaGateway(client);
  const data = {
    id: 'TX9',
    status: 'SUCCESS',
    orderReference: 'TU0123456789ABCDEF01',
    collectedAmount: '20000',
    collectedCurrency: 'TZS',
  };
  const payload: Record<string, unknown> = { event: 'PAYMENT RECEIVED', data };
  payload.checksum = await clickPesaChecksum(payload, 'sum-key');

  assert(await gateway.verifyWebhook(new Headers(), '', payload));
  assert(
    !(await gateway.verifyWebhook(new Headers(), '', {
      ...payload,
      data: { ...data, collectedAmount: '1' },
    })),
  );

  const event = gateway.parseWebhook(payload);
  assertEquals(event.kind, 'payment');
  assertEquals(event.status, 'succeeded');
  assertEquals(event.orderReference, 'TU0123456789ABCDEF01');
  assertEquals(event.amount, 20000);
  assertEquals(event.eventId, 'PAYMENT RECEIVED:TX9');
});

Deno.test('ClickPesa webhook without a checksum key is refused', async () => {
  const gateway = new ClickPesaGateway(new ClickPesaClient({ clientId: 'c', apiKey: 'k' }));
  assert(
    !(await gateway.verifyWebhook(new Headers(), '', {
      event: 'PAYMENT RECEIVED',
      checksum: 'x',
      data: {},
    })),
  );
});

// ---------------------------------------------------------------------------
// Snippe
// ---------------------------------------------------------------------------
Deno.test('Snippe creates a mobile payment with an idempotency key', async () => {
  const calls: Array<{ url: string; init: RequestInit }> = [];
  const client = new SnippeClient({
    apiKey: 'snp_test',
    baseUrl: 'https://snippe.test',
    sleep: noSleep,
    fetchImpl: recordingFetch(
      [
        {
          status: 201,
          body: { status: 'success', data: { reference: 'ref-uuid', status: 'pending' } },
        },
      ],
      calls,
    ),
  });
  const result = await new SnippeGateway(client).collect({
    amount: 12000.4,
    currency: 'TZS',
    phone: '0712345678',
    orderReference: 'PYAAAABBBBCCCCDDDDEE',
    description: 'x',
    customer: { name: 'Asha Juma Mrisho', email: null },
  });
  assertEquals(result, { provider_reference: 'ref-uuid', status: 'pending', redirect_url: null });

  const headers = calls[0].init.headers as Record<string, string>;
  assertEquals(calls[0].url, 'https://snippe.test/v1/payments');
  assertEquals(headers.authorization, 'Bearer snp_test');
  assertEquals(headers['idempotency-key'], 'PYAAAABBBBCCCCDDDDEE');
  const sent = JSON.parse(String(calls[0].init.body));
  assertEquals(sent.details, { amount: 12000, currency: 'TZS' });
  assertEquals(sent.phone_number, '255712345678');
  assertEquals(sent.customer.firstname, 'Asha');
  assertEquals(sent.customer.lastname, 'Juma Mrisho');
  assertEquals(sent.metadata.order_reference, 'PYAAAABBBBCCCCDDDDEE');
});

Deno.test('Snippe webhook signature covers timestamp and raw body, and expires', async () => {
  const now = 1_780_000_000_000;
  const client = new SnippeClient({ apiKey: 'k', webhookSecret: 'whsec_abc', now: () => now });
  const raw = JSON.stringify({
    id: 'evt_1',
    type: 'payment.completed',
    data: {
      reference: 'ref-1',
      status: 'completed',
      amount: { value: 5000, currency: 'TZS' },
      metadata: { order_reference: 'TUX' },
    },
  });
  const ts = String(Math.floor(now / 1000));
  const sig = await hmacSha256Hex(`${ts}.${raw}`, 'whsec_abc');

  assert(
    await client.verifyWebhookSignature(
      new Headers({ 'x-webhook-signature': sig, 'x-webhook-timestamp': ts }),
      raw,
    ),
  );
  assert(
    !(await client.verifyWebhookSignature(
      new Headers({ 'x-webhook-signature': sig, 'x-webhook-timestamp': ts }),
      raw + ' ',
    )),
  );
  const old = String(Number(ts) - 301);
  const oldSig = await hmacSha256Hex(`${old}.${raw}`, 'whsec_abc');
  assert(
    !(await client.verifyWebhookSignature(
      new Headers({ 'x-webhook-signature': oldSig, 'x-webhook-timestamp': old }),
      raw,
    )),
  );

  const event = new SnippeGateway(client).parseWebhook(JSON.parse(raw));
  assertEquals(event.eventId, 'evt_1');
  assertEquals(event.status, 'succeeded');
  assertEquals(event.providerReference, 'ref-1');
  assertEquals(event.orderReference, 'TUX');
  assertEquals(event.amount, 5000);
});

// ---------------------------------------------------------------------------
// payment-webhook
// ---------------------------------------------------------------------------
Deno.test('payment-webhook reads the gateway code from the path or query', () => {
  assertEquals(
    gatewayCodeFrom(new Request('http://x/functions/v1/payment-webhook/clickpesa')),
    'clickpesa',
  );
  assertEquals(gatewayCodeFrom(new Request('http://x/payment-webhook?provider=Snippe')), 'snippe');
});

function fakeGateway(overrides: Partial<PaymentGateway> = {}): PaymentGateway {
  return {
    code: 'snippe',
    collect: async () => ({ provider_reference: 'r', status: 'pending', redirect_url: null }),
    verifyWebhook: async () => true,
    parseWebhook: () => ({
      kind: 'payment',
      eventType: 'payment.completed',
      eventId: 'evt_1',
      providerReference: 'ref-1',
      orderReference: 'TU0000000000000000AA',
      status: 'succeeded',
      amount: 20000,
      failureReason: null,
    }),
    confirm: async () => 'succeeded',
    ...overrides,
  };
}

function webhookService(rpcCalls: Array<{ name: string; args: Record<string, unknown> }>) {
  return createSupabaseMock({
    tables: {
      payments: { select: () => ({ data: null, error: null }) },
      wallet_topups: {
        select: () => ({
          data: { id: 'topup-1', provider_id: 'prov-1', amount: 20000 },
          error: null,
        }),
      },
    },
    rpc: (name, args) => {
      rpcCalls.push({ name, args });
      return { data: 'succeeded', error: null };
    },
  });
}

Deno.test('payment-webhook credits a confirmed top-up', async () => {
  const rpcCalls: Array<{ name: string; args: Record<string, unknown> }> = [];
  const marked: string[] = [];
  const handler = createHandler('payment-webhook', (req, ctx) =>
    webhookHandle(req, ctx, {
      service: webhookService(rpcCalls),
      gateway: async () => fakeGateway(),
      insertEvent: async () => ({ id: 5, duplicate: false }),
      markEvent: async (_s, _id, status) => {
        marked.push(status);
      },
    }),
  );
  const response = await handler(
    rawRequest('http://x/functions/v1/payment-webhook/snippe', '{"id":"evt_1"}'),
  );
  assertEquals(response.status, 200);
  assertEquals(
    rpcCalls.map((c) => c.name),
    ['wallet_topup_complete'],
  );
  assertEquals(rpcCalls[0].args.p_status, 'succeeded');
  assertEquals(marked, ['processed']);
});

Deno.test('payment-webhook does not credit what the gateway has not confirmed', async () => {
  const rpcCalls: Array<{ name: string; args: Record<string, unknown> }> = [];
  const marked: string[] = [];
  const handler = createHandler('payment-webhook', (req, ctx) =>
    webhookHandle(req, ctx, {
      service: webhookService(rpcCalls),
      gateway: async () => fakeGateway({ confirm: async () => 'pending' }),
      insertEvent: async () => ({ id: 5, duplicate: false }),
      markEvent: async (_s, _id, status) => {
        marked.push(status);
      },
    }),
  );
  const response = await handler(rawRequest('http://x/functions/v1/payment-webhook/snippe', '{}'));
  // An error status makes the gateway deliver the event again.
  assertEquals(response.status, 502);
  assertEquals(rpcCalls.length, 0);
  assertEquals(marked, ['error']);
});

Deno.test('payment-webhook flags a short payment instead of crediting it', async () => {
  const rpcCalls: Array<{ name: string; args: Record<string, unknown> }> = [];
  const marked: string[] = [];
  const short = fakeGateway().parseWebhook({});
  const handler = createHandler('payment-webhook', (req, ctx) =>
    webhookHandle(req, ctx, {
      service: webhookService(rpcCalls),
      gateway: async () => fakeGateway({ parseWebhook: () => ({ ...short, amount: 100 }) }),
      insertEvent: async () => ({ id: 5, duplicate: false }),
      markEvent: async (_s, _id, status) => {
        marked.push(status);
      },
    }),
  );
  await handler(rawRequest('http://x/functions/v1/payment-webhook/snippe', '{}'));
  assertEquals(rpcCalls.length, 0);
  assertEquals(marked, ['error']);
});

Deno.test('payment-webhook rejects a bad signature before recording anything', async () => {
  let inserted = false;
  const handler = createHandler('payment-webhook', (req, ctx) =>
    webhookHandle(req, ctx, {
      service: webhookService([]),
      gateway: async () => fakeGateway({ verifyWebhook: async () => false }),
      insertEvent: async () => {
        inserted = true;
        return { id: 1, duplicate: false };
      },
    }),
  );
  const response = await handler(rawRequest('http://x/functions/v1/payment-webhook/snippe', '{}'));
  assertEquals(response.status, 401);
  assertEquals(inserted, false);
});

Deno.test('payment-webhook stops at a duplicate delivery', async () => {
  const rpcCalls: Array<{ name: string; args: Record<string, unknown> }> = [];
  const handler = createHandler('payment-webhook', (req, ctx) =>
    webhookHandle(req, ctx, {
      service: webhookService(rpcCalls),
      gateway: async () => fakeGateway(),
      insertEvent: async () => ({ id: 0, duplicate: true }),
    }),
  );
  const response = await handler(rawRequest('http://x/functions/v1/payment-webhook/snippe', '{}'));
  assertEquals((await response.json()).data, { duplicate: true });
  assertEquals(rpcCalls.length, 0);
});

Deno.test('payment-webhook refuses an unknown provider', async () => {
  const handler = createHandler('payment-webhook', (req, ctx) =>
    webhookHandle(req, ctx, { service: webhookService([]) }),
  );
  const response = await handler(rawRequest('http://x/functions/v1/payment-webhook/paypal', '{}'));
  assertEquals(response.status, 422);
});
