// deno-lint-ignore-file require-await
import { assertEquals, assertMatch } from 'jsr:@std/assert@1.0.14';
import { createHandler } from '../_shared/handler.ts';
import { fakeAuthDeps, jsonRequest } from './fixtures.ts';
import { createSupabaseMock, type TableMock } from './mocks.ts';
import { type AccountStore, handle, temporaryPassword } from '../admin-staff-create/handler.ts';

const CALLER = '00000000-0000-4000-8000-000000000001';
const NEW_USER = '00000000-0000-4000-8000-000000000099';
const COUNTRY = '11111111-1111-4111-8111-111111111111';
const CITY = '22222222-2222-4222-8222-222222222222';

type Calls = {
  created: string[];
  deleted: string[];
  profile: Record<string, unknown> | null;
  grant: Record<string, unknown> | null;
  audit: Record<string, unknown> | null;
};

function setup(
  options: {
    tables?: Record<string, TableMock>;
    accounts?: Partial<AccountStore>;
    permission?: boolean;
  } = {},
) {
  const calls: Calls = { created: [], deleted: [], profile: null, grant: null, audit: null };
  const service = createSupabaseMock({
    tables: {
      admin_role_definitions: {
        select: (ctx) => {
          const name = ctx.filters.find(([column]) => column === 'role_name')?.[1];
          return {
            data: ['support_agent', 'super_admin'].includes(String(name))
              ? { role_name: name, label: name === 'super_admin' ? 'Super admin' : 'Support agent' }
              : null,
            error: null,
          };
        },
      },
      admin_roles: {
        select: () => ({ data: [], error: null }),
        insert: (ctx) => {
          calls.grant = ctx.payload as Record<string, unknown>;
          return { data: { id: 'grant-1' }, error: null };
        },
      },
      profiles: {
        select: () => ({ data: null, error: null }),
        upsert: (ctx) => {
          calls.profile = ctx.payload as Record<string, unknown>;
          return { data: null, error: null };
        },
      },
      cities: { select: () => ({ data: { id: CITY, country_id: COUNTRY }, error: null }) },
      admin_actions_log: {
        insert: (ctx) => {
          calls.audit = ctx.payload as Record<string, unknown>;
          return { data: null, error: null };
        },
      },
      ...options.tables,
    },
  });
  const accounts: AccountStore = {
    createUser: async ({ email }) => {
      calls.created.push(email);
      return { id: NEW_USER };
    },
    deleteUser: async (id) => {
      calls.deleted.push(id);
    },
    ...options.accounts,
  };
  const handler = createHandler('admin-staff-create', (req, ctx) =>
    handle(req, ctx, {
      auth: fakeAuthDeps(
        { checkPermission: async () => options.permission ?? true },
        { primary_role: 'admin' },
      ),
      service,
      accounts,
      password: () => 'Temp-Pass_1234xyz',
    }),
  );
  return { calls, handler };
}

function request(body: Record<string, unknown>) {
  return jsonRequest('http://localhost/functions/v1/admin-staff-create', { body });
}

Deno.test('admin-staff-create makes the account, profile, role grant and audit entry', async () => {
  const { calls, handler } = setup();
  const response = await handler(
    request({
      email: 'Amina@SafeShift.example',
      full_name: 'Amina Juma',
      phone: '+255712345678',
      role_name: 'support_agent',
      country_id: COUNTRY,
      city_id: CITY,
    }),
  );
  const body = await response.json();

  assertEquals(response.status, 201);
  assertEquals(body.data.profile_id, NEW_USER);
  assertEquals(body.data.temporary_password, 'Temp-Pass_1234xyz');
  assertEquals(body.data.role_label, 'Support agent');
  assertEquals(calls.created, ['amina@safeshift.example']);
  assertEquals(calls.profile?.primary_role, 'admin');
  assertEquals(calls.profile?.full_name, 'Amina Juma');
  assertEquals(calls.grant?.role_name, 'support_agent');
  assertEquals(calls.grant?.city_id, CITY);
  assertEquals(calls.grant?.granted_by, CALLER);
  assertEquals(calls.audit?.action, 'created_staff_account');
  // The temporary password is never written to the audit trail.
  assertEquals(JSON.stringify(calls.audit).includes('Temp-Pass'), false);
  assertEquals(calls.deleted, []);
});

Deno.test('admin-staff-create refuses callers without manage_admins', async () => {
  const { calls, handler } = setup({ permission: false });
  const response = await handler(
    request({ email: 'a@safeshift.example', full_name: 'A Person', role_name: 'support_agent' }),
  );
  assertEquals(response.status, 403);
  assertEquals(calls.created, []);
});

Deno.test('admin-staff-create lets only a super admin create a super admin', async () => {
  const { calls, handler } = setup();
  const response = await handler(
    request({ email: 'b@safeshift.example', full_name: 'B Person', role_name: 'super_admin' }),
  );
  const body = await response.json();
  assertEquals(response.status, 403);
  assertEquals(body.error.message, 'Only a super admin can add another super admin');
  assertEquals(calls.created, []);
});

Deno.test('admin-staff-create refuses an email that already has an account', async () => {
  const { calls, handler } = setup({
    tables: { profiles: { select: () => ({ data: { id: 'someone' }, error: null }) } },
  });
  const response = await handler(
    request({ email: 'c@safeshift.example', full_name: 'C Person', role_name: 'support_agent' }),
  );
  assertEquals(response.status, 409);
  assertEquals(calls.created, []);
});

Deno.test('admin-staff-create rejects unknown roles and a city outside the country', async () => {
  const { handler } = setup({
    tables: {
      cities: { select: () => ({ data: { id: CITY, country_id: 'elsewhere' }, error: null }) },
    },
  });
  const unknown = await handler(
    request({ email: 'd@safeshift.example', full_name: 'D Person', role_name: 'pirate_king' }),
  );
  assertEquals(unknown.status, 422);
  const wrongCity = await handler(
    request({
      email: 'e@safeshift.example',
      full_name: 'E Person',
      role_name: 'support_agent',
      country_id: COUNTRY,
      city_id: CITY,
    }),
  );
  assertEquals(wrongCity.status, 422);
});

Deno.test('admin-staff-create deletes the account again when the role grant fails', async () => {
  const { calls, handler } = setup({
    tables: {
      admin_roles: {
        select: () => ({ data: [], error: null }),
        insert: () => ({ data: null, error: { code: '23503', message: 'grant failed' } }),
      },
    },
  });
  const response = await handler(
    request({ email: 'f@safeshift.example', full_name: 'F Person', role_name: 'support_agent' }),
  );
  assertEquals(response.status >= 400, true);
  assertEquals(calls.deleted, [NEW_USER]);
});

Deno.test('temporary passwords are long, mixed and different every time', () => {
  const seen = new Set<string>();
  for (let i = 0; i < 200; i++) {
    const password = temporaryPassword();
    assertEquals(password.length, 16);
    assertMatch(password, /[a-z]/);
    assertMatch(password, /[A-Z]/);
    assertMatch(password, /[2-9]/);
    assertMatch(password, /[-_.!@#]/);
    seen.add(password);
  }
  assertEquals(seen.size, 200);
});
