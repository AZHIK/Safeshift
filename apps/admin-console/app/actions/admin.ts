'use server';

// Each action checks the caller may use its area before anything else; the
// database functions then check the exact permission and territory.

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';

import { normalizeCode, parseBoolean, parseNumber } from '@/lib/catalog';
import {
  CATALOG_ICON_BUCKET,
  ICON_FOLDERS,
  uploadIcon,
  validateIconFile,
} from '@/lib/configuration/icons';
import { hasPermission } from '@/lib/configuration/guard';
import { formatDeadline, fromStaffInput } from '@/lib/format';
import { safeReturnPath, withMessage } from '@/lib/return-path';
import { requireArea } from '@/lib/guard';
import { createClient } from '@/lib/supabase/server';

async function client() {
  return createClient();
}

/**
 * Where a verification decision returns to.
 *
 * The verification queue keeps the default. The driver file on the drivers page
 * passes `return_to` so the reviewer lands back on the person they just decided,
 * with the outcome in the banner. Only paths inside the console are accepted.
 */
function verificationReturnPath(formData: FormData): string {
  const requested = String(formData.get('return_to') ?? '');
  // A driver's page, or a vehicle's check page; never anywhere else.
  if (!/^\/(drivers|verifications\/vehicles)\/[0-9a-f-]{36}$/i.test(requested.split('?')[0]))
    return '/verifications';
  return requested.split('?')[0];
}

/**
 * Stores the icon the operator picked from their computer.
 *
 * The catalogue forms carry a file input alongside a hidden `icon_url`
 * holding the current path. When a new file is chosen it is uploaded to the
 * public catalogue bucket under the row's code and the stored path becomes
 * the row's `icon_url`; when no file is chosen the existing path is kept.
 */
async function catalogueIconPath(
  supabase: Awaited<ReturnType<typeof createClient>>,
  formData: FormData,
  folder: string,
  name: string,
): Promise<string | null> {
  const existing = String(formData.get('icon_url') ?? '').trim();
  const entry = formData.get('icon_file');
  const file = entry instanceof File ? entry : null;

  if (!file || file.size === 0) return existing || null;

  const invalid = validateIconFile(file);
  if (invalid) catalogError(invalid);

  const result = await uploadIcon(supabase, { bucket: CATALOG_ICON_BUCKET, folder, name }, file);
  if ('error' in result) catalogError(result.error);

  return result.path;
}

export async function approveVerificationAction(formData: FormData) {
  await requireArea('verifications');
  const requestId = String(formData.get('request_id') ?? '');
  const notes = String(formData.get('notes') ?? '').trim();
  const returnPath = verificationReturnPath(formData);
  if (!requestId) return;
  const supabase = await client();
  const { error } = await supabase.rpc('admin_approve_verification', {
    p_request_id: requestId,
    p_notes: notes || null,
  });
  if (error) {
    redirect(`${returnPath}?error=${encodeURIComponent(error.message)}`);
  }
  revalidatePath(returnPath);
  revalidatePath('/verifications');
  revalidatePath('/drivers');
  revalidatePath('/dashboard');
  redirect(`${returnPath}?ok=Verification approved`);
}

export async function rejectVerificationAction(formData: FormData) {
  await requireArea('verifications');
  const requestId = String(formData.get('request_id') ?? '');
  const reason = String(formData.get('reason') ?? '').trim();
  const returnPath = verificationReturnPath(formData);
  if (!requestId || reason.length < 3) {
    redirect(
      `${returnPath}?error=${encodeURIComponent('Write why you are rejecting this request. The applicant will see your answer.')}`,
    );
  }
  const supabase = await client();
  const { error } = await supabase.rpc('admin_reject_verification', {
    p_request_id: requestId,
    p_reason: reason,
  });
  if (error) {
    redirect(`${returnPath}?error=${encodeURIComponent(error.message)}`);
  }
  revalidatePath(returnPath);
  revalidatePath('/verifications');
  revalidatePath('/drivers');
  revalidatePath('/dashboard');
  redirect(`${returnPath}?ok=Verification rejected`);
}

