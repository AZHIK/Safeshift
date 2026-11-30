'use server';

import { revalidatePath } from 'next/cache';

import { fromStaffInput } from '@/lib/format';
import { requireArea } from '@/lib/guard';
import { edgeErrorMessage } from '@/lib/money/money';
import { createClient } from '@/lib/supabase/server';

export type StaffField =
  'email' | 'full_name' | 'phone' | 'role_name' | 'country_id' | 'city_id' | 'expires_at';

export type AddStaffState =
  | { status: 'idle' }
  | { status: 'error'; error: string; field?: StaffField }
  | {
      status: 'created';
      email: string;
      fullName: string;
      roleLabel: string;
      /** Shown once in the dialog. Never put in a URL, a log or storage. */
      temporaryPassword: string;
    };

function text(formData: FormData, name: string): string {
  return String(formData.get(name) ?? '').trim();
}

/** Which form field a server message is about, so it is shown beside it. */
function fieldOf(message: string): StaffField | undefined {
  if (/email|account/i.test(message)) return 'email';
  if (/phone|international/i.test(message)) return 'phone';
  if (/role|super admin/i.test(message)) return 'role_name';
  if (/city/i.test(message)) return 'city_id';
  if (/country/i.test(message)) return 'country_id';
  if (/end date|future/i.test(message)) return 'expires_at';
  return undefined;
}

/**
 * Adds a staff member through the admin-staff-create Edge Function, which
 * holds the service-role key; this app never does. The function checks
 * manage_admins again on the server.
 */
export async function addStaffAction(
  _previous: AddStaffState,
  formData: FormData,
): Promise<AddStaffState> {
  await requireArea('staff');

  const email = text(formData, 'email').toLowerCase();
  const fullName = text(formData, 'full_name');
  const phone = text(formData, 'phone').replace(/[\s-]/g, '');
  const roleName = text(formData, 'role_name');
  const countryId = text(formData, 'country_id');
  const cityId = text(formData, 'city_id');
  const ends = text(formData, 'expires_at');

  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return { status: 'error', error: 'Enter the person’s work email address.', field: 'email' };
  }
  if (fullName.length < 2) {
    return { status: 'error', error: 'Enter the person’s full name.', field: 'full_name' };
  }
  if (phone && !/^\+[1-9][0-9]{7,14}$/.test(phone)) {
    return {
      status: 'error',
      error: 'Enter the phone number with the country code, for example +255712345678.',
      field: 'phone',
    };
  }
  if (!roleName) return { status: 'error', error: 'Choose a role.', field: 'role_name' };
  // The end date is the end of that day in East Africa Time.
  const expiresAt = ends ? fromStaffInput(`${ends}T23:59`) : null;
  if (ends && !expiresAt) {
    return {
      status: 'error',
      error: 'Enter the end date as a date, or leave it empty.',
      field: 'expires_at',
    };
  }

  const supabase = await createClient();
  const { data, error } = await supabase.functions.invoke('admin-staff-create', {
    body: {
      email,
      full_name: fullName,
      role_name: roleName,
      ...(phone ? { phone } : {}),
      ...(countryId ? { country_id: countryId } : {}),
      ...(cityId ? { city_id: cityId } : {}),
      ...(expiresAt ? { expires_at: expiresAt } : {}),
    },
  });
  if (error) {
    const message = await edgeErrorMessage(error);
    return { status: 'error', error: message, field: fieldOf(message) };
  }

  const created = (
    data as {
      data?: { email: string; full_name: string; role_label: string; temporary_password: string };
    } | null
  )?.data;
  if (!created?.temporary_password) {
    return {
      status: 'error',
      error:
        'The account was created, but no temporary password came back. Ask a super admin to reset it.',
    };
  }

  revalidatePath('/staff');
  return {
    status: 'created',
    email: created.email,
    fullName: created.full_name,
    roleLabel: created.role_label,
    temporaryPassword: created.temporary_password,
  };
}
