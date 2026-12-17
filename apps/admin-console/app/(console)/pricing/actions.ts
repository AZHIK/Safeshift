'use server';

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';

import { requireArea } from '@/lib/guard';
import {
  toPlanPayload,
  toSavePayload,
  validateDraft,
  validatePlanDetails,
  type PlanDetails,
  type PricingDraft,
} from '@/lib/pricing/draft';
import { createClient } from '@/lib/supabase/server';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function go(path: string, kind: 'ok' | 'error', message: string): never {
  redirect(`${path}?${kind}=${encodeURIComponent(message)}`);
}

function field(formData: FormData, name: string): string {
  return String(formData.get(name) ?? '').trim();
}

function uuidField(formData: FormData, name: string, back: string): string {
  const value = field(formData, name);
  if (!UUID_RE.test(value)) go(back, 'error', `Missing or invalid ${name.replace(/_/g, ' ')}.`);
  return value;
}

const planPath = (planId: string) => `/pricing/${planId}`;
const versionPath = (planId: string, versionId: string) =>
  `/pricing/${planId}/versions/${versionId}`;

// ---------------------------------------------------------------------------
// Plans
// ---------------------------------------------------------------------------

export type CreatePlanResult =
  | { ok: true; planId: string; versionId: string }
  | { ok: false; errors: string[] };

/**
 * Creates an inactive plan with a complete version 1 draft from the one form.
 * Nothing prices bookings until the version is published and the plan is
 * activated, each as its own confirmed step.
 */
export async function createPricingPlanAction(
  plan: PlanDetails,
  draft: PricingDraft,
): Promise<CreatePlanResult> {
  await requireArea('pricing');
  const issues = [...validatePlanDetails(plan), ...validateDraft(draft)];
  if (issues.length > 0) {
    return { ok: false, errors: issues.map((i) => `${i.section}: ${i.message}`) };
  }

  const supabase = await createClient();
  const { data, error } = await supabase.rpc('admin_create_pricing_plan_draft', {
    p_plan: toPlanPayload(plan),
    p_draft: toSavePayload(draft),
  });
  if (error) {
    const message = /pricing_plans_code|duplicate key/.test(error.message)
      ? 'Plan details: another plan already uses this code.'
      : error.message;
    return { ok: false, errors: [message] };
  }
  const ids = (data ?? {}) as { plan_id?: string; version_id?: string };
  if (!ids.plan_id || !ids.version_id) {
    return { ok: false, errors: ['The plan was not created. Try again.'] };
  }
  revalidatePath('/pricing', 'layout');
  return { ok: true, planId: ids.plan_id, versionId: ids.version_id };
}

/** Name and description only. Activation is its own confirmed step. */
export async function updatePricingPlanAction(formData: FormData) {
  await requireArea('pricing');
  const planId = uuidField(formData, 'plan_id', '/pricing');
  const back = planPath(planId);
  const name = field(formData, 'name');
  if (!name) go(back, 'error', 'Name is required.');

  const supabase = await createClient();
  const { data: current, error: readError } = await supabase
    .from('pricing_plans')
    .select('is_active')
    .eq('id', planId)
    .maybeSingle();
  if (readError) go(back, 'error', readError.message);
  if (!current) go('/pricing', 'error', 'Pricing plan not found.');

  const { error } = await supabase.rpc('admin_update_pricing_plan', {
    p_plan_id: planId,
    p_name: name,
    p_description: field(formData, 'description') || null,
    p_is_active: Boolean(current.is_active),
  });
  if (error) go(back, 'error', error.message);
  revalidatePath('/pricing');
  revalidatePath(back);
  go(back, 'ok', 'Plan details saved.');
}

/**
 * Activates or deactivates a plan. The console asks for confirmation first,
 * and the database refuses to activate a plan with no published version.
 */
