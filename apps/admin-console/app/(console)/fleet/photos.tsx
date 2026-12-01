'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import { getBrowserClient } from '@/lib/supabase/client';

import { addVehiclePhotosAction, setDriverPhotoAction } from './actions';

/**
 * A driver's profile picture and a vehicle's photos, which every driver and
 * vehicle must have (migration 0194) — the same as in the driver app.
 */

export const PHOTO_ACCEPT = 'image/jpeg,image/png,image/webp';
const MAX_PHOTO_BYTES = 5 * 1024 * 1024;
export const MAX_VEHICLE_PHOTOS = 6;

/** Problems with chosen photos (empty when they can be sent). */
export function checkPhotos(files: File[], label: string, required: boolean): string[] {
  const problems: string[] = [];
  if (required && files.length === 0) problems.push(`${label}: add a photo.`);
  for (const file of files) {
    if (!PHOTO_ACCEPT.split(',').includes(file.type))
      problems.push(`${label}: use a JPG, PNG or WebP photo.`);
    else if (file.size > MAX_PHOTO_BYTES)
      problems.push(`${label}: each photo must be 5 MB or less.`);
  }
  return [...new Set(problems)];
}

export function chosenFiles(formData: FormData, name: string): File[] {
  return formData.getAll(name).filter((f): f is File => f instanceof File && f.size > 0);
}

function extension(file: File): string {
  return (file.name.split('.').pop() ?? 'jpg').toLowerCase().replace(/[^a-z0-9]/g, '') || 'jpg';
}

/** Uploads and sets a driver's profile picture; returns a problem or null. */
export async function uploadDriverPhoto(
  fleetId: string,
  driverId: string,
  file: File,
): Promise<string | null> {
  const path = `${driverId}/${Date.now()}_profile.${extension(file)}`;
  const { error } = await getBrowserClient()
    .storage.from('profile-photos')
    .upload(path, file, { contentType: file.type, upsert: false });
  if (error) return `Profile photo: it could not be uploaded (${error.message}).`;
  const result = await setDriverPhotoAction({ fleetId, driverId, path });
  return result.ok ? null : `Profile photo: ${result.error}`;
}

/** Uploads and adds a vehicle's photos; returns a problem or null. */
export async function uploadVehiclePhotos(
  fleetId: string,
  vehicleId: string,
  files: File[],
): Promise<string | null> {
  const paths: string[] = [];
  for (const [index, file] of files.entries()) {
    const path = `${vehicleId}/${Date.now()}_photo_${index + 1}.${extension(file)}`;
    const { error } = await getBrowserClient()
      .storage.from('vehicle-documents')
      .upload(path, file, { contentType: file.type, upsert: false });
    if (error) return `Vehicle photos: a photo could not be uploaded (${error.message}).`;
    paths.push(path);
  }
  if (paths.length === 0) return null;
  const result = await addVehiclePhotosAction({ fleetId, vehicleId, paths });
  return result.ok ? null : `Vehicle photos: ${result.error}`;
}

/** The photo(s) on a driver or vehicle page, with a way to add or replace them. */
export function PhotoManager({
  fleetId,
  kind,
  subjectId,
  photos,
  canEdit,
}: {
  fleetId: string;
  kind: 'driver' | 'vehicle';
  subjectId: string;
  /** Signed URLs of the current photos. */
  photos: string[];
  canEdit: boolean;
}) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const label = kind === 'driver' ? 'Profile photo' : 'Vehicle photos';

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = event.currentTarget;
    const files = chosenFiles(new FormData(form), 'photos').slice(
      0,
      kind === 'driver' ? 1 : MAX_VEHICLE_PHOTOS,
    );
    const problems = checkPhotos(files, label, true);
    if (problems.length) return setMessage({ ok: false, text: problems.join(' ') });
    setBusy(true);
    setMessage(null);
    try {
      const problem =
        kind === 'driver'
          ? await uploadDriverPhoto(fleetId, subjectId, files[0])
          : await uploadVehiclePhotos(fleetId, subjectId, files);
      if (problem) return setMessage({ ok: false, text: problem });
      form.reset();
      setMessage({ ok: true, text: kind === 'driver' ? 'Profile photo saved.' : 'Photos added.' });
      router.refresh();
    } catch {
      setMessage({ ok: false, text: 'The upload did not finish. Try again.' });
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="section-stack" style={{ gap: 10 }}>
      {photos.length === 0 ? (
        <div className="notice notice-error">
          {kind === 'driver'
            ? 'No profile photo yet. SafeShift cannot verify the driver without one.'
            : 'No photo of the vehicle yet. SafeShift cannot verify it without one.'}
        </div>
      ) : (
        <div className="photo-strip">
          {photos.map((url, index) => (
            <a href={url} key={url} rel="noreferrer" target="_blank">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img
                alt={`${label} ${index + 1}`}
                className={kind === 'driver' ? 'photo-avatar' : 'photo-thumb'}
                src={url}
              />
            </a>
          ))}
        </div>
      )}
      {canEdit ? (
        <form className="inline" noValidate onSubmit={submit} style={{ gap: 8, flexWrap: 'wrap' }}>
          <input
            accept={PHOTO_ACCEPT}
            aria-label={label}
            className="input"
            multiple={kind === 'vehicle'}
            name="photos"
            type="file"
          />
          <button className="btn" disabled={busy} type="submit">
            {busy
              ? 'Uploading…'
              : kind === 'driver'
                ? photos.length
                  ? 'Replace photo'
                  : 'Add photo'
                : 'Add photos'}
          </button>
          {message ? (
            <span
              className="small"
              role={message.ok ? 'status' : 'alert'}
              style={{ color: message.ok ? 'var(--green)' : 'var(--red)' }}
            >
              {message.text}
            </span>
          ) : null}
        </form>
      ) : null}
    </div>
  );
}
