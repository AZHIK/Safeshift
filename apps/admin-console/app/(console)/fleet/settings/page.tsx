import { PageHeader } from '@/components/page-header';
import { friendlyError } from '@/lib/errors';
import { fleetContext, fleetHref } from '@/lib/fleet';
import { formatDate } from '@/lib/format';

import { updateFleetProfileAction } from '../actions';
import { FleetTabs } from '../fleet-tabs';

export const dynamic = 'force-dynamic';

type Profile = {
  name: string;
  trading_name: string | null;
  registration_number: string | null;
  tax_id: string | null;
  contact_email: string | null;
  contact_phone: string | null;
  payout_phone: string | null;
  payout_provider_id: string | null;
  primary_city_id: string | null;
  commission_rate_override: number | null;
  verified_at: string | null;
  is_active: boolean;
  providers: { id: string; name: string }[];
  cities: { id: string; name: string }[];
};

export default async function FleetSettingsPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const ctx = await fleetContext(await searchParams);
  const [{ data, error }, { data: perms }] = await Promise.all([
    ctx.supabase.rpc('fleet_profile', { p_fleet: ctx.fleetId }),
    ctx.supabase.rpc('fleet_can_manage', { p_fleet: ctx.fleetId, p_what: 'profile' }),
  ]);
  const profile = data as Profile | null;
  const back = fleetHref('/fleet/settings', ctx.query);
  const editable = Boolean(perms);

  return (
    <>
      <PageHeader
        title="Fleet details"
        description="Your fleet’s business details, contacts, and the account your earnings are paid to."
      />
      <FleetTabs
        current="/fleet/settings"
        fleetId={ctx.fleetId}
        owned={ctx.owned}
        query={ctx.query}
      />
      {error || !profile ? (
        <div className="notice notice-error">
          {friendlyError(error?.message ?? 'Fleet not found.')}
        </div>
      ) : (
        <div className="section-stack">
          <div className="card card-pad">
            <dl className="detail-grid">
              <div>
                <dt>Fleet name</dt>
                <dd>{profile.name}</dd>
              </div>
              <div>
                <dt>Registration number</dt>
                <dd className="mono">{profile.registration_number ?? '—'}</dd>
              </div>
              <div>
                <dt>Verified</dt>
                <dd>{profile.verified_at ? formatDate(profile.verified_at) : 'Not yet'}</dd>
              </div>
              <div>
                <dt>SafeShift commission</dt>
                <dd>
                  {profile.commission_rate_override != null
                    ? `${profile.commission_rate_override}%`
                    : 'Standard rate'}
                </dd>
              </div>
            </dl>
            <p className="small muted" style={{ marginTop: 10 }}>
              To change the fleet’s name or commission, contact SafeShift support.
            </p>
          </div>

          <form action={updateFleetProfileAction} className="card card-pad form">
            <input name="fleet_id" type="hidden" value={ctx.fleetId} />
            <input name="back" type="hidden" value={back} />
            <h2 className="card-title">Business and contacts</h2>
            <div className="form-grid">
              <label className="field">
                Trading name
                <input
                  className="input"
                  defaultValue={profile.trading_name ?? ''}
                  disabled={!editable}
                  name="trading_name"
                />
              </label>
              <label className="field">
                Tax ID (TIN)
                <input
                  className="input"
                  defaultValue={profile.tax_id ?? ''}
                  disabled={!editable}
                  name="tax_id"
                />
              </label>
              <label className="field">
                Contact email
                <input
                  className="input"
                  defaultValue={profile.contact_email ?? ''}
                  disabled={!editable}
                  name="contact_email"
                  type="email"
                />
              </label>
              <label className="field">
                Contact phone
                <input
                  className="input"
                  defaultValue={profile.contact_phone ?? ''}
                  disabled={!editable}
                  inputMode="tel"
                  name="contact_phone"
                  placeholder="+255712345678"
                />
              </label>
              <label className="field">
                Main city
                <select
                  className="input"
                  defaultValue={profile.primary_city_id ?? ''}
                  disabled={!editable}
                  name="primary_city_id"
                >
                  {profile.cities.map((c) => (
                    <option key={c.id} value={c.id}>
                      {c.name}
                    </option>
                  ))}
                </select>
              </label>
            </div>

            <h2 className="card-title" style={{ marginTop: 8 }}>
              Payout account
            </h2>
            <p className="small muted" style={{ margin: 0 }}>
              Your drivers’ earnings on fleet jobs are sent to this mobile-money number. If it is
              empty, they go to the fleet owner’s phone number. Every change is recorded.
            </p>
            <div className="form-grid">
              <label className="field">
                Mobile-money number
                <input
                  className="input"
                  defaultValue={profile.payout_phone ?? ''}
                  disabled={!editable}
                  inputMode="tel"
                  name="payout_phone"
                  placeholder="+255712345678"
                />
              </label>
              <label className="field">
                Provider
                <select
                  className="input"
                  defaultValue={profile.payout_provider_id ?? ''}
                  disabled={!editable}
                  name="payout_provider_id"
                >
                  <option value="">SafeShift’s default</option>
                  {profile.providers.map((p) => (
                    <option key={p.id} value={p.id}>
                      {p.name}
                    </option>
                  ))}
                </select>
              </label>
            </div>
            {editable ? (
              <div>
                <button className="btn btn-primary" type="submit">
                  Save details
                </button>
              </div>
            ) : null}
          </form>
        </div>
      )}
    </>
  );
}
