// deno-lint-ignore-file require-await
import { assertEquals } from 'jsr:@std/assert@1.0.14';
import { createHandler } from '../_shared/handler.ts';
import { fakeAuthDeps, jsonRequest } from './fixtures.ts';
import { createSupabaseMock, type TableMock } from './mocks.ts';
import { handle } from '../admin-fleet-create/handler.ts';
import type { AccountStore } from '../admin-staff-create/handler.ts';

const CALLER = '00000000-0000-4000-8000-000000000001';
const OWNER = '00000000-0000-4000-8000-000000000077';
const FLEET = '33333333-3333-4333-8333-333333333333';
const COUNTRY = '11111111-1111-4111-8111-111111111111';
const CITY = '22222222-2222-4222-8222-222222222222';

type Calls = {
  created: string[];
  deleted: string[];
  profile: Record<string, unknown> | null;
  grant: Record<string, unknown> | null;
  onboard: Record<string, unknown> | null;
  audit: Record<string, unknown> | null;
};

function setup(
  options: {
    tables?: Record<string, TableMock>;
    onboard?: { code: string; message: string } | null;
    permission?: boolean;
  } = {},
) {
  const calls: Calls = {
    created: [],
    deleted: [],
    profile: null,
    grant: null,
    onboard: null,
    audit: null,
  };
  const service = createSupabaseMock({
    tables: {
      cities: {
        select: () => ({ data: { id: CITY, country_id: COUNTRY, is_active: true }, error: null }),
      },
      profiles: {
        select: () => ({ data: null, error: null }),
        upsert: (ctx) => {
          calls.profile = ctx.payload as Record<string, unknown>;
          return { data: null, error: null };
        },
      },
      admin_roles: {
        insert: (ctx) => {
          calls.grant = ctx.payload as Record<string, unknown>;
          return { data: null, error: null };
        },
      },
      fleets: { select: () => ({ data: { registration_number: 'FLT-2026-00042' }, error: null }) },
      admin_actions_log: {
        insert: (ctx) => {
          calls.audit = ctx.payload as Record<string, unknown>;
          return { data: null, error: null };
        },
      },
      ...options.tables,
    },
  });
  const caller = createSupabaseMock({
    rpc: (name, args) => {
      if (name === 'admin_onboard_fleet') calls.onboard = args;
      return options.onboard
        ? { data: null, error: options.onboard }
        : { data: FLEET, error: null };
    },
  });
  const accounts: AccountStore = {
    createUser: async ({ email }) => {
      calls.created.push(email);
      return { id: OWNER };
    },
    deleteUser: async (id) => {
      calls.deleted.push(id);
    },
  };
  const handler = createHandler('admin-fleet-create', (req, ctx) =>
    handle(req, ctx, {
      auth: fakeAuthDeps(
        { checkPermission: async () => options.permission ?? true },
        {
          primary_role: 'admin',
        },
      ),
      service,
      caller: () => caller,
      accounts,
      password: () => 'Temp-Pass_1234xyz',
    }),
  );
  return { calls, handler };
}

const body = {
  fleet_id: FLEET,
  fleet_name: 'Mwanza Movers',
  city_id: CITY,
  owner_email: 'Owner@Fleet.example',
  owner_full_name: 'Neema Owner',
  owner_phone: '+255712345678',
};
const request = (b: Record<string, unknown>) =>
  jsonRequest('http://localhost/functions/v1/admin-fleet-create', { body: b });

Deno.test(
  'admin-fleet-create makes the owner account, role and the fleet as the caller',
  async () => {
    const { calls, handler } = setup();
    const response = await handler(request(body));
    const json = await response.json();

    assertEquals(response.status, 201);
    assertEquals(json.data.owner_profile_id, OWNER);
    assertEquals(json.data.registration_number, 'FLT-2026-00042');
    assertEquals(json.data.temporary_password, 'Temp-Pass_1234xyz');
    assertEquals(calls.created, ['owner@fleet.example']);
    assertEquals(calls.profile?.primary_role, 'fleet_owner');
    assertEquals(calls.profile?.default_country_id, COUNTRY);
    assertEquals(calls.grant?.role_name, 'fleet_owner');
    assertEquals(calls.grant?.country_id, COUNTRY);
    assertEquals(calls.grant?.granted_by, CALLER);
    assertEquals(calls.onboard, {
      p_id: FLEET,
      p_city: CITY,
      p_name: 'Mwanza Movers',
      p_owner: OWNER,
    });
    assertEquals(calls.audit?.action, 'created_fleet_owner_account');
    assertEquals(JSON.stringify(calls.audit).includes('Temp-Pass'), false);
    assertEquals(calls.deleted, []);
  },
);

Deno.test('admin-fleet-create refuses callers without manage_fleets', async () => {
  const { calls, handler } = setup({ permission: false });
  const response = await handler(request(body));
  assertEquals(response.status, 403);
  assertEquals(calls.created, []);
});

Deno.test('admin-fleet-create never reuses an existing account', async () => {
  const { calls, handler } = setup({
    tables: { profiles: { select: () => ({ data: { id: 'someone' }, error: null }) } },
  });
  const response = await handler(request(body));
  assertEquals(response.status, 409);
  assertEquals(calls.created, []);
});

Deno.test('admin-fleet-create deletes the new account when the fleet is refused', async () => {
  const { calls, handler } = setup({
    onboard: { code: '42501', message: 'insufficient_privilege' },
  });
  const response = await handler(request(body));
  assertEquals(response.status, 403);
  assertEquals(calls.deleted, [OWNER]);
  assertEquals(calls.audit, null);
});

Deno.test('admin-fleet-create refuses an inactive city before making an account', async () => {
  const { calls, handler } = setup({
    tables: {
      cities: {
        select: () => ({ data: { id: CITY, country_id: COUNTRY, is_active: false }, error: null }),
      },
    },
  });
  const response = await handler(request(body));
  assertEquals(response.status, 422);
  assertEquals(calls.created, []);
});
