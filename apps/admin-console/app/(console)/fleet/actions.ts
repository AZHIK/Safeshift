'use server';

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';

import { friendlyError } from '@/lib/errors';
import { requireArea } from '@/lib/guard';
import { edgeErrorMessage } from '@/lib/money/money';
import { createClient } from '@/lib/supabase/server';

/**
 * Fleet operations. Every action calls a database function that checks the
 * caller owns the fleet (or is staff covering it) — migration 0189 — or the
 * fleet-driver-create Edge Function for a new driver account.
 */

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function text(formData: FormData, name: string): string {
  return String(formData.get(name) ?? '').trim();
}

/** Back to the fleet page the action came from (only /fleet pages). */
function backTo(formData: FormData): string {
  const value = text(formData, 'back');
  return /^\/fleet(\/[\w-]*)*(\?[\w=&%-]*)?$/.test(value) ? value : '/fleet';
}

function go(back: string, kind: 'done' | 'failed', message: string): never {
  const url = new URL(back, 'http://console.local');
  url.searchParams.delete('done');
  url.searchParams.delete('failed');
  url.searchParams.set(kind, kind === 'failed' ? friendlyError(message) : message);
  redirect(url.pathname + url.search);
}

function refresh() {
  revalidatePath('/fleet', 'layout');
}

// ---------------------------------------------------------------------------
// Drivers
// ---------------------------------------------------------------------------

export type DriverField =
  'full_name' | 'phone' | 'email' | 'home_city_id' | 'licence_number' | 'licence_expiry';
export type AddDriverState =
  | { status: 'idle' }
  | { status: 'error'; error: string; field?: DriverField }
  | { status: 'created'; driverId: string; fullName: string; phone: string };

export async function addDriverAction(
  _previous: AddDriverState,
  formData: FormData,
): Promise<AddDriverState> {
  await requireArea('fleets');
  const fleetId = text(formData, 'fleet_id');
  const fullName = text(formData, 'full_name');
  const phone = text(formData, 'phone').replace(/[\s-]/g, '');
  const email = text(formData, 'email').toLowerCase();
  const licenceExpiry = text(formData, 'licence_expiry');
  const fail = (error: string, field?: DriverField): AddDriverState => ({
    status: 'error',
    error,
    field,
  });

  if (!UUID.test(fleetId)) return fail('Fleet not found.');
  if (fullName.length < 2) return fail('Enter the driver’s full name.', 'full_name');
  if (!/^\+[1-9][0-9]{7,14}$/.test(phone)) {
    return fail(
      'Enter the phone number with the country code, for example +255712345678.',
      'phone',
    );
  }
  if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))
    return fail('Enter a valid email, or leave it empty.', 'email');
  // As in the driver app's sign-up: the licence number and expiry are required.
  if (text(formData, 'licence_number').length < 2)
    return fail('Enter the driving licence number.', 'licence_number');
  if (!/^\d{4}-\d{2}-\d{2}$/.test(licenceExpiry))
    return fail('Enter the driving licence expiry date.', 'licence_expiry');

  const supabase = await createClient();
  const { data, error } = await supabase.functions.invoke('fleet-driver-create', {
    body: {
      fleet_id: fleetId,
      full_name: fullName,
      phone,
      ...(email ? { email } : {}),
      ...(text(formData, 'home_city_id') ? { home_city_id: text(formData, 'home_city_id') } : {}),
      licence_number: text(formData, 'licence_number'),
      licence_expiry: licenceExpiry,
    },
  });
  if (error) {
    const message = await edgeErrorMessage(error);
    const field: DriverField | undefined = /phone/i.test(message)
      ? 'phone'
      : /email/i.test(message)
        ? 'email'
        : /licen/i.test(message)
          ? 'licence_expiry'
          : /city/i.test(message)
            ? 'home_city_id'
            : undefined;
    return fail(message, field);
  }
  const created = (
    data as { data?: { driver_id: string; full_name: string; phone: string } } | null
  )?.data;
  if (!created?.driver_id)
    return fail('The driver may have been added. Refresh the list to check.');
  refresh();
  return {
    status: 'created',
    driverId: created.driver_id,
    fullName: created.full_name,
    phone: created.phone,
  };
}

