'use client';

import { useRouter } from 'next/navigation';
import { useActionState, useState } from 'react';

import { ModalFrame } from '@/components/modal';
import { QuickAddButton } from '@/components/quick-create';

import { addFleetAction, type AddFleetState, type FleetField } from './add-fleet';

type City = { id: string; name: string };

function FieldError({ state, field }: { state: AddFleetState; field: FleetField }) {
  if (state.status !== 'error' || state.field !== field) return null;
  return (
    <span className="field-error" id={`fleet-${field}-error`} role="alert">
      {state.error}
    </span>
  );
}

function AddFleetForm({
  cities,
  initial,
  onDone,
}: {
  cities: City[];
  initial: AddFleetState;
  onDone: () => void;
}) {
  const [state, action, pending] = useActionState<AddFleetState, FormData>(addFleetAction, initial);
  const [copied, setCopied] = useState(false);
  const invalid = (field: FleetField) =>
    state.status === 'error' && state.field === field
      ? { 'aria-invalid': true as const, 'aria-describedby': `fleet-${field}-error` }
      : {};

  if (state.status === 'created') {
    return (
      <div className="section-stack" style={{ gap: 12 }}>
        <div className="notice notice-ok" role="status">
          {state.fleetName} is registered. {state.ownerName} can now sign in as its owner.
        </div>
        {state.registrationNumber ? (
          <div>
            <div className="small muted">Registration number</div>
            <div className="mono">{state.registrationNumber}</div>
          </div>
        ) : null}
        <div>
          <div className="small muted">Owner’s email</div>
          <div className="mono">{state.ownerEmail}</div>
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
          Give this password to {state.ownerName} yourself, in person or by phone. It works once: at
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
      <h3 className="card-title">Fleet</h3>
      <p className="small muted" style={{ margin: 0 }}>
        The registration number is given automatically when the fleet is registered.
      </p>
      <div className="form-grid">
        <label className="field" htmlFor="fleet-fleet_name">
          Fleet name
          <input
            className="input"
            id="fleet-fleet_name"
            name="fleet_name"
            required
            {...invalid('fleet_name')}
          />
          <FieldError field="fleet_name" state={state} />
        </label>
        <label className="field" htmlFor="fleet-city_id">
          Primary city
          <span className="select-with-add">
            <select
              className="input"
              defaultValue=""
              id="fleet-city_id"
              name="city_id"
              required
              {...invalid('city_id')}
            >
              <option disabled value="">
                Choose a city
              </option>
              {cities.map((city) => (
                <option key={city.id} value={city.id}>
                  {city.name}
                </option>
              ))}
            </select>
            <QuickAddButton selectId="fleet-city_id" table="cities" />
          </span>
          <FieldError field="city_id" state={state} />
        </label>
      </div>
      <h3 className="card-title">Owner</h3>
      <p className="small muted" style={{ margin: 0 }}>
        A new sign-in account is created for the owner. They manage their fleet in this console.
      </p>
      <div className="form-grid">
        <label className="field" htmlFor="fleet-owner_full_name">
          Full name
          <input
            autoComplete="off"
            className="input"
            id="fleet-owner_full_name"
            name="owner_full_name"
            required
            {...invalid('owner_full_name')}
          />
          <FieldError field="owner_full_name" state={state} />
        </label>
        <label className="field" htmlFor="fleet-owner_email">
          Email
          <input
            autoComplete="off"
            className="input"
            id="fleet-owner_email"
            name="owner_email"
            required
            type="email"
            {...invalid('owner_email')}
          />
          <FieldError field="owner_email" state={state} />
        </label>
        <label className="field" htmlFor="fleet-owner_phone">
          Phone (optional)
          <input
            autoComplete="off"
            className="input"
            id="fleet-owner_phone"
            inputMode="tel"
            name="owner_phone"
            placeholder="+255712345678"
            {...invalid('owner_phone')}
          />
          <FieldError field="owner_phone" state={state} />
        </label>
      </div>
      <p className="small muted">
        The console creates a temporary password and shows it to you once. The owner chooses their
        own password at their first sign-in.
      </p>
      <div>
        <button className="btn btn-primary" disabled={pending} type="submit">
          {pending ? 'Registering…' : 'Register fleet'}
        </button>
      </div>
    </form>
  );
}

/** "Add fleet": registers the fleet and creates its owner's account, in one dialog. */
export function AddFleetDialog({
  cities,
  newForm,
}: {
  cities: City[];
  newForm: () => Promise<AddFleetState>;
}) {
  const router = useRouter();
  const [form, setForm] = useState<{ round: number; initial: AddFleetState } | null>(null);
  const [opening, setOpening] = useState(false);

  const close = () => {
    setForm(null);
    router.refresh();
  };

  return (
    <>
      <button
        className="btn btn-primary"
        disabled={opening}
        onClick={async () => {
          setOpening(true);
          try {
            // A new fleet id (and empty form) every time the dialog opens.
            setForm({ round: Date.now(), initial: await newForm() });
          } finally {
            setOpening(false);
          }
        }}
        type="button"
      >
        Add fleet
      </button>
      {form ? (
        <ModalFrame
          description="Registers the fleet and creates its owner’s sign-in account."
          onClose={close}
          title="Add a fleet"
          wide
        >
          <AddFleetForm cities={cities} initial={form.initial} key={form.round} onDone={close} />
        </ModalFrame>
      ) : null}
    </>
  );
}
