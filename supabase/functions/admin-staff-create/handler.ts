import { type AuthDeps, defaultAuthDeps, requireAdmin } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient } from '../_shared/db.ts';
import { AppError, ConflictError, ForbiddenError, ValidationError } from '../_shared/errors.ts';
import { created } from '../_shared/response.ts';
import { parseJsonBody, staffCreateSchema } from '../_shared/validation.ts';
import type { RequestContext } from '../_shared/types/index.ts';

/** Creating and removing sign-in accounts (Supabase Auth admin API). */
export interface AccountStore {
  createUser(input: {
    email: string;
    password: string;
    fullName: string;
    phone?: string;
  }): Promise<{ id: string } | { error: string; exists: boolean }>;
  deleteUser(id: string): Promise<void>;
}

export interface StaffCreateDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  accounts?: AccountStore;
  /** Injected in tests; a cryptographically random password otherwise. */
  password?: () => string;
}

const LOWER = 'abcdefghijkmnopqrstuvwxyz';
const UPPER = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
const DIGITS = '23456789';
const SYMBOLS = '-_.!@#';

/**
 * A 16-character temporary password with every character class, from the
 * platform CSPRNG. Look-alike characters (0/O, 1/l/I) are left out so it can
 * be read out or typed without mistakes.
 */
export function temporaryPassword(length = 16): string {
  const chars = [LOWER, UPPER, DIGITS, SYMBOLS].map((set) => set[randomIndex(set.length)]);
  const all = LOWER + UPPER + DIGITS + SYMBOLS;
  while (chars.length < length) chars.push(all[randomIndex(all.length)]);
  // Fisher-Yates, so the guaranteed classes are not always first.
  for (let i = chars.length - 1; i > 0; i--) {
    const j = randomIndex(i + 1);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }
  return chars.join('');
}

/** An unbiased random integer in [0, size), by rejection sampling. */
function randomIndex(size: number): number {
  const buffer = new Uint32Array(1);
  const limit = Math.floor(0x1_0000_0000 / size) * size;
  do crypto.getRandomValues(buffer);
  while (buffer[0] >= limit);
  return buffer[0] % size;
}

export function supabaseAccounts(service: SupabaseClient): AccountStore {
  return {
    async createUser({ email, password, fullName, phone }) {
      const { data, error } = await service.auth.admin.createUser({
        email,
        password,
        email_confirm: true,
        // must_change_password makes the console ask for a new password at
        // the first sign-in, so the temporary one is used only once.
        user_metadata: {
          full_name: fullName,
          ...(phone ? { phone } : {}),
          must_change_password: true,
        },
      });
      if (error || !data.user) {
        const message = error?.message ?? 'The account could not be created';
        return { error: message, exists: /already|exists|registered/i.test(message) };
      }
      return { id: data.user.id };
    },
    async deleteUser(id) {
      await service.auth.admin.deleteUser(id);
    },
  };
}

type Grant = {
  role_name: string;
  is_active: boolean;
  revoked_at: string | null;
  expires_at: string | null;
};

function live(grant: Grant, now: Date): boolean {
  return (
    grant.is_active && !grant.revoked_at && (!grant.expires_at || new Date(grant.expires_at) > now)
  );
}

/**
 * Adds a staff member to the admin console: a sign-in account with a
 * temporary password, a staff profile, and one role grant.
 *
 * Only callers with manage_admins may do this, and only a super admin may
 * create another super admin. If any step after the account is created
 * fails, the account is deleted again, so nothing is left half-made.
 * The temporary password is returned once and never stored or logged.
 */
