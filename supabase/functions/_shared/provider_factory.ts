import { ProviderUnavailableError } from './errors.ts';
import { readOptionalSecret, readSecret } from './vault.ts';
import { SelcomClient } from './providers/selcom.ts';
import { FlutterwaveClient } from './providers/flutterwave.ts';
import { ClickPesaClient } from './providers/clickpesa.ts';
import { SnippeClient } from './providers/snippe.ts';
import { MesejiClient } from './providers/meseji.ts';
import { BrevoClient } from './providers/brevo.ts';
import { FcmClient, parseServiceAccount } from './providers/fcm.ts';
import { GoogleMapsClient } from './providers/google_maps.ts';
import type { FetchLike } from './providers/base.ts';

export async function selcomClient(
  requestId?: string,
  fetchImpl?: FetchLike,
): Promise<SelcomClient> {
  const apiKey = await readOptionalSecret('SELCOM_API_KEY');
  const apiSecret = await readOptionalSecret('SELCOM_API_SECRET');
  if (!apiKey || !apiSecret) {
    throw new ProviderUnavailableError('selcom', 'Selcom credentials are not configured');
  }
  return new SelcomClient({
    apiKey,
    apiSecret,
    vendorId: (await readOptionalSecret('SELCOM_VENDOR_ID')) ?? undefined,
    webhookSecret: (await readOptionalSecret('SELCOM_WEBHOOK_SECRET')) ?? undefined,
    baseUrl: Deno.env.get('SELCOM_BASE_URL') ?? undefined,
    requestId,
    fetchImpl,
  });
}

export async function flutterwaveClient(
  requestId?: string,
  fetchImpl?: FetchLike,
): Promise<FlutterwaveClient> {
  const secretKey = await readOptionalSecret('FLUTTERWAVE_SECRET_KEY');
  if (!secretKey) {
    throw new ProviderUnavailableError('flutterwave', 'Flutterwave credentials are not configured');
  }
  return new FlutterwaveClient({
    secretKey,
    secretHash:
      (await readOptionalSecret('FLUTTERWAVE_WEBHOOK_SECRET')) ??
      (await readOptionalSecret('FLUTTERWAVE_SECRET_HASH')) ??
      undefined,
    baseUrl: Deno.env.get('FLUTTERWAVE_BASE_URL') ?? undefined,
    redirectUrl: Deno.env.get('FLUTTERWAVE_REDIRECT_URL') ?? undefined,
    requestId,
    fetchImpl,
  });
}

export async function clickPesaClient(
  requestId?: string,
  fetchImpl?: FetchLike,
): Promise<ClickPesaClient> {
  const clientId = await readOptionalSecret('CLICKPESA_CLIENT_ID');
  const apiKey = await readOptionalSecret('CLICKPESA_API_KEY');
  if (!clientId || !apiKey) {
    throw new ProviderUnavailableError('clickpesa', 'ClickPesa credentials are not configured');
  }
  return new ClickPesaClient({
    clientId,
    apiKey,
    checksumKey: (await readOptionalSecret('CLICKPESA_CHECKSUM_KEY')) ?? undefined,
    baseUrl: Deno.env.get('CLICKPESA_BASE_URL') ?? undefined,
    requestId,
    fetchImpl,
  });
}

export async function snippeClient(
  requestId?: string,
  fetchImpl?: FetchLike,
): Promise<SnippeClient> {
  const apiKey = (await readOptionalSecret('SNIPPE_API_KEY'))?.trim();
  if (!apiKey) {
    throw new ProviderUnavailableError('snippe', 'Snippe API key is not configured');
  }
  // A line break or a masked key (snp_••••) cannot be sent as a header: fetch
  // would throw, which looks like Snippe being down.
  if (!/^[\x21-\x7e]+$/.test(apiKey)) {
    throw new ProviderUnavailableError(
      'snippe',
      'Snippe API key is not configured correctly: SNIPPE_API_KEY has a space, line break or hidden character',
    );
  }
  return new SnippeClient({
    apiKey,
    webhookSecret: (await readOptionalSecret('SNIPPE_WEBHOOK_SECRET'))?.trim() || undefined,
    baseUrl: Deno.env.get('SNIPPE_BASE_URL') ?? undefined,
    requestId,
    fetchImpl,
  });
}

export async function mesejiClient(
  requestId?: string,
  fetchImpl?: FetchLike,
): Promise<MesejiClient> {
  const apiKey = await readOptionalSecret('MESEJI_API_KEY');
  if (!apiKey) {
    throw new ProviderUnavailableError('meseji', 'Meseji API key is not configured');
  }
  return new MesejiClient({
    apiKey,
    senderId: Deno.env.get('MESEJI_SENDER_ID') ?? 'SAFESHIFT',
    baseUrl: Deno.env.get('MESEJI_BASE_URL') ?? undefined,
    requestId,
    fetchImpl,
  });
}

export async function brevoClient(requestId?: string, fetchImpl?: FetchLike): Promise<BrevoClient> {
  const apiKey = await readOptionalSecret('BREVO_API_KEY');
  if (!apiKey) {
    throw new ProviderUnavailableError('brevo', 'Brevo API key is not configured');
  }
  return new BrevoClient({
    apiKey,
    from: Deno.env.get('BREVO_SENDER') ?? 'SafeShift <noreply@safeshift.app>',
    baseUrl: Deno.env.get('BREVO_BASE_URL') ?? undefined,
    requestId,
    fetchImpl,
  });
}

export async function fcmClient(requestId?: string, fetchImpl?: FetchLike): Promise<FcmClient> {
  const raw = await readOptionalSecret('FCM_SERVICE_ACCOUNT_JSON');
  if (!raw) {
    throw new ProviderUnavailableError('fcm', 'FCM service account is not configured');
  }
  return new FcmClient({
    serviceAccount: parseServiceAccount(raw),
    requestId,
    fetchImpl,
  });
}

export async function googleMapsClient(
  requestId?: string,
  fetchImpl?: FetchLike,
): Promise<GoogleMapsClient> {
  // Prefer a dedicated server key. GOOGLE_MAPS_API_KEY is shared with the
  // mobile clients and may be restricted to an Android bundle id, which the
  // Routes API calls from the Edge Function would then be rejected by.
  const apiKey =
    (await readOptionalSecret('GOOGLE_MAPS_SERVER_API_KEY')) ??
    (await readOptionalSecret('GOOGLE_MAPS_API_KEY'));
  if (!apiKey) {
    throw new ProviderUnavailableError('google_maps', 'Google Maps API key is not configured');
  }
  return new GoogleMapsClient({
    apiKey,
    baseUrl: Deno.env.get('GOOGLE_MAPS_BASE_URL') ?? undefined,
    routesBaseUrl: Deno.env.get('GOOGLE_MAPS_ROUTES_BASE_URL') ?? undefined,
    requestId,
    fetchImpl,
  });
}

export function providerSecret(name: string): Promise<string> {
  return readSecret(name);
}
