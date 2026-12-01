import Link from 'next/link';
import { notFound } from 'next/navigation';

import { ConfirmSubmit } from '@/components/confirm-submit';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import { fleetContext, fleetHref } from '@/lib/fleet';
import { formatDate } from '@/lib/format';

import { assignVehicleAction, setVehicleActiveAction } from '../../actions';
import { DocumentChecklist, loadChecklist } from '../../document-checklist';
import { DocumentsTable } from '../../documents-table';
import { DocumentUpload, type DocumentType } from '../../document-upload';
import type { FleetDriver } from '../../drivers/page';
import { FleetTabs } from '../../fleet-tabs';
import { PhotoManager } from '../../photos';
import type { FleetVehicleRow } from '../page';

export const dynamic = 'force-dynamic';

export default async function FleetVehiclePage({
  params,
  searchParams,
}: {
  params: Promise<{ vehicleId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const [{ vehicleId }, sp] = await Promise.all([params, searchParams]);
  const ctx = await fleetContext(sp);
  const [{ data: vehicles }, { data: drivers }, { data: types }, { data: canManage }] =
    await Promise.all([
      ctx.supabase.rpc('fleet_vehicle_list', { p_fleet: ctx.fleetId }),
      ctx.supabase.rpc('fleet_driver_list', { p_fleet: ctx.fleetId }),
      ctx.supabase.rpc('fleet_document_types', { p_fleet: ctx.fleetId, p_kind: 'vehicle' }),
      ctx.supabase.rpc('fleet_can_manage', { p_fleet: ctx.fleetId, p_what: 'vehicles' }),
    ]);
  const vehicle = ((vehicles ?? []) as FleetVehicleRow[]).find((v) => v.vehicle_id === vehicleId);
  if (!vehicle) notFound();
  const checklist = await loadChecklist(ctx, 'vehicle', vehicle.vehicle_id);
  // The profile picture / vehicle photos every vehicle must have (migration 0194).
  const { data: mediaPaths } = await ctx.supabase.rpc('fleet_media', {
    p_fleet: ctx.fleetId,
    p_kind: 'vehicle',
    p_subject: vehicle.vehicle_id,
  });
  const paths = ((mediaPaths ?? []) as string[]).filter(Boolean);
  const { data: signedPhotos } = paths.length
    ? await ctx.supabase.storage.from('vehicle-documents').createSignedUrls(paths, 600)
    : { data: [] };
  const photos = (signedPhotos ?? [])
    .map((p) => (p.error ? null : p.signedUrl))
    .filter((url): url is string => Boolean(url));
  const firstMissing = checklist.rows.find((r) => r.is_required && r.is_missing)?.document_type_id;
  const fleetDrivers = (drivers ?? []) as FleetDriver[];
  const back = fleetHref(`/fleet/vehicles/${vehicleId}`, ctx.query);
  const hidden = (
    <>
      <input name="fleet_id" type="hidden" value={ctx.fleetId} />
      <input name="vehicle_id" type="hidden" value={vehicle.vehicle_id} />
      <input name="back" type="hidden" value={back} />
    </>
  );

  return (
    <>
      <PageHeader
        title={vehicle.registration_number}
        description={[
          vehicle.vehicle_type,
          vehicle.make,
          vehicle.model,
          vehicle.year,
          vehicle.color,
        ]
          .filter(Boolean)
          .join(' · ')}
        actions={
          <Link className="btn" href={fleetHref('/fleet/vehicles', ctx.query)}>
            All vehicles
          </Link>
        }
      />
      <FleetTabs
        current="/fleet/vehicles"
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
                {vehicle.is_active ? (
                  <StatusBadge value={vehicle.verification_status} />
                ) : (
                  <StatusBadge value="disabled" label="Retired" />
                )}
                {vehicle.rejection_reason ? (
                  <div className="small">{vehicle.rejection_reason}</div>
                ) : null}
              </dd>
            </div>
            <div>
              <dt>Capacity</dt>
              <dd>
                {Number(vehicle.capacity_kg).toLocaleString('en')} kg
                {vehicle.capacity_m3 ? ` · ${vehicle.capacity_m3} m³` : ''}
              </dd>
            </div>
            <div>
              <dt>Added</dt>
              <dd>{formatDate(vehicle.created_at)}</dd>
            </div>
          </dl>
        </div>

        <div className="card card-pad">
          <h2 className="card-title">Driver</h2>
          {canManage && vehicle.is_active ? (
            <form
              action={assignVehicleAction}
              className="inline"
              style={{ gap: 8, marginTop: 10, flexWrap: 'wrap' }}
            >
              {hidden}
              <select
                className="input"
                defaultValue={vehicle.driver_id ?? ''}
                name="driver_id"
                style={{ maxWidth: 360 }}
              >
                <option value="">Nobody (unassign)</option>
                {fleetDrivers.map((d) => (
                  <option key={d.driver_id} value={d.driver_id}>
                    {d.full_name ?? d.phone}
                    {d.verification_status !== 'verified' ? ' (not verified yet)' : ''}
                    {d.vehicle_id && d.vehicle_id !== vehicle.vehicle_id
                      ? ` (drives ${d.vehicle_registration})`
                      : ''}
                  </option>
                ))}
              </select>
              <button className="btn btn-primary" type="submit">
                Save
              </button>
            </form>
          ) : (
            <p>{vehicle.driver_name ?? 'Not assigned'}</p>
          )}
          <p className="small muted" style={{ marginTop: 8 }}>
            A driver drives one vehicle at a time. Choosing a driver who already drives another
            vehicle moves them to this one.
          </p>
        </div>

        <div className="card card-pad">
          <h2 className="card-title">Photos</h2>
          <div style={{ marginTop: 10 }}>
            <PhotoManager
              canEdit={Boolean(canManage)}
              fleetId={ctx.fleetId}
              kind="vehicle"
              photos={photos}
              subjectId={vehicle.vehicle_id}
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
                <DocumentsTable ctx={ctx} kind="vehicle" subjectId={vehicle.vehicle_id} />
              </div>
            </details>
          </div>
          {canManage && vehicle.is_active ? (
            <>
              <h3 className="card-title" style={{ marginTop: 18, fontSize: 15 }}>
                Upload a document
              </h3>
              <DocumentUpload
                fleetId={ctx.fleetId}
                kind="vehicle"
                suggested={firstMissing}
                subjectId={vehicle.vehicle_id}
                types={(types ?? []) as DocumentType[]}
              />
            </>
          ) : null}
        </div>

        {canManage ? (
          <div className="card card-pad">
            <h2 className="card-title">
              {vehicle.is_active ? 'Retire this vehicle' : 'Return to service'}
            </h2>
            <form action={setVehicleActiveAction} className="form" style={{ marginTop: 10 }}>
              {hidden}
              <input name="active" type="hidden" value={vehicle.is_active ? 'false' : 'true'} />
              {vehicle.is_active ? (
                <>
                  <label className="field">
                    Reason
                    <input
                      className="input"
                      minLength={3}
                      name="reason"
                      placeholder="Sold, written off, off the road…"
                      required
                    />
                  </label>
                  <div>
                    <ConfirmSubmit
                      message={`Retire ${vehicle.registration_number}? It stops taking jobs and its driver is unassigned.`}
                    >
                      Retire vehicle
                    </ConfirmSubmit>
                  </div>
                </>
              ) : (
                <div>
                  <button className="btn btn-primary" type="submit">
                    Return to service
                  </button>
                </div>
              )}
            </form>
          </div>
        ) : null}
      </div>
    </>
  );
}
