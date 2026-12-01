import { type AuthDeps, defaultAuthDeps, requireUser } from '../_shared/auth.ts';
import { serviceClient, type SupabaseClient, userClient } from '../_shared/db.ts';
import { AppError, ConflictError, ForbiddenError, ValidationError } from '../_shared/errors.ts';
import { created } from '../_shared/response.ts';
import { fleetDriverCreateSchema, parseJsonBody } from '../_shared/validation.ts';
import type { RequestContext } from '../_shared/types/index.ts';

/** Creating and removing a driver's sign-in account (Supabase Auth admin API). */
export interface DriverAccountStore {
  createUser(input: {
    phone: string;
    fullName: string;
    email?: string;
  }): Promise<{ id: string } | { error: string; exists: boolean }>;
  deleteUser(id: string): Promise<void>;
}

export interface FleetDriverCreateDeps {
  auth?: AuthDeps;
  service?: SupabaseClient;
  /** A client acting as the caller, so the database applies their fleet access. */
  caller?: (jwt: string) => SupabaseClient;
  accounts?: DriverAccountStore;
}

function supabaseDriverAccounts(service: SupabaseClient): DriverAccountStore {
  return {
    async createUser({ phone, fullName, email }) {
      // No password: the driver signs in to the driver app with a code sent
      // to this phone, which is confirmed here so the first code works.
      const { data, error } = await service.auth.admin.createUser({
        phone: phone.replace(/^\+/, ''),
        phone_confirm: true,
        ...(email ? { email, email_confirm: true } : {}),
        user_metadata: { full_name: fullName, phone },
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

const PHONE_TAKEN =
  'This phone number already has a SafeShift account. A driver who is already on SafeShift cannot be added here; ask SafeShift support to move them into your fleet.';

/**
 * Adds a new driver to a fleet: a sign-in account for their phone, a driver
 * profile awaiting verification, and the fleet membership.
 *
 * The caller must own the fleet (manage_fleet_drivers) or be staff whose
 * manage_fleets covers it; the database answers that, as the caller. The
 * driver signs in to the driver app with a code sent to the phone. The
 * owner then uploads the driver's documents for verification. If any step
 * fails after the account exists, the account is deleted again (its profile,
 * driver row and membership go with it).
 */
export async function handle(
  req: Request,
  _ctx: RequestContext,
  deps: FleetDriverCreateDeps = {},
): Promise<Response> {
  const auth = await requireUser(req, [], deps.auth ?? defaultAuthDeps());
  const body = await parseJsonBody(req, fleetDriverCreateSchema);
  const service = deps.service ?? serviceClient();
  const accounts = deps.accounts ?? supabaseDriverAccounts(service);
  const caller = (deps.caller ?? userClient)(auth.token);

  const { data: allowed, error: allowedError } = await caller.rpc('fleet_can_manage', {
    p_fleet: body.fleet_id,
    p_what: 'drivers',
  });
  if (allowedError) throw allowedError;
  if (allowed !== true) throw new ForbiddenError('You cannot add drivers to this fleet');

  const { data: fleet, error: fleetError } = await service
    .from('fleets')
    .select('id, country_id, primary_city_id, is_active')
    .eq('id', body.fleet_id)
    .maybeSingle();
  if (fleetError) throw fleetError;
  if (!fleet) throw new ValidationError('Fleet not found', { field: 'fleet_id' });
  if (!fleet.is_active) throw new ValidationError('This fleet is suspended', { field: 'fleet_id' });

  let homeCity: string | null = fleet.primary_city_id ?? null;
  if (body.home_city_id) {
    const { data: city, error } = await service
      .from('cities')
      .select('id, country_id, is_active')
      .eq('id', body.home_city_id)
      .maybeSingle();
    if (error) throw error;
    if (!city || !city.is_active || city.country_id !== fleet.country_id) {
      throw new ValidationError("Choose an active city in the fleet's country", {
        field: 'home_city_id',
      });
    }
    homeCity = city.id;
  }
  if (body.licence_expiry < new Date().toISOString().slice(0, 10)) {
    throw new ValidationError('This licence has already expired', { field: 'licence_expiry' });
  }

  const { data: byPhone, error: phoneError } = await service
    .from('profiles')
    .select('id')
    // Phones are stored both with and without the leading + (sign-up keeps
    // the provider's format), so both are checked.
    .in('phone', [body.phone, body.phone.slice(1)])
    .limit(1)
    .maybeSingle();
  if (phoneError) throw phoneError;
  if (byPhone) throw new ConflictError(PHONE_TAKEN, { field: 'phone' });
  if (body.email) {
    const { data: byEmail, error: emailError } = await service
      .from('profiles')
      .select('id')
      .ilike('email', body.email)
      .maybeSingle();
    if (emailError) throw emailError;
    if (byEmail) {
      throw new ConflictError(
        'This email already has a SafeShift account. Leave it empty or use another.',
        {
          field: 'email',
        },
      );
    }
  }

  const account = await accounts.createUser({
    phone: body.phone,
    fullName: body.full_name,
    email: body.email,
  });
  if ('error' in account) {
    if (account.exists) throw new ConflictError(PHONE_TAKEN, { field: 'phone' });
    throw new AppError(
      502,
      'AUTH_ERROR',
      `The driver's sign-in account could not be created: ${account.error}`,
    );
  }

  try {
    const { error: profileError } = await service.from('profiles').upsert(
      {
        id: account.id,
        primary_role: 'driver',
        full_name: body.full_name,
        display_name: body.full_name,
        phone: body.phone,
        phone_verified: true,
        ...(body.email ? { email: body.email, email_verified: true } : {}),
        is_active: true,
        default_country_id: fleet.country_id,
      },
      { onConflict: 'id' },
    );
    if (profileError) throw profileError;

    const { error: driverError } = await service.from('drivers').insert({
      id: account.id,
      country_id: fleet.country_id,
      home_city_id: homeCity,
      licence_number: body.licence_number,
      licence_expiry: body.licence_expiry,
      licence_country_id: fleet.country_id,
      verification_status: 'pending',
      current_fleet_id: fleet.id,
    });
    if (driverError) throw driverError;

    const { error: memberError } = await service.from('fleet_members').insert({
      fleet_id: fleet.id,
      driver_id: account.id,
      role: 'driver',
    });
    if (memberError) throw memberError;
  } catch (error) {
    await accounts.deleteUser(account.id).catch(() => undefined);
    throw error;
  }

  const { error: auditError } = await service.from('admin_actions_log').insert({
    admin_profile_id: auth.userId,
    admin_role: auth.role ?? 'fleet_owner',
    permission_used: 'manage_fleet_drivers',
    action: 'created_fleet_driver_account',
    entity_type: 'profile',
    entity_id: account.id,
    new_value: { fleet_id: fleet.id, full_name: body.full_name, phone: body.phone },
  });
  // The driver exists now; a failed log entry must not undo it.
  if (auditError) console.error('fleet-driver-create: audit entry not written', auditError.message);

  return created({ driver_id: account.id, full_name: body.full_name, phone: body.phone });
}