export async function updateTicketAction(formData: FormData) {
  await requireArea('support');
  const ticketId = String(formData.get('ticket_id') ?? '');
  const status = String(formData.get('status') ?? '');
  const priority = String(formData.get('priority') ?? '');
  if (!ticketId) return;
  const clientDb = await client();
  // The reply-by time is entered in East Africa Time.
  const dueText = String(formData.get('sla_due_at') || '').trim();
  const due = dueText ? fromStaffInput(dueText) : null;
  if (dueText && !due) {
    redirect(
      `/support/${ticketId}?error=${encodeURIComponent('Enter the reply-by date and time, for example 25 Nov 2026 at 14:00.')}`,
    );
  }
  const { error } = await clientDb.rpc('admin_triage_ticket', {
    p_ticket_id: ticketId,
    p_status: status,
    p_priority: priority,
    p_assigned: formData.get('assigned_to') || null,
    p_due: due,
  });
  if (error) {
    redirect(`/support/${ticketId}?error=${encodeURIComponent(error.message)}`);
  }
  revalidatePath(`/support/${ticketId}`);
  revalidatePath('/support');
  redirect(`/support/${ticketId}?ok=Ticket updated`);
}

/**
 * Sends a reply to the customer, or saves a note only staff can read.
 *
 * The audience is an explicit choice ("customer" or "staff") made above the
 * message box, never a default, so a private note cannot reach a customer
 * by accident.
 */
export async function replyTicketAction(formData: FormData) {
  await requireArea('support');
  const ticketId = String(formData.get('ticket_id') ?? '');
  const message = String(formData.get('message') ?? '').trim();
  const audience = String(formData.get('audience') ?? '');
  if (!/^[0-9a-f-]{36}$/i.test(ticketId))
    redirect('/support?error=This ticket could not be found.');
  const back = `/support/${ticketId}`;
  if (audience !== 'customer' && audience !== 'staff') {
    redirect(
      `${back}?error=${encodeURIComponent('Choose who can read this message: the customer, or staff only.')}#reply`,
    );
  }
  const internal = audience === 'staff';
  if (!message) {
    redirect(
      `${back}?error=${encodeURIComponent(internal ? 'Write the note before saving it.' : 'Write the reply before sending it.')}#reply`,
    );
  }
  const supabase = await client();
  const { data: auth } = await supabase.auth.getUser();
  if (!auth.user) redirect('/login');
  const { error } = await supabase.from('support_ticket_messages').insert({
    ticket_id: ticketId,
    sender_profile_id: auth.user.id,
    message,
    is_internal_note: internal,
  });
  if (error) {
    // The draft stays in the browser, so nothing typed is lost.
    redirect(
      `${back}?error=${encodeURIComponent(`${internal ? 'The note was not saved' : 'The reply was not sent'}: ${error.message}. Your message is still in the box.`)}#reply`,
    );
  }
  revalidatePath('/support');
  revalidatePath(back);
  revalidatePath('/dashboard');
  redirect(
    `${back}?ok=${encodeURIComponent(internal ? 'Note saved. Only staff can read it.' : 'Reply sent to the customer.')}&sent=1#reply`,
  );
}

export async function updateDisputeAction(formData: FormData) {
  await requireArea('disputes');
  const disputeId = String(formData.get('dispute_id') ?? '');
  const status = String(formData.get('status') ?? '');
  const priority = String(formData.get('priority') ?? '');
  const resolution = String(formData.get('resolution') ?? '').trim();
  if (!disputeId) return;
  const supabase = await client();
  const update: Record<string, unknown> = {};
  if (status) {
    update.status = status;
    if (['resolved_customer', 'resolved_driver', 'resolved_split', 'dismissed'].includes(status)) {
      update.resolved_at = new Date().toISOString();
    }
  }
  if (priority) update.priority = priority;
  if (resolution) update.resolution_notes = resolution;
  const { error } = await supabase.from('disputes').update(update).eq('id', disputeId);
  if (error) {
    redirect(`/disputes?error=${encodeURIComponent(error.message)}`);
  }
  revalidatePath('/disputes');
  revalidatePath('/dashboard');
  redirect('/disputes?ok=Dispute updated');
}

export async function resolveIncidentAction(formData: FormData) {
  await requireArea('incidents');
  const incidentId = String(formData.get('incident_id') ?? '');
  const status = String(formData.get('status') ?? 'resolved');
  if (!incidentId) return;
  const supabase = await client();
  const { error } = await supabase
    .from('incidents')
    .update({
      status,
      resolved_at: ['resolved', 'closed'].includes(status) ? new Date().toISOString() : null,
    })
    .eq('id', incidentId);
  if (error) {
    redirect(`/incidents?error=${encodeURIComponent(error.message)}`);
  }
  revalidatePath('/incidents');
  revalidatePath('/dashboard');
  redirect('/incidents?ok=Incident updated');
}

const ALERT_RETURN_PATHS = ['/dashboard', '/incidents'];

