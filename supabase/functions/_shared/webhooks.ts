import type { SupabaseClient } from './db.ts';
import { InternalError, ValidationError } from './errors.ts';

export async function insertWebhook(
  service: SupabaseClient,
  input: {
    providerId: string;
    eventType: string;
    eventId: string | null;
    providerReference: string | null;
    payload: Record<string, unknown>;
    signatureHeader: string | null;
  },
): Promise<{ id: number; duplicate: boolean }> {
  if (!input.eventId?.trim()) {
    throw new ValidationError('Webhook event id is required');
  }
  if (!input.eventType.trim()) {
    throw new ValidationError('Webhook event type is required');
  }

  const { data, error } = await service.rpc('record_payment_webhook', {
    p_provider_id: input.providerId,
    p_event_type: input.eventType,
    p_event_id: input.eventId,
    p_provider_reference: input.providerReference,
    p_payload: input.payload,
    p_signature_header: input.signatureHeader,
  });
  if (error) throw error;

  const row = (Array.isArray(data) ? data[0] : data) as
    { webhook_id?: unknown; duplicate?: unknown } | null | undefined;
  if (!row) throw new InternalError('Webhook insert returned no row');

  return {
    id: Number(row.webhook_id ?? 0),
    duplicate: Boolean(row.duplicate),
  };
}

export async function markWebhook(
  service: SupabaseClient,
  id: number,
  status: 'processed' | 'ignored' | 'error',
  processingError?: string,
): Promise<void> {
  if (!id) return;
  const { error } = await service
    .from('payment_webhooks')
    .update({
      processing_status: status,
      processing_error: processingError ?? null,
      processed_at: new Date().toISOString(),
    })
    .eq('id', id);
  if (error) throw error;
}
