'use client';

import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { ModalFrame } from '@/components/modal';

import { checkPhotos, chosenFiles, PHOTO_ACCEPT, uploadDriverPhoto } from '../photos';
import { addDriverAction, type DriverField } from '../actions';
import {
  collectDocuments,
  DocumentFieldset,
  type Requirement,
  uploadDocuments,
} from '../document-fields';

type City = { id: string; name: string };

type Outcome =
  | { status: 'idle' }
  | { status: 'error'; error: string; field?: DriverField; problems?: string[] }
  | { status: 'created'; driverId: string; fullName: string; phone: string; problems: string[] };

/**
 * The same details and documents the driver app asks of a driver who signs
 * up there: identity, licence and every document the catalogue lists.
 */
function AddDriverForm({
  fleetId,
  cities,
  defaultCity,
  requirements,
  driverHref,
  onDone,
}: {
  fleetId: string;
  cities: City[];
  defaultCity: string | null;
  requirements: Requirement[];
  driverHref: (id: string) => string;
  onDone: () => void;
}) {
  const [outcome, setOutcome] = useState<Outcome>({ status: 'idle' });
  const [pending, setPending] = useState(false);
  const [step, setStep] = useState('');
  // The licence number and expiry come from the driving-licence document, as
  // in the driver app; separate fields only when the catalogue has no such type.
  const licenceDoc = requirements.find((r) => r.code === 'driving_licence');

  const invalid = (field: DriverField) =>
    outcome.status === 'error' && outcome.field === field
      ? { 'aria-invalid': true as const, 'aria-describedby': `driver-${field}-error` }
      : {};
  const fieldError = (field: DriverField) =>
    outcome.status === 'error' && outcome.field === field ? (
      <span className="field-error" id={`driver-${field}-error`} role="alert">
        {outcome.error}
      </span>
    ) : null;

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (pending) return;
    const data = new FormData(event.currentTarget);
    const photos = chosenFiles(data, 'profile_photo').slice(0, 1);
    const { entries, errors: documentErrors } = collectDocuments(data, requirements);
    const errors = [...checkPhotos(photos, 'Profile photo', true), ...documentErrors];
    if (errors.length) {
      setOutcome({
        status: 'error',
        error: 'Some details are missing or not complete.',
        problems: errors,
      });
      return;
    }
    const licence = licenceDoc
      ? entries.find((e) => e.requirement.id === licenceDoc.id)
      : undefined;
    const account = new FormData();
    account.set('fleet_id', fleetId);
    for (const name of ['full_name', 'phone', 'email', 'home_city_id'])
      account.set(name, String(data.get(name) ?? ''));
    account.set('licence_number', licence?.number ?? String(data.get('licence_number') ?? ''));
    account.set('licence_expiry', licence?.expiresAt ?? String(data.get('licence_expiry') ?? ''));

    setPending(true);
    try {
      setStep('Creating the driver’s account…');
      const created = await addDriverAction({ status: 'idle' }, account);
      if (created.status !== 'created') {
        setOutcome(
          created.status === 'error'
            ? created
            : { status: 'error', error: 'The driver could not be added.' },
        );
        return;
      }
      setStep('Uploading documents…');
      const problems = await uploadDocuments(fleetId, 'driver', created.driverId, entries);
      const photoProblem = await uploadDriverPhoto(fleetId, created.driverId, photos[0]);
      if (photoProblem) problems.unshift(photoProblem);
      setOutcome({
        status: 'created',
        driverId: created.driverId,
        fullName: created.fullName,
        phone: created.phone,
        problems,
      });
    } finally {
      setPending(false);
      setStep('');
    }
  }

  if (outcome.status === 'created') {
    return (
      <div className="section-stack" style={{ gap: 12 }}>
        <div
          className={`notice ${outcome.problems.length ? 'notice-error' : 'notice-ok'}`}
          role="status"
        >
          {outcome.fullName} is in your fleet
          {outcome.problems.length
            ? ', but some documents did not go in:'
            : ' and their documents are with SafeShift for checking.'}
        </div>
        {outcome.problems.length ? (
          <ul className="small" style={{ margin: 0 }}>
            {outcome.problems.map((p) => (
              <li key={p}>{p}</li>
            ))}
          </ul>
        ) : null}
        <p className="small">
          They sign in to the SafeShift Driver app with <strong>{outcome.phone}</strong> and the
          code sent to that phone. They can take jobs once SafeShift has verified them and you have
          given them a verified vehicle.
        </p>
        <div className="inline" style={{ gap: 8 }}>
          <Link className="btn btn-primary" href={driverHref(outcome.driverId)}>
            {outcome.problems.length ? 'Finish the documents' : 'Open driver'}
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
      {outcome.status === 'error' && !outcome.field ? (
        <div className="notice notice-error" role="alert">
          {outcome.error}
          {outcome.problems?.length ? (
            <ul className="small" style={{ margin: '6px 0 0' }}>
              {outcome.problems.map((p) => (
                <li key={p}>{p}</li>
              ))}
            </ul>
          ) : null}
        </div>
      ) : null}
      <h3 className="card-title">Driver</h3>
      <div className="form-grid">
        <label className="field" htmlFor="driver-full_name">
          Full name *
          <input
            autoComplete="off"
            className="input"
            id="driver-full_name"
            name="full_name"
            required
            {...invalid('full_name')}
          />
          {fieldError('full_name')}
        </label>
        <label className="field" htmlFor="driver-phone">
          Phone (they sign in with it) *
          <input
            autoComplete="off"
            className="input"
            id="driver-phone"
            inputMode="tel"
            name="phone"
            placeholder="+255712345678"
            required
            {...invalid('phone')}
          />
          {fieldError('phone')}
        </label>
        <label className="field" htmlFor="driver-email">
          Email (optional)
          <input
            autoComplete="off"
            className="input"
            id="driver-email"
            name="email"
            type="email"
            {...invalid('email')}
          />
          {fieldError('email')}
        </label>
        <label className="field" htmlFor="driver-home_city_id">
          Home city *
          <select
            className="input"
            defaultValue={defaultCity ?? ''}
            id="driver-home_city_id"
            name="home_city_id"
            required
            {...invalid('home_city_id')}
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
          {fieldError('home_city_id')}
        </label>
        {licenceDoc ? null : (
          <>
            <label className="field" htmlFor="driver-licence_number">
              Driving licence number *
              <input
                autoComplete="off"
                className="input"
                id="driver-licence_number"
                name="licence_number"
                required
                {...invalid('licence_number')}
              />
              {fieldError('licence_number')}
            </label>
            <label className="field" htmlFor="driver-licence_expiry">
              Licence expiry *
              <input
                className="input"
                id="driver-licence_expiry"
                name="licence_expiry"
                required
                type="date"
                {...invalid('licence_expiry')}
              />
              {fieldError('licence_expiry')}
            </label>
          </>
        )}
      </div>
      {licenceDoc &&
      outcome.status === 'error' &&
      (outcome.field === 'licence_number' || outcome.field === 'licence_expiry') ? (
        <div className="notice notice-error" role="alert">
          {outcome.error}
        </div>
      ) : null}
      <h3 className="card-title" style={{ marginTop: 8 }}>
        Profile photo
      </h3>
      <label className="field" style={{ maxWidth: 420 }}>
        A clear photo of the driver’s face, as in the driver app *
        <input accept={PHOTO_ACCEPT} className="input" name="profile_photo" required type="file" />
      </label>
      <h3 className="card-title" style={{ marginTop: 8 }}>
        Documents
      </h3>
      <p className="small muted" style={{ margin: 0 }}>
        The same documents a driver gives when signing up in the driver app. SafeShift checks them
        before the driver can go online.
      </p>
      <DocumentFieldset requirements={requirements} />
      <p className="small muted">
        A new SafeShift driver account is created for this phone. A phone already on SafeShift
        cannot be added here.
      </p>
      <div className="inline" style={{ gap: 10 }}>
        <button className="btn btn-primary" disabled={pending} type="submit">
          {pending ? 'Adding…' : 'Add driver'}
        </button>
        {step ? <span className="small muted">{step}</span> : null}
      </div>
    </form>
  );
}

/** "Add driver": a new driver account in this fleet, with their documents. */
export function AddDriverDialog(props: {
  fleetId: string;
  cities: City[];
  defaultCity: string | null;
  requirements: Requirement[];
  driverPath: string;
  query: string;
}) {
  const router = useRouter();
  const [round, setRound] = useState(0);
  const [open, setOpen] = useState(false);
  const close = () => {
    setOpen(false);
    router.refresh();
  };
  const driverHref = (id: string) => `${props.driverPath}/${id}${props.query}`;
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
        Add driver
      </button>
      {open ? (
        <ModalFrame
          description="Creates their SafeShift driver account in your fleet and sends their documents for checking."
          onClose={close}
          title="Add a driver"
          wide
        >
          <AddDriverForm
            cities={props.cities}
            defaultCity={props.defaultCity}
            driverHref={driverHref}
            fleetId={props.fleetId}
            key={round}
            onDone={close}
            requirements={props.requirements}
          />
        </ModalFrame>
      ) : null}
    </>
  );
}