export async function setPricingPlanActiveAction(formData: FormData) {
  await requireArea('pricing');
  const planId = uuidField(formData, 'plan_id', '/pricing');
  const active = field(formData, 'active') === 'true';
  const back = field(formData, 'back') === 'list' ? '/pricing' : planPath(planId);

  const supabase = await createClient();
  const { data: current, error: readError } = await supabase
    .from('pricing_plans')
    .select('name, description')
    .eq('id', planId)
    .maybeSingle();
  if (readError) go(back, 'error', readError.message);
  if (!current) go('/pricing', 'error', 'Pricing plan not found.');

  const { error } = await supabase.rpc('admin_update_pricing_plan', {
    p_plan_id: planId,
    p_name: String(current.name),
    p_description: (current.description as string | null) ?? null,
    p_is_active: active,
  });
  if (error) {
    const message = /publish a version/.test(error.message)
      ? 'Publish a version of this plan before activating it.'
      : error.message;
    go(back, 'error', message);
  }
  revalidatePath('/pricing');
  revalidatePath(planPath(planId));
  go(
    back,
    'ok',
    active
      ? 'Plan activated. New bookings it covers are priced with its version in force.'
      : 'Plan deactivated. It no longer prices new bookings.',
  );
}

/** Deletes a plan that has never priced a quote. */
export async function deletePricingPlanAction(formData: FormData) {
  await requireArea('pricing');
  const planId = uuidField(formData, 'plan_id', '/pricing');
  const supabase = await createClient();
  const { error } = await supabase.rpc('admin_delete_pricing_plan', { p_plan_id: planId });
  if (error) {
    const message = /used in quotes/.test(error.message)
      ? 'This plan has priced quotes, so it is kept for the record. Deactivate it instead.'
      : error.message;
    go(planPath(planId), 'error', message);
  }
  revalidatePath('/pricing');
  go('/pricing', 'ok', 'Plan deleted.');
}

// ---------------------------------------------------------------------------
// Drafts
// ---------------------------------------------------------------------------

/** Opens a draft from the latest published version, or from an older one. */
export async function createDraftAction(formData: FormData) {
  await requireArea('pricing');
  const planId = uuidField(formData, 'plan_id', '/pricing');
  const source = field(formData, 'source_version_id');
  if (source && !UUID_RE.test(source)) go(planPath(planId), 'error', 'Invalid source version.');

  const supabase = await createClient();
  const { data, error } = await supabase.rpc('admin_create_pricing_draft', {
    p_plan_id: planId,
    p_source_version_id: source || null,
  });
  if (error) go(planPath(planId), 'error', error.message);
  revalidatePath(planPath(planId));
  go(
    versionPath(planId, String(data)),
    'ok',
    source ? 'Draft created from the older version. Review it, then publish.' : 'Draft created.',
  );
}

export type SaveDraftResult = { ok: true } | { ok: false; errors: string[] };

/** Saves the whole draft. Returns errors instead of redirecting so edits survive. */
export async function saveDraftAction(
  versionId: string,
  draft: PricingDraft,
): Promise<SaveDraftResult> {
  await requireArea('pricing');
  if (!UUID_RE.test(versionId)) return { ok: false, errors: ['Invalid version.'] };

  const issues = validateDraft(draft);
  if (issues.length > 0) {
    return { ok: false, errors: issues.map((i) => `${i.section}: ${i.message}`) };
  }

  const supabase = await createClient();
  const { error } = await supabase.rpc('admin_save_pricing_draft', {
    p_version_id: versionId,
    p_draft: toSavePayload(draft),
  });
  if (error) return { ok: false, errors: [error.message] };
  revalidatePath('/pricing', 'layout');
  return { ok: true };
}

/**
 * Saves changes to a published version that has not priced any quote yet.
 * The database refuses once a quote uses it; changes then need a new draft.
 */
export async function saveUnusedVersionAction(
  versionId: string,
  draft: PricingDraft,
): Promise<SaveDraftResult> {
  await requireArea('pricing');
  if (!UUID_RE.test(versionId)) return { ok: false, errors: ['Invalid version.'] };

  const issues = validateDraft(draft);
  if (issues.length > 0) {
    return { ok: false, errors: issues.map((i) => `${i.section}: ${i.message}`) };
  }

  const supabase = await createClient();
  const { error } = await supabase.rpc('admin_edit_unused_pricing_version', {
    p_version_id: versionId,
    p_draft: toSavePayload(draft),
  });
  if (error) return { ok: false, errors: [error.message] };
  revalidatePath('/pricing', 'layout');
  return { ok: true };
}

