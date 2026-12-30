// deno-lint-ignore-file require-await
import { assertEquals } from 'jsr:@std/assert@1.0.14';
import { createHandler } from '../_shared/handler.ts';
import { fakeAuthDeps, jsonRequest } from './fixtures.ts';
import { createSupabaseMock } from './mocks.ts';
import { handle } from '../quote-calculate/handler.ts';

const vehicleTypeId = '11111111-1111-4111-8111-111111111111';

function request(token?: string | null): Request {
  return jsonRequest('http://localhost/functions/v1/quote-calculate', {
    token,
    body: {
      pickup: { lat: -6.7924, lng: 39.2083, address: 'Kariakoo, Dar es Salaam' },
      destination: { lat: -6.7468, lng: 39.2762, address: 'Mbezi Beach, Dar es Salaam' },
      vehicle_type_id: vehicleTypeId,
      stop_count: 2,
      cargo_description: 'Two sealed boxes',
      declared_value_tzs: 250000,
      distance_km: 0.01,
      duration_min: 1,
    },
  });
}

Deno.test('quote-calculate rejects a missing bearer token', async () => {
  const handler = createHandler('quote-calculate', (req, ctx) =>
    handle(req, ctx, {
      auth: fakeAuthDeps({ verifyToken: async () => null }),
      mapsDistance: async () => ({ distance_km: 1, duration_min: 1 }),
    }),
  );

  const response = await handler(request(null));
  const body = await response.json();

  assertEquals(response.status, 401);
  assertEquals(body.data, null);
  assertEquals(body.error.code, 'unauthorized');
});

Deno.test('quote-calculate calls the Phase 4 RPC with provider distance', async () => {
  const captured: { args: Record<string, unknown> | null } = { args: null };
  const client = createSupabaseMock({
    rpc(name, args) {
      if (name === 'quote_calculate_and_persist') {
        captured.args = args;
        return { data: '22222222-2222-4222-8222-222222222222', error: null };
      }
      return { data: null, error: null };
    },
    tables: {
      quotes: {
        select: () => ({
          data: {
            pricing_breakdown_snapshot: { total: 12500, currency: 'TZS' },
            expires_at: '2026-10-29T00:00:00.000Z',
          },
          error: null,
        }),
      },
    },
  });

  const handler = createHandler('quote-calculate', (req, ctx) =>
    handle(req, ctx, {
      auth: fakeAuthDeps(),
      service: client,
      userClient: () => client,
      mapsDistance: async () => ({ distance_km: 14.5, duration_min: 31.2 }),
    }),
  );

  const response = await handler(request());
  const body = await response.json();

  assertEquals(response.status, 201);
  assertEquals(body.error, null);
  assertEquals(body.data.quote_id, '22222222-2222-4222-8222-222222222222');
  assertEquals(body.data.breakdown.total, 12500);
  assertEquals(body.data.expires_at, '2026-10-29T00:00:00.000Z');
  assertEquals(captured.args?.p_distance_km, 14.5);
  assertEquals(captured.args?.p_duration_min, 31.2);
  assertEquals(captured.args?.p_cargo_description, 'Two sealed boxes');
  assertEquals(captured.args?.p_declared_value_tzs, 250000);
  assertEquals(captured.args?.p_pickup_location, 'SRID=4326;POINT(39.2083 -6.7924)');
});

Deno.test('quote-calculate uses a fresh distance cache hit without a provider client', async () => {
  const captured: { args: Record<string, unknown> | null } = { args: null };
  const client = createSupabaseMock({
    rpc(name, args) {
      if (name === 'quote_calculate_and_persist') {
        captured.args = args;
        return { data: '33333333-3333-4333-8333-333333333333', error: null };
      }
      return { data: null, error: null };
    },
    tables: {
      distance_cache: {
        select: () => ({ data: { distance_km: 9.5, duration_min: 20 }, error: null }),
      },
      quotes: {
        select: () => ({
          data: {
            pricing_breakdown_snapshot: { total: 9000, currency: 'TZS' },
            expires_at: '2026-10-29T00:00:00.000Z',
          },
          error: null,
        }),
      },
    },
  });

  const handler = createHandler('quote-calculate', (req, ctx) =>
    handle(req, ctx, {
      auth: fakeAuthDeps(),
      service: client,
      userClient: () => client,
    }),
  );

  const response = await handler(request());
  const body = await response.json();

  assertEquals(response.status, 201);
  assertEquals(body.data.quote_id, '33333333-3333-4333-8333-333333333333');
  assertEquals(captured.args?.p_distance_km, 9.5);
  assertEquals(captured.args?.p_duration_min, 20);
});

