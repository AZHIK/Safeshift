'use client';

import { getBrowserClient } from '@/lib/supabase/client';

import { addDocumentAction } from './actions';

/**
 * The documents a driver or vehicle form collects: every type in the
 * catalogue (document_requirements, migration 0192), the same list the
 * driver app asks for. Required ones must be filled in; each needs its file
 * and number, an expiry date when the type expires, and the issuer for an
 * insurance certificate (the driver app's "Insurance provider").
 */

export type Requirement = {
  id: string;
  code: string;
  name: string;
  description?: string | null;
  is_required: boolean;
  has_expiry: boolean;
};

export type DocumentEntry = {
  requirement: Requirement;
  file: File;
  number: string;
  issuedAt: string;
  expiresAt: string;
  issuer: string;
};

export const MAX_DOCUMENT_BYTES = 10 * 1024 * 1024;
export const DOCUMENT_ACCEPT = 'image/jpeg,image/png,image/webp,application/pdf';

const ISSUER_LABEL: Record<string, string> = {
  insurance_certificate: 'Insurance company',
};

export function issuerRequired(code: string): boolean {
  return code in ISSUER_LABEL;
}

const field = (requirement: Requirement, part: string) => `doc_${requirement.id}_${part}`;

/** One block of inputs per document type, required types first. */
export function DocumentFieldset({ requirements }: { requirements: Requirement[] }) {
  if (requirements.length === 0) {
    return (
      <p className="small muted">
        No document types are set up for this country. Contact SafeShift support.
      </p>
    );
  }
  const today = new Date().toISOString().slice(0, 10);
  return (
    <div className="section-stack" style={{ gap: 10 }}>
      {requirements.map((r) => (
        <fieldset className="card card-pad document-block" key={r.id}>
          <legend className="document-legend">
            {r.name}
            {r.is_required ? ' *' : ' (optional)'}
          </legend>
          {r.description ? (
            <p className="small muted" style={{ margin: '0 0 8px' }}>
              {r.description}
            </p>
          ) : null}
          <div className="form-grid">
            <label className="field">
              File (photo or PDF){r.is_required ? ' *' : ''}
              <input
                accept={DOCUMENT_ACCEPT}
                className="input"
                name={field(r, 'file')}
                required={r.is_required}
                type="file"
              />
            </label>
            <label className="field">
              Document number{r.is_required ? ' *' : ''}
              <input
                autoComplete="off"
                className="input"
                name={field(r, 'number')}
                required={r.is_required}
              />
            </label>
            {issuerRequired(r.code) ? (
              <label className="field">
                {ISSUER_LABEL[r.code]}
                {r.is_required ? ' *' : ''}
                <input
                  autoComplete="off"
                  className="input"
                  name={field(r, 'issuer')}
                  required={r.is_required}
                />
              </label>
            ) : null}
            <label className="field">
              Issued on
              <input className="input" max={today} name={field(r, 'issued')} type="date" />
            </label>
            {r.has_expiry ? (
              <label className="field">
                Expires on{r.is_required ? ' *' : ''}
                <input
                  className="input"
                  min={today}
                  name={field(r, 'expires')}
                  required={r.is_required}
                  type="date"
                />
              </label>
            ) : null}
          </div>
        </fieldset>
      ))}
    </div>
  );
}

/**
 * Reads the document blocks. Required types must be complete; an optional
 * one is taken only when a file was chosen, and then it must be complete.
 */
export function collectDocuments(
  formData: FormData,
  requirements: Requirement[],
): { entries: DocumentEntry[]; errors: string[] } {
  const entries: DocumentEntry[] = [];
  const errors: string[] = [];
  const today = new Date().toISOString().slice(0, 10);
  for (const r of requirements) {
    const raw = formData.get(field(r, 'file'));
    const file = raw instanceof File && raw.size > 0 ? raw : null;
    const number = String(formData.get(field(r, 'number')) ?? '').trim();
    const issuedAt = String(formData.get(field(r, 'issued')) ?? '');
    const expiresAt = String(formData.get(field(r, 'expires')) ?? '');
    const issuer = String(formData.get(field(r, 'issuer')) ?? '').trim();
    if (!file) {
      if (r.is_required) errors.push(`${r.name}: choose the file.`);
      continue;
    }
    if (file.size > MAX_DOCUMENT_BYTES) errors.push(`${r.name}: the file is larger than 10 MB.`);
    if (!DOCUMENT_ACCEPT.split(',').includes(file.type))
      errors.push(`${r.name}: upload a photo (JPG, PNG, WebP) or a PDF.`);
    if (!number) errors.push(`${r.name}: enter the document number.`);
    if (r.has_expiry && !expiresAt) errors.push(`${r.name}: enter the expiry date.`);
    if (expiresAt && expiresAt < today) errors.push(`${r.name}: this document has expired.`);
    if (issuedAt && issuedAt > today) errors.push(`${r.name}: the issue date is in the future.`);
    if (issuerRequired(r.code) && !issuer)
      errors.push(`${r.name}: enter the ${ISSUER_LABEL[r.code].toLowerCase()}.`);
    entries.push({ requirement: r, file, number, issuedAt, expiresAt, issuer });
  }
  return { entries, errors };
}

/** Uploads one document's file into the driver's or vehicle's folder and records it. */
export async function uploadDocument(
  fleetId: string,
  kind: 'driver' | 'vehicle',
  subjectId: string,
  entry: DocumentEntry,
): Promise<string | null> {
  const extension =
    (entry.file.name.split('.').pop() ?? 'bin').toLowerCase().replace(/[^a-z0-9]/g, '') || 'bin';
  const path = `${subjectId}/${Date.now()}_${entry.requirement.code}.${extension}`;
  const bucket = kind === 'driver' ? 'driver-documents' : 'vehicle-documents';
  const { error } = await getBrowserClient()
    .storage.from(bucket)
    .upload(path, entry.file, { contentType: entry.file.type, upsert: false });
  if (error) return `${entry.requirement.name}: the file could not be uploaded (${error.message}).`;
  const result = await addDocumentAction({
    fleetId,
    kind,
    subjectId,
    documentTypeId: entry.requirement.id,
    filePath: path,
    mimeType: entry.file.type,
    size: entry.file.size,
    number: entry.number,
    issuedAt: entry.issuedAt,
    expiresAt: entry.expiresAt,
    issuer: entry.issuer,
  });
  return result.ok ? null : `${entry.requirement.name}: ${result.error}`;
}

/** Uploads every entry; returns the problems (empty when all went in). */
export async function uploadDocuments(
  fleetId: string,
  kind: 'driver' | 'vehicle',
  subjectId: string,
  entries: DocumentEntry[],
): Promise<string[]> {
  const problems: string[] = [];
  for (const entry of entries) {
    try {
      const problem = await uploadDocument(fleetId, kind, subjectId, entry);
      if (problem) problems.push(problem);
    } catch {
      problems.push(`${entry.requirement.name}: the upload did not finish.`);
    }
  }
  return problems;
}
