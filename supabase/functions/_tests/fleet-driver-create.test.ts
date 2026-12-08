// deno-lint-ignore-file require-await
import { assertEquals } from 'jsr:@std/assert@1.0.14';
import { createHandler } from '../_shared/handler.ts';
import { fakeAuthDeps, jsonRequest } from './fixtures.ts';
import { createSupabaseMock, type TableMock } from './mocks.ts';
import { type DriverAccountStore, handle } from '../fleet-driver-create/handler.ts';

const DRIVER = '00000000-0000-4000-8000-000000000055';
const FLEET = '33333333-3333-4333-8333-333333333333';
const COUNTRY = '11111111-1111-4111-8111-111111111111';
const CITY = '22222222-2222-4222-8222-222222222222';

type Calls = {
  created: string[];
  deleted: string[];
  profile: Record<string, unknown> | null;
  driver: Record<string, unknown> | null;
  member: Record<string, unknown> | null;
  phoneLookup: unknown;
};

function setup(
  options: {
    allowed?: boolean;
    tables?: Record<string, TableMock>;
    memberError?: boolean;
  } = {},
) {
  const calls: Calls = {
    created: [],
    deleted: [],
    profile: null,
    driver: null,
    member: null,
    phoneLookup: null,
  };
  const service = createSupabaseMock({
    tables: {
      fleets: {
        select: () => ({
          data: { id: FLEET, country_id: COUNTRY, primary_city_id: CITY, is_active: true },
          error: null,
        }),
      },
      cities: {
        select: () => ({
          data: { id: CITY, country_id: COUNTRY, is_active: true },
          error: null,
        }),
      },
      profiles: {
        select: (ctx) => {
          calls.phoneLookup = ctx.filters.find(([c]) => c === 'in:phone')?.[1] ?? calls.phoneLookup;
          return { data: null, error: null };
        },
        upsert: (ctx) => {
          calls.profile = ctx.payload as Record<string, unknown>;
          return { data: null, error: null };
        },
      },
      drivers: {
        insert: (ctx) => {
          calls.driver = ctx.payload as Record<string, unknown>;
          return { data: null, error: null };
        },
      },
      fleet_members: {
        insert: (ctx) => {
          calls.member = ctx.payload as Record<string, unknown>;
          return options.memberError
            ? { data: null, error: { message: 'boom', code: 'XX000' } }
            : { data: null, error: null };
        },
      },
      admin_actions_log: { insert: () => ({ data: null, error: null }) },
      ...options.tables,
    },
  });
  const caller = createSupabaseMock({
    rpc: (name) => ({
      data: name === 'fleet_can_manage' ? (options.allowed ?? true) : null,
      error: null,
    }),
  });
  const accounts: DriverAccountStore = {
    createUser: async ({ phone }) => {
      calls.created.push(phone);
      return { id: DRIVER };
    },
    deleteUser: async (id) => {
      calls.deleted.push(id);
    },
  };
  const handler = createHandler('fleet-driver-create', (req, ctx) =>
    handle(req, ctx, {
      auth: fakeAuthDeps({}, { primary_role: 'fleet_owner' }),
      service,
      caller: () => caller,
      accounts,
    }),
  );
  return { calls, handler };
}

const body = {
  fleet_id: FLEET,
  full_name: 'Juma Dereva',
  phone: '+255712345678',
  home_city_id: CITY,
  licence_number: 'DL-1',
  licence_expiry: '2031-06-30',
};
const request = (b: Record<string, unknown>) =>
  jsonRequest('http://localhost/functions/v1/fleet-driver-create', { body: b });

Deno.test(
  'fleet-driver-create makes the driver account, driver record and membership',
  async () => {
    const { calls, handler } = setup();
    const response = await handler(request(body));
    const json = await response.json();
    assertEquals(response.status, 201);
    assertEquals(json.data.driver_id, DRIVER);
    assertEquals(calls.created, ['+255712345678']);
    assertEquals(calls.phoneLookup, ['+255712345678', '255712345678']);
    assertEquals(calls.profile?.primary_role, 'driver');
    assertEquals(calls.profile?.default_country_id, COUNTRY);
    assertEquals(calls.driver?.current_fleet_id, FLEET);
    assertEquals(calls.driver?.home_city_id, CITY);
    assertEquals(calls.driver?.verification_status, 'pending');
    assertEquals(calls.member, { fleet_id: FLEET, driver_id: DRIVER, role: 'driver' });
    assertEquals(calls.deleted, []);
  },
);

Deno.test('fleet-driver-create refuses someone who cannot manage the fleet', async () => {
  const { calls, handler } = setup({ allowed: false });
  const response = await handler(request(body));
  assertEquals(response.status, 403);
  assertEquals(calls.created, []);
});

Deno.test('fleet-driver-create never takes over an existing account', async () => {
  const { calls, handler } = setup({
    tables: { profiles: { select: () => ({ data: { id: 'someone' }, error: null }) } },
  });
  const response = await handler(request(body));
  assertEquals(response.status, 409);
  assertEquals(calls.created, []);
});

Deno.test(
  'fleet-driver-create deletes the account when the membership cannot be written',
  async () => {
    const { calls, handler } = setup({ memberError: true });
    const response = await handler(request(body));
    assertEquals(response.status >= 400, true);
    assertEquals(calls.deleted, [DRIVER]);
  },
);

Deno.test('fleet-driver-create requires the licence, as the driver app does', async () => {
  const { calls, handler } = setup();
  const response = await handler(request({ ...body, licence_number: '', licence_expiry: '' }));
  assertEquals(response.status, 422);
  assertEquals(calls.created, []);
});

Deno.test('fleet-driver-create refuses an expired licence before making an account', async () => {
  const { calls, handler } = setup();
  const response = await handler(request({ ...body, licence_expiry: '2001-01-01' }));
  assertEquals(response.status, 422);
  assertEquals(calls.created, []);
});