export async function handle(
  req: Request,
  _ctx: RequestContext,
  deps: StaffCreateDeps = {},
): Promise<Response> {
  const auth = await requireAdmin(req, 'manage_admins', deps.auth ?? defaultAuthDeps());
  const body = await parseJsonBody(req, staffCreateSchema);
  const service = deps.service ?? serviceClient();
  const accounts = deps.accounts ?? supabaseAccounts(service);
  const now = new Date();

  if (body.expires_at && new Date(body.expires_at) <= now) {
    throw new ValidationError('The end date must be in the future', { field: 'expires_at' });
  }
  if (body.city_id && !body.country_id) {
    throw new ValidationError('Choose the country of the city', { field: 'country_id' });
  }

  const { data: role, error: roleError } = await service
    .from('admin_role_definitions')
    .select('role_name, label')
    .eq('role_name', body.role_name)
    .maybeSingle();
  if (roleError) throw roleError;
  if (!role) throw new ValidationError('Choose one of the listed roles', { field: 'role_name' });

  if (body.role_name === 'super_admin') {
    const { data: grants, error } = await service
      .from('admin_roles')
      .select('role_name, is_active, revoked_at, expires_at')
      .eq('profile_id', auth.userId)
      .eq('role_name', 'super_admin');
    if (error) throw error;
    if (!((grants ?? []) as Grant[]).some((grant) => live(grant, now))) {
      throw new ForbiddenError('Only a super admin can add another super admin');
    }
  }

  if (body.city_id) {
    const { data: city, error } = await service
      .from('cities')
      .select('id, country_id')
      .eq('id', body.city_id)
      .maybeSingle();
    if (error) throw error;
    if (!city || city.country_id !== body.country_id) {
      throw new ValidationError('That city is not in the chosen country', { field: 'city_id' });
    }
  }

  // An existing person is given a role, not a second account.
  const { data: existing, error: existingError } = await service
    .from('profiles')
    .select('id')
    .ilike('email', body.email)
    .maybeSingle();
  if (existingError) throw existingError;
  if (existing) {
    throw new ConflictError(
      'This email already has an account. Give that person a role under Admin roles instead.',
      { field: 'email', profile_id: existing.id },
    );
  }

  const password = (deps.password ?? temporaryPassword)();
  const account = await accounts.createUser({
    email: body.email,
    password,
    fullName: body.full_name,
    phone: body.phone,
  });
  if ('error' in account) {
    if (account.exists) {
      throw new ConflictError(
        'This email already has an account. Give that person a role under Admin roles instead.',
        { field: 'email' },
      );
    }
    throw new AppError(
      502,
      'AUTH_ERROR',
      `The sign-in account could not be created: ${account.error}`,
    );
  }

  try {
    const { error: profileError } = await service.from('profiles').upsert(
      {
        id: account.id,
        email: body.email,
        full_name: body.full_name,
        display_name: body.full_name,
        phone: body.phone ?? null,
        primary_role: body.role_name === 'fleet_owner' ? 'fleet_owner' : 'admin',
        is_active: true,
        email_verified: true,
        ...(body.country_id ? { default_country_id: body.country_id } : {}),
      },
      { onConflict: 'id' },
    );
    if (profileError) throw profileError;

    const { data: grant, error: grantError } = await service
      .from('admin_roles')
      .insert({
        profile_id: account.id,
        role_name: body.role_name,
        country_id: body.country_id ?? null,
        city_id: body.city_id ?? null,
        expires_at: body.expires_at ?? null,
        granted_by: auth.userId,
        is_active: true,
      })
      .select('id')
      .single();
    if (grantError) throw grantError;

    const { error: auditError } = await service.from('admin_actions_log').insert({
      admin_profile_id: auth.userId,
      admin_role: auth.role ?? 'admin',
      permission_used: 'manage_admins',
      action: 'created_staff_account',
      entity_type: 'profile',
      entity_id: account.id,
      new_value: {
        email: body.email,
        full_name: body.full_name,
        role_name: body.role_name,
        country_id: body.country_id ?? null,
        city_id: body.city_id ?? null,
        expires_at: body.expires_at ?? null,
        role_grant_id: (grant as { id?: string } | null)?.id ?? null,
      },
    });
    if (auditError) throw auditError;
  } catch (error) {
    // Undo the sign-in account so the email can be used again.
    await accounts.deleteUser(account.id).catch(() => undefined);
    throw error;
  }

  return created({
    profile_id: account.id,
    email: body.email,
    full_name: body.full_name,
    role_name: body.role_name,
    role_label: role.label,
    temporary_password: password,
  });
}