export async function removeDriverAction(formData: FormData) {
  await requireArea('fleets');
  const back = backTo(formData);
  const { error } = await (
    await createClient()
  ).rpc('fleet_remove_driver', {
    p_fleet: text(formData, 'fleet_id'),
    p_driver: text(formData, 'driver_id'),
    p_reason: text(formData, 'reason'),
  });
  if (error) go(back, 'failed', error.message);
  refresh();
  go(
    back.replace(/\/fleet\/drivers\/[\w-]+/, '/fleet/drivers'),
    'done',
    'Driver removed from the fleet.',
  );
}

// ---------------------------------------------------------------------------
// Vehicles
// ---------------------------------------------------------------------------

export type VehicleField =
  'vehicle_type_id' | 'registration_number' | 'capacity_kg' | 'year' | 'color' | 'capacity_m3';
export type AddVehicleState =
  | { status: 'idle' }
  | { status: 'error'; error: string; field?: VehicleField }
  | { status: 'created'; vehicleId: string; registration: string };

export async function addVehicleAction(
  _previous: AddVehicleState,
  formData: FormData,
): Promise<AddVehicleState> {
  await requireArea('fleets');
  const fail = (error: string, field?: VehicleField): AddVehicleState => ({
    status: 'error',
    error,
    field,
  });
  const fleetId = text(formData, 'fleet_id');
  const registration = text(formData, 'registration_number').toUpperCase();
  const capacity = Number(text(formData, 'capacity_kg'));
  const year = text(formData, 'year');
  const volume = text(formData, 'capacity_m3');
  if (!UUID.test(fleetId)) return fail('Fleet not found.');
  if (!UUID.test(text(formData, 'vehicle_type_id')))
    return fail('Choose the vehicle type.', 'vehicle_type_id');
  if (registration.length < 2) return fail('Enter the registration number.', 'registration_number');
  if (!Number.isFinite(capacity) || capacity <= 0)
    return fail('Enter the load capacity in kilograms.', 'capacity_kg');
  if (!/^(19|20)\d{2}$/.test(year))
    return fail('Enter the year the vehicle was made, as four digits.', 'year');
  if (text(formData, 'color').trim().length < 3) return fail('Enter the vehicle colour.', 'color');
  if (volume && !(Number(volume) > 0))
    return fail('Enter the volume in cubic metres, or leave it empty.', 'capacity_m3');

  const { data, error } = await (
    await createClient()
  ).rpc('fleet_add_vehicle', {
    p_fleet: fleetId,
    p_vehicle_type: text(formData, 'vehicle_type_id'),
    p_registration: registration,
    p_capacity_kg: capacity,
    p_make: text(formData, 'make_id') || null,
    p_model: text(formData, 'model_id') || null,
    p_year: year ? Number(year) : null,
    p_color: text(formData, 'color') || null,
    p_capacity_m3: volume ? Number(volume) : null,
    p_home_city: text(formData, 'home_city_id') || null,
  });
  if (error) {
    const message = friendlyError(error.message);
    return fail(
      message,
      /registration/i.test(error.message) || error.code === '23505'
        ? 'registration_number'
        : undefined,
    );
  }
  refresh();
  return { status: 'created', vehicleId: String(data), registration };
}

export async function assignVehicleAction(formData: FormData) {
  await requireArea('fleets');
  const back = backTo(formData);
  const driver = text(formData, 'driver_id');
  const supabase = await createClient();
  const { error } = driver
    ? await supabase.rpc('fleet_assign_vehicle', {
        p_fleet: text(formData, 'fleet_id'),
        p_vehicle: text(formData, 'vehicle_id'),
        p_driver: driver,
      })
    : await supabase.rpc('fleet_unassign_vehicle', {
        p_fleet: text(formData, 'fleet_id'),
        p_vehicle: text(formData, 'vehicle_id'),
      });
  if (error) go(back, 'failed', error.message);
  refresh();
  go(back, 'done', driver ? 'Vehicle assigned.' : 'Vehicle unassigned.');
}

