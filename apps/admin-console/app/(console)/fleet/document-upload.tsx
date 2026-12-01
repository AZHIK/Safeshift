'use client';

import { useRouter } from 'next/navigation';
import { useState } from 'react';

import {
  collectDocuments,
  DocumentFieldset,
  type Requirement,
  uploadDocument,
} from './document-fields';

export type DocumentType = Requirement;

/**
 * Adds or replaces one document of a driver or vehicle, with the same fields
 * and rules as when they were added (and as in the driver app).
 */
export function DocumentUpload({
  fleetId,
  kind,
  subjectId,
  types,
  suggested,
}: {
  fleetId: string;
  kind: 'driver' | 'vehicle';
  subjectId: string;
  types: Requirement[];
  /** The type to offer first, e.g. the first missing one. */
  suggested?: string;
}) {
  const router = useRouter();
  const [typeId, setTypeId] = useState(suggested ?? types[0]?.id ?? '');
  const [busy, setBusy] = useState(false);
  const [round, setRound] = useState(0);
  const [message, setMessage] = useState<{ ok: boolean; text: string; list?: string[] } | null>(
    null,
  );
  const type = types.find((t) => t.id === typeId);

  async function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!type || busy) return;
    // Whatever the catalogue says, an uploaded document is complete.
    const asRequired = { ...type, is_required: true };
    const { entries, errors } = collectDocuments(new FormData(event.currentTarget), [asRequired]);
    if (errors.length) {
      setMessage({ ok: false, text: 'The document is not complete.', list: errors });
      return;
    }
    setBusy(true);
    setMessage(null);
    try {
      const problem = await uploadDocument(fleetId, kind, subjectId, entries[0]);
      if (problem) {
        setMessage({ ok: false, text: problem });
        return;
      }
      setRound((n) => n + 1);
      setMessage({ ok: true, text: `${type.name} uploaded and sent to SafeShift for checking.` });
      router.refresh();
    } catch {
      setMessage({
        ok: false,
        text: 'The upload did not finish. Check your connection and try again.',
      });
    } finally {
      setBusy(false);
    }
  }

  if (types.length === 0) {
    return (
      <p className="small muted">
        No document types are set up for your country yet. Contact SafeShift support.
      </p>
    );
  }

  return (
    <form className="form" noValidate onSubmit={submit}>
      {message ? (
        <div
          className={`notice ${message.ok ? 'notice-ok' : 'notice-error'}`}
          role={message.ok ? 'status' : 'alert'}
        >
          {message.text}
          {message.list?.length ? (
            <ul className="small" style={{ margin: '6px 0 0' }}>
              {message.list.map((p) => (
                <li key={p}>{p}</li>
              ))}
            </ul>
          ) : null}
        </div>
      ) : null}
      <label className="field" style={{ maxWidth: 420 }}>
        Document
        <select className="input" onChange={(e) => setTypeId(e.target.value)} value={typeId}>
          {types.map((t) => (
            <option key={t.id} value={t.id}>
              {t.name}
              {t.is_required ? ' (required)' : ''}
            </option>
          ))}
        </select>
      </label>
      {type ? (
        <DocumentFieldset
          key={`${type.id}-${round}`}
          requirements={[{ ...type, is_required: true }]}
        />
      ) : null}
      <div>
        <button className="btn btn-primary" disabled={busy} type="submit">
          {busy ? 'Uploading…' : 'Upload and send for checking'}
        </button>
      </div>
    </form>
  );
}