/** Publishes now, or at `effective_from` (an ISO timestamp) when given. */
export async function publishDraftAction(formData: FormData) {
  await requireArea('pricing');
  const planId = uuidField(formData, 'plan_id', '/pricing');
  const versionId = uuidField(formData, 'version_id', planPath(planId));
  const back = versionPath(planId, versionId);

  const when = field(formData, 'effective_from');
  let effectiveFrom: string | null = null;
  if (when) {
    const at = new Date(when);
    if (Number.isNaN(at.getTime())) go(back, 'error', 'Choose a valid start date and time.');
    effectiveFrom = at.toISOString();
  }

  const supabase = await createClient();
  const { error } = await supabase.rpc('admin_publish_pricing_draft', {
    p_version_id: versionId,
    p_effective_from: effectiveFrom,
  });
  if (error) go(back, 'error', error.message);
  revalidatePath('/pricing', 'layout');
  const { data: plan } = await supabase
    .from('pricing_plans')
    .select('is_active')
    .eq('id', planId)
    .maybeSingle();
  const inactive = plan ? !plan.is_active : false;
  const published = effectiveFrom
    ? 'Version scheduled. The current version applies until it starts.'
    : 'Version published.';
  go(
    planPath(planId),
    'ok',
    inactive
      ? `${published} The plan is still inactive: activate it when you are ready.`
      : published,
  );
}

/** Deletes an unpublished draft. */
export async function discardDraftAction(formData: FormData) {
  await requireArea('pricing');
  const planId = uuidField(formData, 'plan_id', '/pricing');
  const versionId = uuidField(formData, 'version_id', planPath(planId));
  const supabase = await createClient();
  const { error } = await supabase.rpc('admin_discard_pricing_draft', { p_version_id: versionId });
  if (error) go(versionPath(planId, versionId), 'error', error.message);
  revalidatePath(planPath(planId));
  go(planPath(planId), 'ok', 'Draft discarded.');
}

// ---------------------------------------------------------------------------
// Preview
// ---------------------------------------------------------------------------

export type PreviewInput = {
  distance_km: number;
  duration_min: number;
  weight_kg: number;
  volume_m3: number;
  cargo_type_id: string | null;
  equipment_ids: string[];
  zone_id: string | null;
  /** ISO timestamp; time multipliers depend on it. */
  at: string;
};

export type PreviewResult =
  { ok: true; quote: Record<string, unknown> } | { ok: false; error: string };

/** Prices a trip against a saved version (drafts included). */
export async function previewQuoteAction(
  versionId: string,
  input: PreviewInput,
): Promise<PreviewResult> {
  await requireArea('pricing');
  if (!UUID_RE.test(versionId)) return { ok: false, error: 'Invalid version.' };
  const numbers = [input.distance_km, input.duration_min, input.weight_kg, input.volume_m3];
  if (numbers.some((n) => !Number.isFinite(n) || n < 0)) {
    return { ok: false, error: 'Distance, duration, weight and volume must be 0 or more.' };
  }
  const at = new Date(input.at);
  if (Number.isNaN(at.getTime())) return { ok: false, error: 'Choose a valid trip time.' };

  const supabase = await createClient();
  const { data, error } = await supabase.rpc('quote_preview', {
    p_pricing_plan_version_id: versionId,
    p_distance_km: input.distance_km,
    p_duration_min: input.duration_min,
    p_weight_kg: input.weight_kg,
    p_volume_m3: input.volume_m3,
    p_cargo_type_id: input.cargo_type_id || null,
    p_equipment_ids: input.equipment_ids.length ? input.equipment_ids : null,
    p_zone_id: input.zone_id || null,
    p_at_time: at.toISOString(),
  });
  if (error) return { ok: false, error: error.message };
  return { ok: true, quote: (data ?? {}) as Record<string, unknown> };
}