/**
 * Marks a safety alert as seen (acknowledged) or resolves it.
 *
 * "Seen" only applies to a new alert: if a colleague saw it first, nothing
 * changes and the person is told who did. Seeing an alert does not close it;
 * the message says so, because the alert still needs follow-up.
 */
export async function acknowledgeAlertAction(formData: FormData) {
  await requireArea('incidents');
  const alertId = String(formData.get('alert_id') ?? '');
  const status =
    String(formData.get('status') ?? 'acknowledged') === 'resolved' ? 'resolved' : 'acknowledged';
  const back = safeReturnPath(formData, ALERT_RETURN_PATHS, '/incidents');
  const anchor = `alert-${alertId}`;
  if (!/^[0-9a-f-]{36}$/i.test(alertId))
    redirect(withMessage(back, 'error', 'This alert could not be found.'));

  const supabase = await client();
  if (!(await hasPermission('manage_incidents'))) {
    redirect(
      withMessage(back, 'error', 'Your role can read safety alerts but not change them.', anchor),
    );
  }
  const { data: auth } = await supabase.auth.getUser();
  const now = new Date().toISOString();

  const update =
    status === 'acknowledged'
      ? supabase
          .from('trip_alerts')
          .update({ status, acknowledged_by: auth.user?.id ?? null, acknowledged_at: now })
          .eq('id', alertId)
          .eq('status', 'open')
      : supabase
          .from('trip_alerts')
          .update({
            status,
            resolved_at: now,
            // Resolving a new alert also records who saw it.
            acknowledged_by: auth.user?.id ?? null,
            acknowledged_at: now,
          })
          .eq('id', alertId)
          .in('status', ['open', 'acknowledged']);
  const { data: changed, error } = await update.select('id');
  if (error) redirect(withMessage(back, 'error', error.message, anchor));

  revalidatePath('/incidents');
  revalidatePath('/dashboard');

  if (!changed || changed.length === 0) {
    // Someone else got there first. Say who, so nobody follows up twice.
    const { data: current } = await supabase
      .from('trip_alerts')
      .select('status, acknowledged_by, acknowledged_at, resolved_at')
      .eq('id', alertId)
      .maybeSingle();
    if (!current) redirect(withMessage(back, 'error', 'This alert could not be found.'));
    let who = 'a colleague';
    if (current.acknowledged_by) {
      const { data: names } = await supabase.rpc('admin_profile_summaries', {
        p_ids: [current.acknowledged_by],
      });
      const person = (names ?? [])[0] as
        { full_name?: string | null; display_name?: string | null } | undefined;
      who =
        current.acknowledged_by === auth.user?.id
          ? 'you'
          : (person?.full_name ?? person?.display_name ?? who);
    }
    const message =
      current.status === 'resolved'
        ? `Already resolved by ${who}.`
        : `Already seen by ${who} at ${formatDeadline(current.acknowledged_at)}. This alert is still active.`;
    redirect(withMessage(back, 'ok', message, anchor));
  }

  redirect(
    withMessage(
      back,
      'ok',
      status === 'resolved' ? 'Alert resolved.' : 'Seen by you. This alert is still active.',
      anchor,
    ),
  );
}

export async function updateDataRequestAction(formData: FormData) {
  await requireArea('data-requests');
  const requestId = String(formData.get('request_id') ?? '');
  const status = String(formData.get('status') ?? '');
  if (!requestId || !status) return;
  const supabase = await client();
  const { error } = await supabase
    .from('data_subject_requests')
    .update({
      status,
      completed_at: ['completed', 'partially_completed'].includes(status)
        ? new Date().toISOString()
        : null,
    })
    .eq('id', requestId);
  if (error) {
    redirect(`/data-requests?error=${encodeURIComponent(error.message)}`);
  }
  revalidatePath('/data-requests');
  redirect('/data-requests?ok=Request updated');
}

// ----------------------------------------------------------------------------
// Catalogue: vehicle categories and cargo types
//
// The mobile apps read these two catalogues straight from the database, so a
// row that is not here is a row the apps never show. Deactivating is used
// instead of deleting because pricing plans and vehicles reference these ids.
// ----------------------------------------------------------------------------

function catalogError(message: string): never {
  redirect(`/catalog?error=${encodeURIComponent(message)}`);
}

function catalogOk(message: string): never {
  redirect(`/catalog?ok=${encodeURIComponent(message)}`);
}

