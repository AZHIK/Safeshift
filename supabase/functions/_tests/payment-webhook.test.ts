import { assertEquals } from 'jsr:@std/assert@1.0.14';
import { createSupabaseMock } from './mocks.ts';
import { insertWebhook } from '../_shared/webhooks.ts';

const provider = { id: '44444444-4444-4444-8444-444444444444', webhook_secret_reference: null };
Deno.test('insertWebhook uses the atomic dedupe RPC and returns the new row id', async () => {
  let rpcName = '';
  let rpcArgs: Record<string, unknown> = {};
  const service = createSupabaseMock({
    rpc(name, args) {
      rpcName = name;
      rpcArgs = args;
      return { data: [{ webhook_id: 9, duplicate: false }], error: null };
    },
  });

  const result = await insertWebhook(service, {
    providerId: provider.id,
    eventType: 'payment.updated',
    eventId: 'event-1',
    providerReference: 'provider-ref-1',
    payload: { data: { status: 'success' } },
    signatureHeader: 'signature',
  });

  assertEquals(result, { id: 9, duplicate: false });
  assertEquals(rpcName, 'record_payment_webhook');
  assertEquals(rpcArgs.p_event_id, 'event-1');
  assertEquals(rpcArgs.p_signature_header, 'signature');
});

Deno.test('insertWebhook reports a duplicate from the dedupe RPC', async () => {
  const service = createSupabaseMock({
    rpc: () => ({ data: [{ webhook_id: null, duplicate: true }], error: null }),
  });

  const result = await insertWebhook(service, {
    providerId: provider.id,
    eventType: 'payment.updated',
    eventId: 'event-1',
    providerReference: null,
    payload: { data: { status: 'success' } },
    signatureHeader: null,
  });

  assertEquals(result, { id: 0, duplicate: true });
});
