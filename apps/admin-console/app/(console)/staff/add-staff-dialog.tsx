'use client';

import { useRouter } from 'next/navigation';
import { useActionState, useState } from 'react';

import { ModalFrame } from '@/components/modal';
import { QuickAddButton } from '@/components/quick-create';

import { addStaffAction, type AddStaffState, type StaffField } from './actions';

type Option = { id: string; name: string };
type City = Option & { country_id: string };

function FieldError({ state, field }: { state: AddStaffState; field: StaffField }) {
  if (state.status !== 'error' || state.field !== field) return null;
  return (
    <span className="field-error" id={`staff-${field}-error`} role="alert">
      {state.error}
    </span>
  );
}

/** The form, then the one-time temporary password once the account exists. */
function AddStaffForm({
  roles,
  countries: loadedCountries,
  cities: loadedCities,
  onDone,
}: {
  roles: { value: string; label: string }[];
  countries: Option[];
  cities: City[];
  onDone: () => void;
}) {
  // Countries and cities added from this form with the "+" buttons.
  const [addedCountries, setAddedCountries] = useState<Option[]>([]);
  const [addedCities, setAddedCities] = useState<City[]>([]);
  const countries = [
    ...loadedCountries,
    ...addedCountries.filter((a) => !loadedCountries.some((c) => c.id === a.id)),
  ];
  const cities = [
    ...loadedCities,
    ...addedCities.filter((a) => !loadedCities.some((c) => c.id === a.id)),
  ];
  const [state, action, pending] = useActionState<AddStaffState, FormData>(addStaffAction, {
    status: 'idle',
  });
  const [countryId, setCountryId] = useState('');
  const [copied, setCopied] = useState(false);
  const invalid = (field: StaffField) =>
    state.status === 'error' && state.field === field
      ? { 'aria-invalid': true as const, 'aria-describedby': `staff-${field}-error` }
      : {};

  if (state.status === 'created') {
    return (
      <div className="section-stack" style={{ gap: 12 }}>
        <div className="notice notice-ok" role="status">
          {state.fullName} can now sign in as a {state.roleLabel}.
        </div>
        <div>
          <div className="small muted">Email</div>
          <div className="mono">{state.email}</div>
        </div>
        <div>
          <div className="small muted">Temporary password</div>
          <div className="inline" style={{ gap: 8 }}>
            <code className="temp-password">{state.temporaryPassword}</code>
            <button
              className="btn btn-sm"
              onClick={async () => {
                try {
                  await navigator.clipboard.writeText(state.temporaryPassword);
                  setCopied(true);
                } catch {
                  setCopied(false);
                }
              }}
              type="button"
            >
              {copied ? 'Copied' : 'Copy'}
            </button>
          </div>
        </div>
        <p className="small">
          Give this password to {state.fullName} yourself, in person or by phone. It works once: at
          their first sign-in they set up a second sign-in step and then choose their own password.{' '}
          <strong>You will not see it again after closing this window.</strong>
        </p>
        <div>
          <button className="btn btn-primary" onClick={onDone} type="button">
            Done
          </button>
        </div>
      </div>
    );
  }

  return (
    <form action={action} className="form">
      {state.status === 'error' && !state.field ? (
        <div className="notice notice-error" role="alert">
          {state.error}
        </div>
      ) : null}
      <div className="form-grid">
        <label className="field" htmlFor="staff-full_name">
          Full name
          <input
            autoComplete="off"
            className="input"
            id="staff-full_name"
            name="full_name"
            required
            {...invalid('full_name')}
          />
          <FieldError field="full_name" state={state} />
        </label>
        <label className="field" htmlFor="staff-email">
          Work email
          <input
            autoComplete="off"
            className="input"
            id="staff-email"
            name="email"
            required
            type="email"
            {...invalid('email')}
          />
          <span className="small muted">They sign in with this.</span>
          <FieldError field="email" state={state} />
        </label>
        <label className="field" htmlFor="staff-phone">
          Phone (optional)
          <input
            className="input"
            id="staff-phone"
            inputMode="tel"
            name="phone"
            placeholder="+255712345678"
            {...invalid('phone')}
          />
          <FieldError field="phone" state={state} />
        </label>
        <label className="field" htmlFor="staff-role_name">
          Role
          <select
            className="input"
            defaultValue=""
            id="staff-role_name"
            name="role_name"
            required
            {...invalid('role_name')}
          >
            <option disabled value="">
              Choose a role
            </option>
            {roles.map((role) => (
              <option key={role.value} value={role.value}>
                {role.label}
              </option>
            ))}
          </select>
          <span className="small muted">The role decides which pages and actions they get.</span>
          <FieldError field="role_name" state={state} />
        </label>
        <label className="field" htmlFor="staff-country_id">
          Country
          <span className="select-with-add">
            <select
              className="input"
              id="staff-country_id"
              name="country_id"
              onChange={(event) => setCountryId(event.target.value)}
              value={countryId}
              {...invalid('country_id')}
            >
              <option value="">All countries</option>
              {countries.map((country) => (
                <option key={country.id} value={country.id}>
                  {country.name}
                </option>
              ))}
            </select>
            <QuickAddButton
              table="countries"
              onCreated={(o) => {
                setAddedCountries((list) => [...list, { id: o.value, name: o.label }]);
                setCountryId(o.value);
              }}
            />
          </span>
          <FieldError field="country_id" state={state} />
        </label>
        <label className="field" htmlFor="staff-city_id">
          City
          <span className="select-with-add">
            <select
              className="input"
              disabled={!countryId}
              id="staff-city_id"
              key={countryId}
              name="city_id"
              {...invalid('city_id')}
            >
              <option value="">
                {countryId ? 'All cities in this country' : 'Choose a country first'}
              </option>
              {cities
                .filter((city) => city.country_id === countryId)
                .map((city) => (
                  <option key={city.id} value={city.id}>
                    {city.name}
                  </option>
                ))}
            </select>
            {countryId ? (
              <QuickAddButton
                table="cities"
                onCreated={(o) => {
                  // Added in the country chosen above; shown and selected there.
                  setAddedCities((list) => [
                    ...list,
                    { id: o.value, name: o.label, country_id: countryId },
                  ]);
                  requestAnimationFrame(() => {
                    const select = document.getElementById(
                      'staff-city_id',
                    ) as HTMLSelectElement | null;
                    if (select) select.value = o.value;
                  });
                }}
              />
            ) : null}
          </span>
          <FieldError field="city_id" state={state} />
        </label>
        <label className="field" htmlFor="staff-expires_at">
          Access ends (optional)
          <input
            className="input"
            id="staff-expires_at"
            name="expires_at"
            type="date"
            {...invalid('expires_at')}
          />
          <span className="small muted">For temporary staff. Leave empty for no end date.</span>
          <FieldError field="expires_at" state={state} />
        </label>
      </div>
      <p className="small muted">
        The console creates a temporary password and shows it to you once. The person chooses their
        own password at their first sign-in.
      </p>
      <div>
        <button className="btn btn-primary" disabled={pending} type="submit">
          {pending ? 'Adding…' : 'Add staff member'}
        </button>
      </div>
    </form>
  );
}

/** "Add staff member": a sign-in account, a staff profile and a role, in one dialog. */
export function AddStaffDialog(props: {
  roles: { value: string; label: string }[];
  countries: Option[];
  cities: City[];
}) {
  const router = useRouter();
  const [open, setOpen] = useState(false);
  // A new form (and empty state) every time the dialog opens.
  const [round, setRound] = useState(0);

  const close = () => {
    setOpen(false);
    router.refresh();
  };

  return (
    <>
      <button
        className="btn btn-primary"
        onClick={() => {
          setRound((n) => n + 1);
          setOpen(true);
        }}
        type="button"
      >
        Add staff member
      </button>
      {open ? (
        <ModalFrame
          description="Creates their sign-in account and gives them a role."
          onClose={close}
          title="Add a staff member"
          wide
        >
          <AddStaffForm key={round} onDone={close} {...props} />
        </ModalFrame>
      ) : null}
    </>
  );
}