export async function createVehicleTypeAction(formData: FormData) {
  await requireArea('catalog');
  const code = normalizeCode(String(formData.get('code') ?? ''));
  const name = String(formData.get('name') ?? '').trim();
  const capacityMin = parseNumber(formData.get('capacity_kg_min'));
  const capacityMax = parseNumber(formData.get('capacity_kg_max'));
  const countryId = String(formData.get('country_id') ?? '').trim();

  if (!code) catalogError('A vehicle type code is required.');
  if (!name) catalogError('A vehicle type name is required.');
  if (capacityMin === null || capacityMin <= 0) {
    catalogError('The minimum capacity must be greater than zero.');
  }
  if (capacityMax === null || capacityMax < capacityMin) {
    catalogError('The maximum capacity must not be smaller than the minimum.');
  }

  const supabase = await client();
  const iconUrl = await catalogueIconPath(supabase, formData, ICON_FOLDERS.vehicle, code);
  const { error } = await supabase.from('vehicle_types').insert({
    code,
    name,
    description: String(formData.get('description') ?? '').trim() || null,
    icon_url: iconUrl,
    country_id: countryId || null,
    capacity_kg_min: capacityMin,
    capacity_kg_max: capacityMax,
    capacity_m3_min: parseNumber(formData.get('capacity_m3_min')),
    capacity_m3_max: parseNumber(formData.get('capacity_m3_max')),
    number_of_wheels: parseNumber(formData.get('number_of_wheels')),
    requires_special_licence: parseBoolean(formData.get('requires_special_licence')),
    display_order: parseNumber(formData.get('display_order')) ?? 0,
    is_active: true,
  });
  if (error) catalogError(error.message);

  revalidatePath('/catalog');
  catalogOk(`${name} added to the vehicle catalogue.`);
}

export async function updateVehicleTypeAction(formData: FormData) {
  await requireArea('catalog');
  const id = String(formData.get('id') ?? '');
  const code = normalizeCode(String(formData.get('code') ?? ''));
  const name = String(formData.get('name') ?? '').trim();
  const capacityMin = parseNumber(formData.get('capacity_kg_min'));
  const capacityMax = parseNumber(formData.get('capacity_kg_max'));
  const countryId = String(formData.get('country_id') ?? '').trim();

  if (!id) catalogError('The vehicle type to update is missing.');
  if (!code) catalogError('A vehicle type code is required.');
  if (!name) catalogError('A vehicle type name is required.');
  if (capacityMin === null || capacityMin <= 0) {
    catalogError('The minimum capacity must be greater than zero.');
  }
  if (capacityMax === null || capacityMax < capacityMin) {
    catalogError('The maximum capacity must not be smaller than the minimum.');
  }

  const supabase = await client();
  const iconUrl = await catalogueIconPath(supabase, formData, ICON_FOLDERS.vehicle, code);
  const { error } = await supabase
    .from('vehicle_types')
    .update({
      code,
      name,
      description: String(formData.get('description') ?? '').trim() || null,
      icon_url: iconUrl,
      country_id: countryId || null,
      capacity_kg_min: capacityMin,
      capacity_kg_max: capacityMax,
      capacity_m3_min: parseNumber(formData.get('capacity_m3_min')),
      capacity_m3_max: parseNumber(formData.get('capacity_m3_max')),
      number_of_wheels: parseNumber(formData.get('number_of_wheels')),
      requires_special_licence: parseBoolean(formData.get('requires_special_licence')),
      display_order: parseNumber(formData.get('display_order')) ?? 0,
    })
    .eq('id', id);
  if (error) catalogError(error.message);

  revalidatePath('/catalog');
  revalidatePath(`/catalog/vehicle-types/${id}`);
  catalogOk(`${name} updated.`);
}

export async function toggleVehicleTypeAction(formData: FormData) {
  await requireArea('catalog');
  const id = String(formData.get('id') ?? '');
  const active = formData.get('active') === 'true';
  if (!id) return;
  const supabase = await client();
  const { error } = await supabase.from('vehicle_types').update({ is_active: active }).eq('id', id);
  if (error) catalogError(error.message);

  revalidatePath('/catalog');
  catalogOk(active ? 'Vehicle type activated.' : 'Vehicle type deactivated.');
}

// Deleting is offered for rows nothing references yet. Once a vehicle, a
// pricing plan or a quote points at a catalogue row, the database refuses the
// delete and the operator deactivates the row instead.
export async function deleteVehicleTypeAction(formData: FormData) {
  await requireArea('catalog');
  const id = String(formData.get('id') ?? '');
  if (!id) return;
  const supabase = await client();
  const { error } = await supabase.from('vehicle_types').delete().eq('id', id);
  if (error) {
    catalogError(
      `This vehicle type is referenced by existing data, so it cannot be deleted. ` +
        `Deactivate it instead. (${error.message})`,
    );
  }

  revalidatePath('/catalog');
  catalogOk('Vehicle type deleted.');
}

