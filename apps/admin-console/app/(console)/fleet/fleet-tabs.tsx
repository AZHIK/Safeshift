import Link from 'next/link';

import { fleetHref, type OwnedFleet } from '@/lib/fleet';

const TABS = [
  { path: '/fleet', label: 'Overview' },
  { path: '/fleet/drivers', label: 'Drivers' },
  { path: '/fleet/vehicles', label: 'Vehicles' },
  { path: '/fleet/jobs', label: 'Jobs' },
  { path: '/fleet/earnings', label: 'Earnings' },
  { path: '/fleet/wallet', label: 'Wallet' },
  { path: '/fleet/settings', label: 'Fleet details' },
];

/** The fleet's sections, and a fleet switch for an owner of several fleets. */
export function FleetTabs({
  current,
  query,
  owned,
  fleetId,
}: {
  current: string;
  query: string;
  owned: OwnedFleet[];
  fleetId: string;
}) {
  return (
    <div className="fleet-tabs-row">
      <nav aria-label="Fleet sections" className="fleet-tabs">
        {TABS.map((tab) => {
          const active =
            tab.path === '/fleet' ? current === '/fleet' : current.startsWith(tab.path);
          return (
            <Link
              aria-current={active ? 'page' : undefined}
              className={`fleet-tab${active ? ' fleet-tab-active' : ''}`}
              href={fleetHref(tab.path, query)}
              key={tab.path}
            >
              {tab.label}
            </Link>
          );
        })}
      </nav>
      {owned.length > 1 ? (
        <form className="inline" method="get" style={{ gap: 6 }}>
          <label className="sr-only" htmlFor="fleet-switch">
            Fleet
          </label>
          <select className="input" defaultValue={fleetId} id="fleet-switch" name="fleet">
            {owned.map((fleet) => (
              <option key={fleet.id} value={fleet.id}>
                {fleet.name}
              </option>
            ))}
          </select>
          <button className="btn btn-sm" type="submit">
            Switch
          </button>
        </form>
      ) : null}
    </div>
  );
}