export async function setVehicleActiveAction(formData: FormData) {
  await requireArea('fleets');
  const back = backTo(formData);
  const active = text(formData, 'active') === 'true';
  const { error } = await (
    await createClient()
  ).rpc('fleet_set_vehicle_active', {
    p_fleet: text(formData, 'fleet_id'),
    p_vehicle: text(formData, 'vehicle_id'),
    p_active: active,
    p_reason: text(formData, 'reason') || null,
  });
  if (error) go(back, 'failed', error.message);
  refresh();
  go(back, 'done', active ? 'Vehicle back in service.' : 'Vehicle retired.');
}

// ---------------------------------------------------------------------------
// Documents (the file is uploaded from the browser first)
// ---------------------------------------------------------------------------

export async function addDocumentAction(input: {
  fleetId: string;
  kind: 'driver' | 'vehicle';
  subjectId: string;
  documentTypeId: string;
  filePath: string;
  mimeType: string;
  size: number;
  number?: string;
  issuedAt?: string;
  expiresAt?: string;
  issuer?: string;
}): Promise<{ ok: true } | { ok: false; error: string }> {
  await requireArea('fleets');
  const date = (value?: string) => (value && /^\d{4}-\d{2}-\d{2}$/.test(value) ? value : null);
  const { error } = await (
    await createClient()
  ).rpc('fleet_add_document', {
    p_fleet: input.fleetId,
    p_kind: input.kind,
    p_subject: input.subjectId,
    p_document_type: input.documentTypeId,
    p_file_path: input.filePath,
    p_file_mime_type: input.mimeType || null,
    p_file_size_bytes: Number.isFinite(input.size) ? input.size : null,
    p_document_number: input.number?.trim() || null,
    p_issued_at: date(input.issuedAt),
    p_expires_at: date(input.expiresAt),
    p_issuer: input.issuer?.trim() || null,
  });
  if (error) return { ok: false, error: friendlyError(error.message) };
  refresh();
  return { ok: true };
}

// ---------------------------------------------------------------------------
// Fleet details
// ---------------------------------------------------------------------------

export async function updateFleetProfileAction(formData: FormData) {
  await requireArea('fleets');
  const back = backTo(formData);
  const { error } = await (
    await createClient()
  ).rpc('fleet_update_profile', {
    p_fleet: text(formData, 'fleet_id'),
    p_trading_name: text(formData, 'trading_name') || null,
    p_tax_id: text(formData, 'tax_id') || null,
    p_contact_email: text(formData, 'contact_email') || null,
    p_contact_phone: text(formData, 'contact_phone') || null,
    p_payout_phone: text(formData, 'payout_phone') || null,
    p_payout_provider: text(formData, 'payout_provider_id') || null,
    p_primary_city: text(formData, 'primary_city_id') || null,
  });
  if (error) go(back, 'failed', error.message);
  refresh();
  go(back, 'done', 'Fleet details saved.');
}

// ---------------------------------------------------------------------------
// Photos (uploaded from the browser first; migration 0194)
// ---------------------------------------------------------------------------

export async function setDriverPhotoAction(input: {
  fleetId: string;
  driverId: string;
  path: string;
}): Promise<{ ok: true } | { ok: false; error: string }> {
  await requireArea('fleets');
  const { error } = await (
    await createClient()
  ).rpc('fleet_set_driver_photo', {
    p_fleet: input.fleetId,
    p_driver: input.driverId,
    p_path: input.path,
  });
  if (error) return { ok: false, error: friendlyError(error.message) };
  refresh();
  return { ok: true };
}

