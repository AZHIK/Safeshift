'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { ModalFrame } from '@/components/modal';

import {
  checkPhotos,
  chosenFiles,
  MAX_VEHICLE_PHOTOS,
  PHOTO_ACCEPT,
  uploadVehiclePhotos,
} from '../photos';
import { addVehicleAction, type VehicleField } from '../actions';
import {
  collectDocuments,
  DocumentFieldset,
  type Requirement,
  uploadDocuments,
} from '../document-fields';

type Option = { id: string; name: string };
type Model = Option & { make_id: string };

type Outcome =
  | { status: 'idle' }
  | { status: 'error'; error: string; field?: VehicleField; problems?: string[] }
  | { status: 'created'; vehicleId: string; registration: string; problems: string[] };

function FieldError({ state, field }: { state: Outcome; field: VehicleField }) {
  if (state.status !== 'error' || state.field !== field) return null;
  return (
    <span className="field-error" id={`vehicle-${field}-error`} role="alert">
      {state.error}
    </span>
  );
}

/**
 * The same details and documents the driver app asks for a driver's own
 * vehicle: type, plate, capacity, and every document the catalogue lists
 * (registration, insurance with its company, and the rest).
 */
function AddVehicleForm({
  fleetId,
  types,
  makes,
  models,
  cities,
  requirements,
  vehicleHref,
  onDone,
}: {
  fleetId: string;
  types: Option[];
  makes: Option[];
  models: Model[];
  cities: Option[];
  requirements: Requirement[];
  vehicleHref: (id: string) => string;
  onDone: () => void;
}) {
  const [state, setState] = useState<Outcome>({ status: 'idle' });
  const [pending, setPending] = useState(false);
  const [step, setStep] = useState('');
  const [makeId, setMakeId] = useState('');
  const invalid = (field: VehicleField) =>
    state.status === 'error' && state.field === field
      ? { 'aria-invalid': true as const, 'aria-describedby': `vehicle-${field}-error` }
      : {};

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (pending) return;
    const data = new FormData(event.currentTarget);
    const photos = chosenFiles(data, 'vehicle_photos').slice(0, MAX_VEHICLE_PHOTOS);
    const { entries, errors: documentErrors } = collectDocuments(data, requirements);
    const errors = [...checkPhotos(photos, 'Vehicle photos', true), ...documentErrors];
    if (errors.length) {
      setState({
        status: 'error',
        error: 'Some details are missing or not complete.',
        problems: errors,
      });
      return;
    }
    setPending(true);
    try {
      setStep('Adding the vehicle…');
      const created = await addVehicleAction({ status: 'idle' }, data);
      if (created.status !== 'created') {
        setState(
          created.status === 'error'
            ? created
            : { status: 'error', error: 'The vehicle could not be added.' },
        );
        return;
      }
      setStep('Uploading documents…');
      const problems = await uploadDocuments(fleetId, 'vehicle', created.vehicleId, entries);
      const photoProblem = await uploadVehiclePhotos(fleetId, created.vehicleId, photos);
      if (photoProblem) problems.unshift(photoProblem);
      setState({
        status: 'created',
        vehicleId: created.vehicleId,
        registration: created.registration,
        problems,
      });
    } finally {
      setPending(false);
      setStep('');
    }
  }

  if (state.status === 'created') {
    return (
      <div className="section-stack" style={{ gap: 12 }}>
        <div
          className={`notice ${state.problems.length ? 'notice-error' : 'notice-ok'}`}
          role="status"
        >
          {state.registration} is in your fleet
          {state.problems.length
            ? ', but some documents did not go in:'
            : ' and its documents are with SafeShift for checking.'}
        </div>
        {state.problems.length ? (
          <ul className="small" style={{ margin: 0 }}>
            {state.problems.map((p) => (
              <li key={p}>{p}</li>
            ))}
          </ul>
        ) : null}
        <p className="small">
          It can take jobs once SafeShift has verified it and you have assigned a verified driver.
        </p>
        <div className="inline" style={{ gap: 8 }}>
          <Link className="btn btn-primary" href={vehicleHref(state.vehicleId)}>
            {state.problems.length ? 'Finish the documents' : 'Open vehicle'}
          </Link>
          <button className="btn" onClick={onDone} type="button">
            Done
          </button>
        </div>
      </div>
    );
  }

  return (
    <form className="form" noValidate onSubmit={submit}>
      <input name="fleet_id" type="hidden" value={fleetId} />
      {state.status === 'error' && !state.field ? (
        <div className="notice notice-error" role="alert">
          {state.error}
          {state.problems?.length ? (
            <ul className="small" style={{ margin: '6px 0 0' }}>
              {state.problems.map((p) => (
                <li key={p}>{p}</li>
              ))}
            </ul>
          ) : null}
        </div>
      ) : null}
      <h3 className="card-title">Vehicle</h3>
      <div className="form-grid">
        <label className="field" htmlFor="vehicle-registration_number">
          Registration / plate number *
          <input
            autoComplete="off"
            className="input mono"
            id="vehicle-registration_number"
            name="registration_number"
            placeholder="T 123 ABC"
            required
            {...invalid('registration_number')}
          />
          <FieldError field="registration_number" state={state} />
        </label>
        <label className="field" htmlFor="vehicle-vehicle_type_id">
          Vehicle type *
          <select
            className="input"
            defaultValue=""
            id="vehicle-vehicle_type_id"
            name="vehicle_type_id"
            required
            {...invalid('vehicle_type_id')}
          >
            <option disabled value="">
              Choose a type
            </option>
            {types.map((t) => (
              <option key={t.id} value={t.id}>
                {t.name}
              </option>
            ))}
          </select>
          <FieldError field="vehicle_type_id" state={state} />
        </label>
        <label className="field" htmlFor="vehicle-capacity_kg">
          Capacity (kg) *
          <input
            className="input"
            id="vehicle-capacity_kg"
            min="1"
            name="capacity_kg"
            required
            step="1"
            type="number"
            {...invalid('capacity_kg')}
          />
          <FieldError field="capacity_kg" state={state} />
        </label>
        <label className="field" htmlFor="vehicle-capacity_m3">
          Load volume (m³, optional)
          <input
            className="input"
            id="vehicle-capacity_m3"
            min="0"
            name="capacity_m3"
            step="0.1"
            type="number"
            {...invalid('capacity_m3')}
          />
          <FieldError field="capacity_m3" state={state} />
        </label>
        {makes.length ? (
          <label className="field" htmlFor="vehicle-make_id">
            Make
            <select
              className="input"
              id="vehicle-make_id"
              name="make_id"
              onChange={(e) => setMakeId(e.target.value)}
              value={makeId}
            >
              <option value="">—</option>
              {makes.map((m) => (
                <option key={m.id} value={m.id}>
                  {m.name}
                </option>
              ))}
            </select>
          </label>
        ) : null}
        {makeId && models.some((m) => m.make_id === makeId) ? (
          <label className="field" htmlFor="vehicle-model_id">
            Model
            <select className="input" defaultValue="" id="vehicle-model_id" name="model_id">
              <option value="">—</option>
              {models
                .filter((m) => m.make_id === makeId)
                .map((m) => (
                  <option key={m.id} value={m.id}>
                    {m.name}
                  </option>
                ))}
            </select>
          </label>
        ) : null}
        <label className="field" htmlFor="vehicle-year">
          Year *
          <input
            className="input"
            id="vehicle-year"
            required
            inputMode="numeric"
            name="year"
            placeholder="2019"
            {...invalid('year')}
          />
          <FieldError field="year" state={state} />
        </label>
        <label className="field" htmlFor="vehicle-color">
          Colour *
          <input
            className="input"
            id="vehicle-color"
            minLength={3}
            name="color"
            required
            {...invalid('color')}
          />
          <FieldError field="color" state={state} />
        </label>
        <label className="field" htmlFor="vehicle-home_city_id">
          Based in
          <select className="input" defaultValue="" id="vehicle-home_city_id" name="home_city_id">
            <option value="">The fleet’s city</option>
            {cities.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </label>
      </div>
      <h3 className="card-title" style={{ marginTop: 8 }}>
        Vehicle photos
      </h3>
      <label className="field" style={{ maxWidth: 480 }}>
        At least one clear photo of the vehicle showing its plate (up to {MAX_VEHICLE_PHOTOS}) *
        <input
          accept={PHOTO_ACCEPT}
          className="input"
          multiple
          name="vehicle_photos"
          required
          type="file"
        />
      </label>
      <h3 className="card-title" style={{ marginTop: 8 }}>
        Documents
      </h3>
      <p className="small muted" style={{ margin: 0 }}>
        The same documents a driver gives for their own vehicle in the driver app. SafeShift checks
        them before the vehicle can take jobs.
      </p>
      <DocumentFieldset requirements={requirements} />
      <div className="inline" style={{ gap: 10 }}>
        <button className="btn btn-primary" disabled={pending} type="submit">
          {pending ? 'Adding…' : 'Add vehicle'}
        </button>
        {step ? <span className="small muted">{step}</span> : null}
      </div>
    </form>
  );
}

/** "Add vehicle": a vehicle owned by the fleet, with its documents for verification. */
export function AddVehicleDialog(props: {
  fleetId: string;
  types: Option[];
  makes: Option[];
  models: Model[];
  cities: Option[];
  requirements: Requirement[];
  query: string;
}) {
  const router = useRouter();
  const [round, setRound] = useState(0);
  const [open, setOpen] = useState(false);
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
        Add vehicle
      </button>
      {open ? (
        <ModalFrame
          description="A vehicle your fleet owns, with its documents for SafeShift’s checks."
          onClose={close}
          title="Add a vehicle"
          wide
        >
          <AddVehicleForm
            key={round}
            {...props}
            onDone={close}
            vehicleHref={(id) => `/fleet/vehicles/${id}${props.query}`}
          />
        </ModalFrame>
      ) : null}
    </>
  );
}
