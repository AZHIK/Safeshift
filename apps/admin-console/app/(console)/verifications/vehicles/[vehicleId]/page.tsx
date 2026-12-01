import Link from 'next/link';
import { notFound } from 'next/navigation';

import { approveVerificationAction, rejectVerificationAction } from '@/app/actions/admin';
import { Notice } from '@/components/notice';
import { PageHeader } from '@/components/page-header';
import { StatusBadge } from '@/components/status-badge';
import { friendlyError } from '@/lib/errors';
import { formatDate, titleize } from '@/lib/format';
import { requireArea } from '@/lib/guard';
import { createClient } from '@/lib/supabase/server';

export const dynamic = 'force-dynamic';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const PREVIEW_SECONDS = 600;

type ReviewDocument = {
  id: string;
  document_code: string;
  document_name: string;
  document_number: string | null;
  issuer: string | null;
  issued_at: string | null;
  expires_at: string | null;
  file_path: string;
  file_mime_type: string | null;
  verification_status: string;
  rejection_reason: string | null;
  is_current: boolean;
  created_at: string;
};

type Review = {
  vehicle: {
    id: string;
    registration_number: string;
    vehicle_type_name: string | null;
    make: string | null;
    model: string | null;
    year: number | null;
    color: string | null;
    capacity_kg: number | null;
    capacity_m3: number | null;
    photo_urls: string[] | null;
    country_name: string | null;
    home_city_name: string | null;
    owner_type: string;
    verification_status: string;
    rejection_reason: string | null;
    verified_at: string | null;
    is_active: boolean;
    created_at: string;
  };
  owner: {
    type: string;
    fleet_id: string | null;
    fleet_name: string | null;
    profile_id: string | null;
    person_name: string | null;
    business_name: string | null;
  };
  assigned_driver: { id: string; name: string | null } | null;
  documents: ReviewDocument[];
  missing_documents: string[];
  requests: {
    id: string;
    request_type: string;
    status: string;
    priority: string;
    submitted_at: string;
    decision_notes: string | null;
    decided_at: string | null;
  }[];
  permissions: { can_review_vehicle: boolean };
};

function Detail({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div>
      <dt>{label}</dt>
      <dd>{children}</dd>
    </div>
  );
}

