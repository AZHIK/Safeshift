import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('next/cache', () => ({ revalidatePath: vi.fn(), revalidateTag: vi.fn() }));

class Redirect extends Error {
  constructor(public readonly url: string) {
    super(url);
  }
}
vi.mock('next/navigation', () => ({
  redirect: vi.fn((url: string) => {
    throw new Redirect(url);
  }),
}));
vi.mock('@/lib/guard', () => ({ requireArea: vi.fn(async () => ({ userId: 'caller' })) }));

type Invoke = (
  name: string,
  options: { body: Record<string, unknown> },
) => Promise<{ data: unknown; error: unknown }>;
let invoke: Invoke;
let updateUser: (input: Record<string, unknown>) => Promise<{ error: { message: string } | null }>;
const calls: {
  invoke: { name: string; body: Record<string, unknown> }[];
  update: Record<string, unknown>[];
  refresh: number;
} = {
  invoke: [],
  update: [],
  refresh: 0,
};

vi.mock('@/lib/supabase/server', () => ({
  createClient: vi.fn(async () => ({
    functions: {
      invoke: async (name: string, options: { body: Record<string, unknown> }) => {
        calls.invoke.push({ name, body: options.body });
        return invoke(name, options);
      },
    },
    auth: {
      getUser: async () => ({ data: { user: { id: 'me' } } }),
      updateUser: async (input: Record<string, unknown>) => {
        calls.update.push(input);
        return updateUser(input);
      },
      refreshSession: async () => {
        calls.refresh += 1;
        return { data: {}, error: null };
      },
    },
  })),
}));

function form(fields: Record<string, string>) {
  const fd = new FormData();
  for (const [k, v] of Object.entries(fields)) fd.set(k, v);
  return fd;
}

const valid = {
  email: ' Amina@SafeShift.example ',
  full_name: 'Amina Juma',
  phone: '+255 712 345 678',
  role_name: 'support_agent',
  country_id: '',
  city_id: '',
  expires_at: '',
};

describe('adding a staff member', () => {
  beforeEach(() => {
    vi.resetModules();
    calls.invoke = [];
  });

  it('creates the account through the Edge Function and returns the password once', async () => {
    invoke = async () => ({
      data: {
        data: {
          email: 'amina@safeshift.example',
          full_name: 'Amina Juma',
          role_label: 'Support agent',
          temporary_password: 'Temp-Pass_1234xyz',
        },
      },
      error: null,
    });
    const { addStaffAction } = await import('@/app/(console)/staff/actions');
    const state = await addStaffAction({ status: 'idle' }, form(valid));
    expect(state).toEqual({
      status: 'created',
      email: 'amina@safeshift.example',
      fullName: 'Amina Juma',
      roleLabel: 'Support agent',
      temporaryPassword: 'Temp-Pass_1234xyz',
    });
    expect(calls.invoke).toEqual([
      {
        name: 'admin-staff-create',
        // Empty optional fields are left out; the phone is cleaned up.
        body: {
          email: 'amina@safeshift.example',
          full_name: 'Amina Juma',
          role_name: 'support_agent',
          phone: '+255712345678',
        },
      },
    ]);
  });

  it('sends the access end date as the end of that day in East Africa Time', async () => {
    invoke = async () => ({
      data: { data: { temporary_password: 'x', email: '', full_name: '', role_label: '' } },
      error: null,
    });
    const { addStaffAction } = await import('@/app/(console)/staff/actions');
    await addStaffAction({ status: 'idle' }, form({ ...valid, expires_at: '2026-12-31' }));
    expect(calls.invoke[0].body.expires_at).toBe('2026-12-31T20:59:00.000Z');
  });

  it('checks the answers before calling the server, and says which field to fix', async () => {
    invoke = async () => {
      throw new Error('should not be called');
    };
    const { addStaffAction } = await import('@/app/(console)/staff/actions');
    expect(
      await addStaffAction({ status: 'idle' }, form({ ...valid, email: 'not-an-email' })),
    ).toMatchObject({
      status: 'error',
      field: 'email',
    });
    expect(
      await addStaffAction({ status: 'idle' }, form({ ...valid, phone: '0712345678' })),
    ).toMatchObject({
      status: 'error',
      field: 'phone',
    });
    expect(
      await addStaffAction({ status: 'idle' }, form({ ...valid, role_name: '' })),
    ).toMatchObject({
      status: 'error',
      field: 'role_name',
    });
    expect(calls.invoke).toEqual([]);
  });

  it('shows the server’s reason beside the field it is about', async () => {
    invoke = async () => ({
      data: null,
      error: {
        message: 'Edge Function returned a non-2xx status code',
        context: {
          json: async () => ({
            error: {
              message:
                'This email already has an account. Give that person a role under Admin roles instead.',
            },
          }),
        },
      },
    });
    const { addStaffAction } = await import('@/app/(console)/staff/actions');
    expect(await addStaffAction({ status: 'idle' }, form(valid))).toEqual({
      status: 'error',
      error:
        'This email already has an account. Give that person a role under Admin roles instead.',
      field: 'email',
    });
  });
});

describe('choosing your own password', () => {
  beforeEach(() => {
    vi.resetModules();
    calls.update = [];
    calls.refresh = 0;
    updateUser = async () => ({ error: null });
  });

  it('sets the password and clears the temporary-password flag in one call', async () => {
    const { changePasswordAction } = await import('@/app/actions/password');
    await expect(
      changePasswordAction(
        { error: null },
        form({ password: 'a long new password', confirm: 'a long new password' }),
      ),
    ).rejects.toThrow('/dashboard?ok=Your password is changed.');
    expect(calls.update).toEqual([
      { password: 'a long new password', data: { must_change_password: false } },
    ]);
    // A fresh token, so the console stops reading the old flag from it.
    expect(calls.refresh).toBe(1);
  });

  it('refuses a short password or a mistyped second copy without saving', async () => {
    const { changePasswordAction } = await import('@/app/actions/password');
    expect(
      await changePasswordAction({ error: null }, form({ password: 'short', confirm: 'short' })),
    ).toMatchObject({
      field: 'password',
    });
    expect(
      await changePasswordAction(
        { error: null },
        form({ password: 'a long new password', confirm: 'a long new passwrd' }),
      ),
    ).toMatchObject({ field: 'confirm' });
    expect(calls.update).toEqual([]);
  });

  it('asks for a different password when the temporary one is reused', async () => {
    updateUser = async () => ({
      error: { message: 'New password should be different from the old password.' },
    });
    const { changePasswordAction } = await import('@/app/actions/password');
    expect(
      await changePasswordAction(
        { error: null },
        form({ password: 'Temp-Pass_1234xyz', confirm: 'Temp-Pass_1234xyz' }),
      ),
    ).toEqual({
      error: 'Choose a password that is different from the temporary one.',
      field: 'password',
    });
  });
});