Deno.test(
  'quote-calculate prices every leg of a multi-stop route and resolves a promo code',
  async () => {
    const captured: { args: Record<string, unknown> | null; promoFilter: unknown } = {
      args: null,
      promoFilter: null,
    };
    const legs: string[] = [];
    const client = createSupabaseMock({
      rpc(name, args) {
        if (name === 'quote_calculate_and_persist') {
          captured.args = args;
          return { data: '44444444-4444-4444-8444-444444444444', error: null };
        }
        return { data: null, error: null };
      },
      tables: {
        promo_codes: {
          select: (context) => {
            captured.promoFilter = context.filters;
            return { data: { id: '55555555-5555-4555-8555-555555555555' }, error: null };
          },
        },
        quotes: {
          select: () => ({
            data: { pricing_breakdown_snapshot: {}, expires_at: '2026-10-29T00:00:00.000Z' },
            error: null,
          }),
        },
      },
    });

    const handler = createHandler('quote-calculate', (req, ctx) =>
      handle(req, ctx, {
        auth: fakeAuthDeps(),
        service: client,
        userClient: () => client,
        mapsDistance: async (origin, destination) => {
          legs.push(`${origin.lat}->${destination.lat}`);
          return { distance_km: 2.5, duration_min: 7 };
        },
      }),
    );

    const response = await handler(
      jsonRequest('http://localhost/functions/v1/quote-calculate', {
        body: {
          pickup: { lat: -6.79, lng: 39.2, address: 'Kariakoo' },
          destination: { lat: -6.74, lng: 39.27, address: 'Mbezi Beach' },
          stops: [
            { lat: -6.78, lng: 39.21, address: 'Upanga' },
            { lat: -6.77, lng: 39.24, address: 'Msasani' },
          ],
          vehicle_type_id: vehicleTypeId,
          loading_help: true,
          promo_code: ' welcome10 ',
        },
      }),
    );

    assertEquals(response.status, 201);
    assertEquals(legs, ['-6.79->-6.78', '-6.78->-6.77', '-6.77->-6.74']);
    assertEquals(captured.args?.p_distance_km, 7.5);
    assertEquals(captured.args?.p_duration_min, 21);
    assertEquals(captured.args?.p_stop_count, 4);
    assertEquals(captured.args?.p_loading_help, true);
    assertEquals(captured.args?.p_unloading_help, false);
    assertEquals(captured.args?.p_promo_code_id, '55555555-5555-4555-8555-555555555555');
    assertEquals((captured.args?.p_waypoints as unknown[]).length, 2);
  },
);

Deno.test('quote-calculate rejects an unknown promo code', async () => {
  const client = createSupabaseMock({
    tables: { promo_codes: { select: () => ({ data: null, error: null }) } },
  });
  const handler = createHandler('quote-calculate', (req, ctx) =>
    handle(req, ctx, {
      auth: fakeAuthDeps(),
      service: client,
      userClient: () => client,
      mapsDistance: async () => ({ distance_km: 1, duration_min: 1 }),
    }),
  );

  const response = await handler(
    jsonRequest('http://localhost/functions/v1/quote-calculate', {
      body: {
        pickup: { lat: -6.79, lng: 39.2, address: 'Kariakoo' },
        destination: { lat: -6.74, lng: 39.27, address: 'Mbezi Beach' },
        vehicle_type_id: vehicleTypeId,
        promo_code: 'NOPE99',
      },
    }),
  );
  const body = await response.json();

  assertEquals(response.status, 422);
  assertEquals(body.error.message, 'Promo code NOPE99 does not exist');
});