export async function addVehiclePhotosAction(input: {
  fleetId: string;
  vehicleId: string;
  paths: string[];
}): Promise<{ ok: true } | { ok: false; error: string }> {
  await requireArea('fleets');
  const { error } = await (
    await createClient()
  ).rpc('fleet_add_vehicle_photos', {
    p_fleet: input.fleetId,
    p_vehicle: input.vehicleId,
    p_paths: input.paths,
  });
  if (error) return { ok: false, error: friendlyError(error.message) };
  refresh();
  return { ok: true };
}

// ---------------------------------------------------------------------------
// Wallet
// ---------------------------------------------------------------------------

/**
 * Loads the fleet wallet through the active payment gateway (migration 0200).
 * Commission on cash trips by the fleet's drivers is taken from this wallet.
 * The owner approves the USSD prompt on their phone; the gateway webhook
 * credits the wallet.
 */
export async function topUpFleetWalletAction(formData: FormData) {
  await requireArea('fleets');
  const back = backTo(formData);
  const fleetId = text(formData, 'fleet_id');
  const amount = Number(text(formData, 'amount').replace(/[,\s]/g, ''));
  const phone = text(formData, 'phone').replace(/[\s-]/g, '');
  const idempotencyKey = text(formData, 'idempotency_key');

  if (!UUID.test(fleetId)) go(back, 'failed', 'Missing fleet.');
  if (!/^[A-Za-z0-9_-]{8,64}$/.test(idempotencyKey)) {
    go(back, 'failed', 'The form expired. Reload the page and try again.');
  }
  if (!Number.isInteger(amount) || amount < 1000 || amount > 5_000_000) {
    go(back, 'failed', 'Enter a whole amount between 1,000 and 5,000,000.');
  }
  if (!/^\+?[0-9]{9,15}$/.test(phone))
    go(back, 'failed', 'Enter the mobile money number to charge.');

  const supabase = await createClient();
  const { data, error } = await supabase.functions.invoke('wallet-topup-initiate', {
    body: { amount, phone, fleet_id: fleetId },
    headers: { 'X-Idempotency-Key': idempotencyKey },
  });
  if (error) go(back, 'failed', await edgeErrorMessage(error));
  const result = (data as { data?: { status?: string } } | null)?.data;
  refresh();
  go(
    back,
    'done',
    result?.status === 'succeeded'
      ? 'Wallet topped up.'
      : 'Approve the payment on your phone. The balance updates once it is confirmed.',
  );
}

/** The fleet owner withdraws from the fleet wallet to mobile money. */
export async function withdrawFleetWalletAction(formData: FormData) {
  await requireArea('fleets');
  const back = backTo(formData);
  const fleetId = text(formData, 'fleet_id');
  const amount = Number(text(formData, 'amount').replace(/[,\s]/g, ''));
  const phone = text(formData, 'phone').replace(/[\s-]/g, '');
  const idempotencyKey = text(formData, 'idempotency_key');

  if (!UUID.test(fleetId)) go(back, 'failed', 'Missing fleet.');
  if (!/^[A-Za-z0-9_-]{8,64}$/.test(idempotencyKey)) {
    go(back, 'failed', 'The form expired. Reload the page and try again.');
  }
  if (!Number.isInteger(amount) || amount < 1000 || amount > 5_000_000) {
    go(back, 'failed', 'Enter a whole amount between 1,000 and 5,000,000.');
  }
  if (!/^\+?[0-9]{9,15}$/.test(phone)) go(back, 'failed', 'Enter the mobile money number to pay.');

  const supabase = await createClient();
  const { data, error } = await supabase.functions.invoke('wallet-withdraw-initiate', {
    body: { amount, phone, fleet_id: fleetId },
    headers: { 'X-Idempotency-Key': idempotencyKey },
  });
  if (error) go(back, 'failed', await edgeErrorMessage(error));
  const status = (data as { data?: { status?: string } } | null)?.data?.status;
  refresh();
  if (status === 'failed' || status === 'cancelled') {
    go(back, 'failed', 'The transfer did not go through. The money is back in the wallet.');
  }
  go(
    back,
    'done',
    status === 'succeeded'
      ? 'Money sent.'
      : 'Withdrawal sent. It can take a few minutes to arrive.',
  );
}