/** A vehicle's papers and its verification decision. */
export default async function VehicleReviewPage({
  params,
  searchParams,
}: {
  params: Promise<{ vehicleId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireArea('verifications');
  const [{ vehicleId }, query] = await Promise.all([params, searchParams]);
  if (!UUID.test(vehicleId)) notFound();
  const supabase = await createClient();
  const { data, error } = await supabase.rpc('admin_vehicle_review', { p_vehicle_id: vehicleId });
  if (error?.code === 'P0002') notFound();
  const review = data as Review | null;

  if (error || !review) {
    return (
      <>
        <PageHeader title="Vehicle check" />
        <div className="notice notice-error">
          {friendlyError(error?.message ?? 'The vehicle could not be loaded.')}
        </div>
      </>
    );
  }

  const { vehicle, owner } = review;
  const paths = review.documents.map((d) => d.file_path);
  const { data: signed } = paths.length
    ? await supabase.storage.from('vehicle-documents').createSignedUrls(paths, PREVIEW_SECONDS)
    : { data: [] };
  // Vehicle photos (migration 0194): stored paths in vehicle-documents, or full URLs.
  const photoPaths = (vehicle.photo_urls ?? []).filter((p) => !/^https?:\/\//i.test(p));
  const { data: signedPhotos } = photoPaths.length
    ? await supabase.storage.from('vehicle-documents').createSignedUrls(photoPaths, PREVIEW_SECONDS)
    : { data: [] };
  const photoUrls = [
    ...(vehicle.photo_urls ?? []).filter((p) => /^https?:\/\//i.test(p)),
    ...(signedPhotos ?? [])
      .map((p) => (p.error ? null : p.signedUrl))
      .filter((u): u is string => Boolean(u)),
  ];
  const urls = new Map((signed ?? []).filter((s) => !s.error).map((s) => [s.path, s.signedUrl]));
  const openRequests = review.requests.filter((r) => ['pending', 'in_review'].includes(r.status));
  const current = review.documents.filter((d) => d.is_current);
  const replaced = review.documents.filter((d) => !d.is_current);
  const returnTo = `/verifications/vehicles/${vehicle.id}`;
  const today = new Date().toISOString().slice(0, 10);

  const ownerText =
    owner.type === 'fleet' ? (
      <>
        Fleet: {owner.fleet_name ?? 'Fleet'}{' '}
        {owner.fleet_id ? <Link href={`/fleet?fleet=${owner.fleet_id}`}>(open fleet)</Link> : null}
      </>
    ) : owner.type === 'individual' ? (
      owner.profile_id ? (
        <Link href={`/drivers/${owner.profile_id}`}>{owner.person_name ?? 'Driver'}</Link>
      ) : (
        (owner.person_name ?? '—')
      )
    ) : owner.type === 'business' ? (
      `Business: ${owner.business_name ?? '—'}`
    ) : (
      'SafeShift'
    );

  const documentCard = (doc: ReviewDocument) => {
    const url = urls.get(doc.file_path);
    const image =
      (doc.file_mime_type ?? '').startsWith('image/') ||
      /\.(png|jpe?g|webp|gif|heic)$/i.test(doc.file_path);
    const expired = Boolean(doc.expires_at && doc.expires_at < today);
    return (
      <div className="driver-doc" key={doc.id}>
        <div className="driver-doc-preview">
          {url && image ? (
            <a href={url} rel="noreferrer" target="_blank">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img alt={doc.document_name} src={url} />
            </a>
          ) : (
            <span className="small muted">{url ? 'PDF document' : 'Preview unavailable'}</span>
          )}
        </div>
        <div className="driver-doc-body">
          <strong>{doc.document_name ?? titleize(doc.document_code)}</strong>
          {doc.document_number ? (
            <span className="small muted">No. {doc.document_number}</span>
          ) : null}
          {doc.issuer ? <span className="small muted">Issued by {doc.issuer}</span> : null}
          <span
            className="small"
            style={expired ? { color: 'var(--red)' } : { color: 'var(--muted)' }}
          >
            {doc.expires_at
              ? `Expires ${formatDate(doc.expires_at)}${expired ? ' (expired)' : ''}`
              : 'No expiry recorded'}
          </span>
          <StatusBadge value={doc.verification_status} />
          {doc.rejection_reason ? (
            <span className="small" style={{ color: 'var(--red)' }}>
              {doc.rejection_reason}
            </span>
          ) : null}
          {url ? (
            <a className="small" href={url} rel="noreferrer" target="_blank">
              Open file
            </a>
          ) : (
            <span className="small muted">You do not have access to this file.</span>
          )}
        </div>
      </div>
    );
  };

  return (
    <>
      <PageHeader
        title={`Vehicle ${vehicle.registration_number}`}
        description={[
          vehicle.vehicle_type_name,
          vehicle.make,
          vehicle.model,
          vehicle.year,
          vehicle.color,
        ]
          .filter(Boolean)
          .join(' · ')}
        actions={
          <Link className="btn" href="/verifications">
            Document checks
          </Link>
        }
      />
      <Notice searchParams={query} />
      <div className="split">
        <div className="section-stack">
          <div className="card card-pad">
            <div className="inline" style={{ justifyContent: 'space-between', width: '100%' }}>
              <h2 className="card-title">Vehicle</h2>
              <StatusBadge value={vehicle.is_active ? vehicle.verification_status : 'disabled'} />
            </div>
            <dl className="detail-grid" style={{ marginTop: 10 }}>
              <Detail label="Owner">{ownerText}</Detail>
              <Detail label="Driver">
                {review.assigned_driver ? (
                  <Link href={`/drivers/${review.assigned_driver.id}`}>
                    {review.assigned_driver.name ?? 'Driver'}
                  </Link>
                ) : (
                  'Not assigned'
                )}
              </Detail>
              <Detail label="Capacity">
                {vehicle.capacity_kg
                  ? `${Number(vehicle.capacity_kg).toLocaleString('en')} kg`
                  : '—'}
                {vehicle.capacity_m3 ? ` · ${vehicle.capacity_m3} m³` : ''}
              </Detail>
              <Detail label="Based in">
                {[vehicle.home_city_name, vehicle.country_name].filter(Boolean).join(', ') || '—'}
              </Detail>
              <Detail label="Added">{formatDate(vehicle.created_at)}</Detail>
              <Detail label="Verified">
                {vehicle.verified_at ? formatDate(vehicle.verified_at) : 'Not yet'}
              </Detail>
            </dl>
            {vehicle.rejection_reason ? (
              <p className="small" style={{ color: 'var(--red)', marginTop: 10 }}>
                Last rejection: {vehicle.rejection_reason}
              </p>
            ) : null}
          </div>

          <div className="card card-pad">
            <h2 className="card-title">Photos</h2>
            {photoUrls.length === 0 ? (
              <div className="notice notice-error" style={{ marginTop: 10 }}>
                No photo of the vehicle. It cannot be approved until one is added.
              </div>
            ) : (
              <div className="photo-strip" style={{ marginTop: 10 }}>
                {photoUrls.map((url, index) => (
                  <a href={url} key={url} rel="noreferrer" target="_blank">
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img alt={`Vehicle photo ${index + 1}`} className="photo-thumb" src={url} />
                  </a>
                ))}
              </div>
            )}
          </div>

          <div className="card card-pad" id="documents">
            <h2 className="card-title">Vehicle documents</h2>
            <p className="card-sub">Files are private; the links expire after ten minutes.</p>
            {review.missing_documents.length ? (
              <div className="notice notice-error" style={{ marginTop: 10 }}>
                Missing or expired required documents: {review.missing_documents.join(', ')}. The
                vehicle cannot be approved until they are uploaded.
              </div>
            ) : null}
            {!review.permissions.can_review_vehicle ? (
              <div className="table-empty">
                Your role can view the vehicle but not its documents.
              </div>
            ) : current.length === 0 ? (
              <div className="table-empty">No vehicle documents uploaded.</div>
            ) : (
              <div className="driver-doc-grid" style={{ marginTop: 10 }}>
                {current.map(documentCard)}
              </div>
            )}
            {replaced.length ? (
              <details style={{ marginTop: 12 }}>
                <summary className="small" style={{ cursor: 'pointer' }}>
                  Replaced documents ({replaced.length})
                </summary>
                <div className="driver-doc-grid" style={{ marginTop: 8 }}>
                  {replaced.map(documentCard)}
                </div>
              </details>
            ) : null}
          </div>
        </div>

        <div className="section-stack">
          <div className="card card-pad">
            <h2 className="card-title">Verification decision</h2>
            <p className="card-sub">
              Approving lets the vehicle take jobs. Rejecting needs a reason, which the owner sees.
            </p>
            {openRequests.length === 0 ? (
              <div className="table-empty">No open verification request for this vehicle.</div>
            ) : (
              <div className="section-stack" style={{ marginTop: 12, gap: 14 }}>
                {openRequests.map((request) => (
                  <div className="driver-decision" key={request.id}>
                    <div
                      className="inline"
                      style={{ justifyContent: 'space-between', width: '100%' }}
                    >
                      <strong>{titleize(request.request_type)}</strong>
                      <StatusBadge value={request.status} />
                    </div>
                    <div className="small muted">Submitted {formatDate(request.submitted_at)}</div>
                    {!review.permissions.can_review_vehicle ? (
                      <p className="small muted">Your role cannot decide this request.</p>
                    ) : (
                      <>
                        <form
                          action={approveVerificationAction}
                          className="form"
                          style={{ gap: 5, marginTop: 8 }}
                        >
                          <input name="request_id" type="hidden" value={request.id} />
                          <input name="return_to" type="hidden" value={returnTo} />
                          <input
                            aria-label="Note for staff (optional)"
                            className="input"
                            name="notes"
                            placeholder="Note for staff (optional)"
                          />
                          <button
                            className="btn btn-primary btn-sm"
                            disabled={review.missing_documents.length > 0}
                            type="submit"
                          >
                            Approve vehicle
                          </button>
                        </form>
                        <form
                          action={rejectVerificationAction}
                          className="form"
                          style={{ gap: 5, marginTop: 6 }}
                        >
                          <input name="request_id" type="hidden" value={request.id} />
                          <input name="return_to" type="hidden" value={returnTo} />
                          <label className="field small" htmlFor={`reason-${request.id}`}>
                            Why are you rejecting it? The owner will see your answer.
                          </label>
                          <textarea
                            className="input"
                            id={`reason-${request.id}`}
                            minLength={3}
                            name="reason"
                            required
                            rows={2}
                          />
                          <button className="btn btn-danger btn-sm" type="submit">
                            Reject vehicle
                          </button>
                        </form>
                      </>
                    )}
                  </div>
                ))}
              </div>
            )}
          </div>

          {review.requests.some((r) => !['pending', 'in_review'].includes(r.status)) ? (
            <div className="card card-pad">
              <h2 className="card-title">Earlier decisions</h2>
              <ul className="small" style={{ margin: '8px 0 0', paddingLeft: 18 }}>
                {review.requests
                  .filter((r) => !['pending', 'in_review'].includes(r.status))
                  .map((r) => (
                    <li key={r.id}>
                      {titleize(r.status)} {formatDate(r.decided_at)}
                      {r.decision_notes ? ` — ${r.decision_notes}` : ''}
                    </li>
                  ))}
              </ul>
            </div>
          ) : null}
        </div>
      </div>
    </>
  );
}
