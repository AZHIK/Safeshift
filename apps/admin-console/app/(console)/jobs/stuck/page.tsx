import { friendlyError } from '@/lib/errors';
import Link from 'next/link';

import { cancelJobAsOpsAction, redispatchJobAction, releaseDriverAction } from '@/app/actions/jobs';
import { ConfirmSubmit } from '@/components/confirm-submit';
import { DataTable } from '@/components/data-table';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import { shortId } from '@/lib/format';
import { requireArea } from '@/lib/guard';
import { createClient } from '@/lib/supabase/server';
import { RecordActions } from '@/components/record-actions';

export const dynamic = 'force-dynamic';

type StuckJob = {
  job_id: string;
  status: string;
  issue: string;
  minutes_in_status: number;
  customer_name: string | null;
  customer_id: string;
  driver_name: string | null;
  driver_id: string | null;
  driver_gps_minutes: number | null;
  dispatch_attempts: number;
  suggested_action: 'redispatch' | 'release' | 'contact';
};

function duration(minutes: number): string {
  if (minutes < 60) return `${minutes} min`;
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  return rest ? `${hours} h ${rest} min` : `${hours} h`;
}

export default async function StuckJobsPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireArea('jobs');
  const params = await searchParams;
  const supabase = await createClient();
  const { data, error } = await supabase.rpc('admin_stuck_jobs', { p_limit: 200 });
  const rows = (data ?? []) as StuckJob[];
  const selected = typeof params.job === 'string' ? `job-${params.job}` : undefined;

  return (
    <>
      <PageHeader
        title="Jobs that need help"
        description="Live moves over the time limit for their stage, or with a driver whose GPS has gone quiet. Oldest first. Each row shows the reason and the next step."
        actions={
          <Link className="btn" href="/jobs">
            All jobs
          </Link>
        }
      />
      <Notice searchParams={params} />
      {error ? (
        <div className="notice notice-error" role="alert">
          We could not load the jobs that need help ({friendlyError(error.message)}).{' '}
          <Link className="btn btn-sm" href="/jobs/stuck">
            Try again
          </Link>
        </div>
      ) : null}
      <div className="card">
        <DataTable
          columns={['Job', 'Why it needs help', 'Status', 'For', 'Customer', 'Driver']}
          rows={rows.map((job) => [
            <Link className="mono" key="j" href={`/jobs/${job.job_id}`}>
              {shortId(job.job_id)}
            </Link>,
            <span key="i">{job.issue}</span>,
            <StatusBadge key="s" value={job.status} />,
            <span className="small" key="f">
              {duration(job.minutes_in_status)}
              {job.driver_id === null && job.dispatch_attempts > 0
                ? ` · ${job.dispatch_attempts} rounds`
                : ''}
            </span>,
            <span className="small" key="c">
              {job.customer_name ?? shortId(job.customer_id)}
            </span>,
            <span className="small" key="d">
              {job.driver_id ? (job.driver_name ?? shortId(job.driver_id)) : '—'}
              {job.driver_gps_minutes !== null && job.driver_gps_minutes >= 5 ? (
                <span className="muted"> · GPS {duration(job.driver_gps_minutes)} ago</span>
              ) : null}
            </span>,
          ])}
          rowIds={rows.map((job) => `job-${job.job_id}`)}
          selectedId={selected}
          actions={rows.map((job) => (
            <div className="row-actions" key={job.job_id}>
              {/* The suggested next step is a visible button, not a menu item. */}
              {job.suggested_action === 'redispatch' ? (
                <form action={redispatchJobAction}>
                  <input type="hidden" name="job_id" value={job.job_id} />
                  <input type="hidden" name="return_to" value="/jobs/stuck" />
                  <button className="btn btn-sm btn-primary" type="submit">
                    Search for a driver
                  </button>
                </form>
              ) : job.suggested_action === 'release' ? (
                <form action={releaseDriverAction}>
                  <input type="hidden" name="job_id" value={job.job_id} />
                  <input type="hidden" name="return_to" value="/jobs/stuck" />
                  <input
                    type="hidden"
                    name="reason"
                    value={`Released by operations: ${job.issue}`}
                  />
                  <ConfirmSubmit
                    className="btn btn-sm btn-primary"
                    message="Release the driver? The job goes back to dispatch to find someone else."
                  >
                    Find another driver
                  </ConfirmSubmit>
                </form>
              ) : (
                <Link className="btn btn-sm btn-primary" href={`/jobs/${job.job_id}`}>
                  Contact the driver
                </Link>
              )}
              <RecordActions
                table="jobs"
                id={job.job_id}
                generic="view"
                label={`More actions for job ${shortId(job.job_id)}`}
                viewHref={`/jobs/${job.job_id}`}
                items={[
                  {
                    kind: 'form',
                    label: 'Cancel job',
                    action: cancelJobAsOpsAction,
                    fields: { job_id: job.job_id, return_to: '/jobs/stuck' },
                    reason: 'Why are you cancelling this job?',
                    confirm:
                      'The customer and driver are told the job was cancelled by operations.',
                    danger: true,
                  },
                ]}
              />
            </div>
          ))}
          empty={error ? '' : 'No jobs need help right now.'}
        />
      </div>
    </>
  );
}