function serviceRequest(body: Record<string, unknown>): Request {
  return jsonRequest('http://localhost/functions/v1/quote-calculate', {
    body: {
      pickup: { lat: -6.79, lng: 39.2, address: 'Kariakoo' },
      destination: { lat: -6.74, lng: 39.27, address: 'Mbezi Beach' },
      vehicle_type_id: vehicleTypeId,
      ...body,
    },
  });
}

function serviceHandler(calls: Array<{ name: string; args: Record<string, unknown> }>) {
  const client = createSupabaseMock({
    rpc(name, args) {
      calls.push({ name, args });
      if (name === 'quote_calculate_and_persist') {
        return { data: '66666666-6666-4666-8666-666666666666', error: null };
      }
      return { data: null, error: null };
    },
    tables: {
      quotes: {
        select: () => ({
          data: { pricing_breakdown_snapshot: {}, expires_at: '2026-10-29T00:00:00.000Z' },
          error: null,
        }),
      },
    },
  });
  return createHandler('quote-calculate', (req, ctx) =>
    handle(req, ctx, {
      auth: fakeAuthDeps(),
      service: client,
      userClient: () => client,
      mapsDistance: async () => ({ distance_km: 5, duration_min: 12 }),
    }),
  );
}

Deno.test('quote-calculate attaches a service and its details after pricing', async () => {
  const calls: Array<{ name: string; args: Record<string, unknown> }> = [];
  const details = {
    bus_operator: 'Example Coach',
    destination_town: 'Mbeya',
    receiving_station: 'Mbeya bus stand',
    receiver_phone: '+255700000000',
  };
  const response = await serviceHandler(calls)(
    serviceRequest({ service_type: 'tuma_mkoani', service_details: details }),
  );
  const body = await response.json();

  assertEquals(response.status, 201);
  assertEquals(body.data.service_type, 'tuma_mkoani');
  assertEquals(
    calls.map((c) => c.name),
    ['quote_calculate_and_persist', 'quote_set_service'],
  );
  assertEquals(calls[1].args, {
    p_quote_id: '66666666-6666-4666-8666-666666666666',
    p_service_type: 'tuma_mkoani',
    p_service_details: details,
  });
});

Deno.test('quote-calculate leaves a plain booking as general', async () => {
  const calls: Array<{ name: string; args: Record<string, unknown> }> = [];
  const response = await serviceHandler(calls)(serviceRequest({}));
  const body = await response.json();

  assertEquals(response.status, 201);
  assertEquals(body.data.service_type, 'general');
  assertEquals(
    calls.map((c) => c.name),
    ['quote_calculate_and_persist'],
  );
});

Deno.test('quote-calculate rejects missing or unknown service details', async () => {
  const calls: Array<{ name: string; args: Record<string, unknown> }> = [];
  const handler = serviceHandler(calls);

  const missing = await handler(
    serviceRequest({ service_type: 'pokea_mkoani', service_details: { bus_operator: 'X' } }),
  );
  assertEquals(missing.status, 422);

  const unknownKey = await handler(
    serviceRequest({
      service_type: 'delivery',
      service_details: { recipient_name: 'A', recipient_phone: '0700000000', extra: 1 },
    }),
  );
  assertEquals(unknownKey.status, 422);

  const unscheduledMove = await handler(
    serviceRequest({
      service_type: 'kuhama',
      service_details: { move_kind: 'house', move_size: 'two_bedroom' },
    }),
  );
  assertEquals(unscheduledMove.status, 422);
  assertEquals(calls.length, 0);
});

Deno.test('quote-calculate never sends weight or volume to pricing', async () => {
  const calls: Array<{ name: string; args: Record<string, unknown> }> = [];
  const response = await serviceHandler(calls)(
    serviceRequest({ cargo_weight_kg: 950, cargo_volume_m3: 4 }),
  );
  assertEquals(response.status, 201);
  assertEquals(calls[0].args.p_cargo_weight_kg, null);
  assertEquals(calls[0].args.p_cargo_volume_m3, null);
});