export async function createCargoTypeAction(formData: FormData) {
  await requireArea('catalog');
  const code = normalizeCode(String(formData.get('code') ?? ''));
  const name = String(formData.get('name') ?? '').trim();
  const countryId = String(formData.get('country_id') ?? '').trim();
  const categoryId = String(formData.get('category_id') ?? '').trim();

  if (!code) catalogError('A cargo type code is required.');
  if (!name) catalogError('A cargo type name is required.');

  const allowed = formData.getAll('allowed_vehicle_type_codes').map((value) => String(value));
  const prohibited = formData.getAll('prohibited_vehicle_type_codes').map((value) => String(value));

  const supabase = await client();
  const iconUrl = await catalogueIconPath(supabase, formData, ICON_FOLDERS.cargo, code);
  const { error } = await supabase.from('cargo_types').insert({
    code,
    name,
    description: String(formData.get('description') ?? '').trim() || null,
    icon_url: iconUrl,
    country_id: countryId || null,
    category_id: categoryId || null,
    requires_special_handling: parseBoolean(formData.get('requires_special_handling')),
    requires_declared_value: parseBoolean(formData.get('requires_declared_value')),
    requires_insurance: parseBoolean(formData.get('requires_insurance')),
    allowed_vehicle_type_codes: allowed,
    prohibited_vehicle_type_codes: prohibited,
    max_value_tzs: parseNumber(formData.get('max_value_tzs')),
    display_order: parseNumber(formData.get('display_order')) ?? 0,
    is_active: true,
  });
  if (error) catalogError(error.message);

  revalidatePath('/catalog');
  catalogOk(`${name} added to the cargo catalogue.`);
}

export async function updateCargoTypeAction(formData: FormData) {
  await requireArea('catalog');
  const id = String(formData.get('id') ?? '');
  const code = normalizeCode(String(formData.get('code') ?? ''));
  const name = String(formData.get('name') ?? '').trim();
  const countryId = String(formData.get('country_id') ?? '').trim();
  const categoryId = String(formData.get('category_id') ?? '').trim();

  if (!id) catalogError('The cargo type to update is missing.');
  if (!code) catalogError('A cargo type code is required.');
  if (!name) catalogError('A cargo type name is required.');

  const allowed = formData.getAll('allowed_vehicle_type_codes').map((value) => String(value));
  const prohibited = formData.getAll('prohibited_vehicle_type_codes').map((value) => String(value));

  const supabase = await client();
  const iconUrl = await catalogueIconPath(supabase, formData, ICON_FOLDERS.cargo, code);
  const { error } = await supabase
    .from('cargo_types')
    .update({
      code,
      name,
      description: String(formData.get('description') ?? '').trim() || null,
      icon_url: iconUrl,
      country_id: countryId || null,
      category_id: categoryId || null,
      requires_special_handling: parseBoolean(formData.get('requires_special_handling')),
      requires_declared_value: parseBoolean(formData.get('requires_declared_value')),
      requires_insurance: parseBoolean(formData.get('requires_insurance')),
      allowed_vehicle_type_codes: allowed,
      prohibited_vehicle_type_codes: prohibited,
      max_value_tzs: parseNumber(formData.get('max_value_tzs')),
      display_order: parseNumber(formData.get('display_order')) ?? 0,
    })
    .eq('id', id);
  if (error) catalogError(error.message);

  revalidatePath('/catalog');
  revalidatePath(`/catalog/cargo-types/${id}`);
  catalogOk(`${name} updated.`);
}

export async function toggleCargoTypeAction(formData: FormData) {
  await requireArea('catalog');
  const id = String(formData.get('id') ?? '');
  const active = formData.get('active') === 'true';
  if (!id) return;
  const supabase = await client();
  const { error } = await supabase.from('cargo_types').update({ is_active: active }).eq('id', id);
  if (error) catalogError(error.message);

  revalidatePath('/catalog');
  catalogOk(active ? 'Cargo type activated.' : 'Cargo type deactivated.');
}

export async function deleteCargoTypeAction(formData: FormData) {
  await requireArea('catalog');
  const id = String(formData.get('id') ?? '');
  if (!id) return;
  const supabase = await client();
  const { error } = await supabase.from('cargo_types').delete().eq('id', id);
  if (error) {
    catalogError(
      `This cargo type is referenced by existing data, so it cannot be deleted. ` +
        `Deactivate it instead. (${error.message})`,
    );
  }

  revalidatePath('/catalog');
  catalogOk('Cargo type deleted.');
}
