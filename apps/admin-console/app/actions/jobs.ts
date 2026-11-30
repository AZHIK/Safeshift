'use server';

// Each action checks the caller may use its area before anything else; the
// database functions then check the exact permission and territory.

import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';

import { safeReturnPath, withMessage } from '@/lib/return-path';
import { requireArea } from '@/lib/guard';
import { createClient } from '@/lib/supabase/server';

const STUCK_PATH = '/jobs/stuck';
const RETURN_PATHS = [STUCK_PATH, '/dashboard'];

type Reply = (kind: 'ok' | 'error', message: string) => never;

/**
 * Reads the job id and returns a function that sends the person back where
 * they acted (Home or the list of jobs that need help), at the job's row.
 * Everything is per call: nothing is kept between requests.
 */
function readJob(formData: FormData): { jobId: string; back: Reply } {
  const path = safeReturnPath(formData, RETURN_PATHS, STUCK_PATH);
  const jobId = String(formData.get('job_id') ?? '').trim();
  const valid = /^[0-9a-f-]{36}$/i.test(jobId);
  const back: Reply = (kind, message) =>
    redirect(withMessage(path, kind, message, valid ? `job-${jobId}` : undefined));
  if (!valid) back('error', 'Missing or invalid job id.');
  return { jobId, back };
}

function refresh() {
  revalidatePath(STUCK_PATH);
  revalidatePath('/dashboard');
}

/** Runs the next dispatch round now (radius and attempt cap stay server-side). */
export async function redispatchJobAction(formData: FormData) {
  await requireArea('jobs');
  const { jobId, back } = readJob(formData);
  const supabase = await createClient();
  const { data, error } = await supabase.rpc('job_request_dispatch', { p_job_id: jobId });
  if (error) back('error', error.message);
  refresh();
  const count = Number((data as { count?: number } | null)?.count ?? 0);
  const reason = (data as { reason?: string | null } | null)?.reason;
  back(
    'ok',
    count > 0
      ? `Offered to ${count} driver${count === 1 ? '' : 's'}.`
      : `No driver offered: ${reason ?? 'no match yet'}.`,
  );
}

/** Takes the job off its driver and re-dispatches it to someone else. */
export async function releaseDriverAction(formData: FormData) {
  await requireArea('jobs');
  const { jobId, back } = readJob(formData);
  const reason = String(formData.get('reason') ?? '').trim() || 'Released by operations';
  const supabase = await createClient();
  const { error } = await supabase.rpc('job_driver_release', {
    p_job_id: jobId,
    p_reason: reason,
  });
  if (error) back('error', error.message);
  refresh();
  back('ok', 'Driver released. The move is searching for a new driver.');
}

/** Cancels as operations. job_cancel charges no fee for an admin cancellation. */
export async function cancelJobAsOpsAction(formData: FormData) {
  await requireArea('jobs');
  const { jobId, back } = readJob(formData);
  const reason = String(formData.get('reason') ?? '').trim();
  if (reason.length < 3) back('error', 'Give a reason for cancelling.');
  const supabase = await createClient();
  const { data: auth } = await supabase.auth.getUser();
  if (!auth.user) return back('error', 'Your session has expired.');
  const { error } = await supabase.rpc('job_cancel', {
    p_job_id: jobId,
    p_cancelled_by: auth.user.id,
    p_reason: reason,
  });
  if (error) back('error', error.message);
  refresh();
  revalidatePath('/jobs');
  back('ok', 'Job cancelled.');
}
