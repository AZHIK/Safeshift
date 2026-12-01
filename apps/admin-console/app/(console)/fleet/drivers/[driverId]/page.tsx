import Link from 'next/link';
import { notFound } from 'next/navigation';

import { ConfirmSubmit } from '@/components/confirm-submit';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import { fleetContext, fleetHref } from '@/lib/fleet';
import { formatDate } from '@/lib/format';

import { assignVehicleAction, removeDriverAction } from '../../actions';
import { DocumentChecklist, loadChecklist } from '../../document-checklist';
import { DocumentsTable } from '../../documents-table';
import { DocumentUpload, type DocumentType } from '../../document-upload';
import { FleetTabs } from '../../fleet-tabs';
import { PhotoManager } from '../../photos';
import type { FleetDriver } from '../page';

export const dynamic = 'force-dynamic';

type FleetVehicle = {
  vehicle_id: string;
  registration_number: string;
  vehicle_type: string;
  is_active: boolean;
  driver_id: string | null;
  verification_status: string;
};

export default async function FleetDriverPage({
  params,
  searchParams,
}: {
  params: Promise<{ driverId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const [{ driverId }, sp] = await Promise.all([params, searchParams]);
  const ctx = await fleetContext(sp);
  const [
    { data: drivers },
    { data: vehicles },
    { data: types },
    { data: canDrivers },
    { data: canVehicles },
  ] = await Promise.all([
    ctx.supabase.rpc('fleet_driver_list', { p_fleet: ctx.fleetId }),
    ctx.supabase.rpc('fleet_vehicle_list', { p_fleet: ctx.fleetId }),
    ctx.supabase.rpc('fleet_document_types', { p_fleet: ctx.fleetId, p_kind: 'driver' }),
    ctx.supabase.rpc('fleet_can_manage', { p_fleet: ctx.fleetId, p_what: 'drivers' }),
    ctx.supabase.rpc('fleet_can_manage', { p_fleet: ctx.fleetId, p_what: 'vehicles' }),
  ]);
  const driver = ((drivers ?? []) as FleetDriver[]).find((d) => d.driver_id === driverId);
  if (!driver) notFound();
  const checklist = await loadChecklist(ctx, 'driver', driver.driver_id);
  // The profile picture / vehicle photos every driver must have (migration 0194).
  const { data: mediaPaths } = await ctx.supabase.rpc('fleet_media', {
    p_fleet: ctx.fleetId,
    p_kind: 'driver',
    p_subject: driver.driver_id,
  });
  const paths = ((mediaPaths ?? []) as string[]).filter(Boolean);
  const { data: signedPhotos } = paths.length
    ? await ctx.supabase.storage.from('profile-photos').createSignedUrls(paths, 600)
    : { data: [] };
  const photos = (signedPhotos ?? [])
    .map((p) => (p.error ? null : p.signedUrl))
    .filter((url): url is string => Boolean(url));
  const firstMissing = checklist.rows.find((r) => r.is_required && r.is_missing)?.document_type_id;
  const fleetVehicles = ((vehicles ?? []) as FleetVehicle[]).filter((v) => v.is_active);
  const back = fleetHref(`/fleet/drivers/${driverId}`, ctx.query);

  return (
    <>
      <PageHeader
        title={driver.full_name ?? 'Driver'}
        description={[driver.phone, driver.email].filter(Boolean).join(' · ')}
        actions={
          <Link className="btn" href={fleetHref('/fleet/drivers', ctx.query)}>
            All drivers
          </Link>
        }
      />
      <FleetTabs
        current="/fleet/drivers"
        fleetId={ctx.fleetId}
        owned={ctx.owned}
        query={ctx.query}
      />
      <div className="section-stack">
        <div className="card card-pad">
          <dl className="detail-grid">
            <div>
              <dt>Verification</dt>
              <dd>
                <StatusBadge value={driver.verification_status} />
              </dd>
            </div>
            <div>
              <dt>Now</dt>
              <dd>
                {driver.active_job_id ? 'On a job' : driver.is_available ? 'Online' : 'Offline'}
                {driver.location_updated_at ? (
                  <div className="small muted">
                    Last seen {formatDate(driver.location_updated_at)}
                  </div>
                ) : null}
              </dd>
            </div>
            <div>
              <dt>Trips · rating</dt>
              <dd>
                {driver.total_trips} · ★ {Number(driver.rating ?? 0).toFixed(1)}
              </dd>
            </div>
            <div>
              <dt>In the fleet since</dt>
              <dd>{formatDate(driver.joined_at)}</dd>
            </div>
          </dl>
          {driver.verification_status !== 'verified' ? (
            <p className="small muted" style={{ marginTop: 12 }}>
              {driver.full_name ?? 'This driver'} can take jobs once SafeShift has verified their
              documents. Upload their driving licence and national ID below. They sign in to the
              SafeShift Driver app with {driver.phone ?? 'their phone'}.
            </p>
          ) : null}
        </div>

        <div className="card card-pad">
          <h2 className="card-title">Vehicle</h2>
          {canVehicles ? (
            <form
              action={assignVehicleAction}
              className="inline"
              style={{ gap: 8, marginTop: 10, flexWrap: 'wrap' }}
            >
              <input name="fleet_id" type="hidden" value={ctx.fleetId} />
              <input name="back" type="hidden" value={back} />
              <input name="driver_id" type="hidden" value={driver.driver_id} />
              <select
                className="input"
                defaultValue={driver.vehicle_id ?? ''}
                name="vehicle_id"
                required
                style={{ maxWidth: 360 }}
              >
                <option disabled value="">
                  Choose a vehicle
                </option>
                {fleetVehicles.map((v) => (
                  <option key={v.vehicle_id} value={v.vehicle_id}>
                    {v.registration_number} · {v.vehicle_type}
                    {v.verification_status !== 'verified' ? ' (not verified yet)' : ''}
                    {v.driver_id && v.driver_id !== driver.driver_id
                      ? ' (driven by someone else)'
                      : ''}
                  </option>
                ))}
              </select>
              <button
                className="btn btn-primary"
                disabled={Boolean(driver.active_job_id)}
                type="submit"
              >
                {driver.vehicle_id ? 'Change vehicle' : 'Assign vehicle'}
              </button>
              {driver.vehicle_id ? (
                <Link
                  className="btn"
                  href={fleetHref(`/fleet/vehicles/${driver.vehicle_id}`, ctx.query)}
                >
                  Open {driver.vehicle_registration}
                </Link>
              ) : null}
            </form>
          ) : (
            <p>{driver.vehicle_registration ?? 'No vehicle'}</p>
          )}
          {fleetVehicles.length === 0 ? (
            <p className="small muted" style={{ marginTop: 8 }}>
              Your fleet has no vehicles yet.{' '}
              <Link href={fleetHref('/fleet/vehicles', ctx.query)}>Add one</Link>.
            </p>
          ) : null}
          {driver.active_job_id ? (
            <p className="small muted" style={{ marginTop: 8 }}>
              The vehicle can be changed once the current job is finished.
            </p>
          ) : null}
        </div>

        <div className="card card-pad">
          <h2 className="card-title">Profile photo</h2>
          <div style={{ marginTop: 10 }}>
            <PhotoManager
              canEdit={Boolean(canDrivers)}
              fleetId={ctx.fleetId}
              kind="driver"
              photos={photos}
              subjectId={driver.driver_id}
            />
          </div>
        </div>

        <div className="card card-pad">
          <h2 className="card-title">Documents</h2>
          <div style={{ marginTop: 10 }}>
            <DocumentChecklist error={checklist.error} rows={checklist.rows} />
            <details style={{ marginTop: 12 }}>
              <summary className="small" style={{ cursor: 'pointer' }}>
                All uploads, including replaced ones
              </summary>
              <div style={{ marginTop: 8 }}>
                <DocumentsTable ctx={ctx} kind="driver" subjectId={driver.driver_id} />
              </div>
            </details>
          </div>
          {canDrivers ? (
            <>
              <h3 className="card-title" style={{ marginTop: 18, fontSize: 15 }}>
                Upload a document
              </h3>
              <DocumentUpload
                fleetId={ctx.fleetId}
                kind="driver"
                suggested={firstMissing}
                subjectId={driver.driver_id}
                types={(types ?? []) as DocumentType[]}
              />
            </>
          ) : null}
        </div>

        {canDrivers ? (
          <div className="card card-pad">
            <h2 className="card-title">Remove from the fleet</h2>
            <form action={removeDriverAction} className="form" style={{ marginTop: 10 }}>
              <input name="fleet_id" type="hidden" value={ctx.fleetId} />
              <input name="driver_id" type="hidden" value={driver.driver_id} />
              <input name="back" type="hidden" value={back} />
              <label className="field">
                Reason
                <input className="input" minLength={3} name="reason" required />
              </label>
              <p className="small muted">
                Their SafeShift account stays. They lose access to your vehicles and their future
                jobs are no longer paid to your fleet.
              </p>
              <div>
                <ConfirmSubmit
                  message={`Remove ${driver.full_name ?? 'this driver'} from your fleet?`}
                >
                  Remove driver
                </ConfirmSubmit>
              </div>
            </form>
          </div>
        ) : null}
      </div>
    </>
  );
}
