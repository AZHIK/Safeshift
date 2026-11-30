'use client';

import { useEffect, useId, useState } from 'react';

type Audience = 'customer' | 'staff';
type Draft = { message: string; audience: Audience };

function readDraft(key: string): Draft | null {
  try {
    const raw = window.sessionStorage.getItem(key);
    return raw ? (JSON.parse(raw) as Draft) : null;
  } catch {
    return null;
  }
}

function writeDraft(key: string, draft: Draft | null) {
  try {
    if (draft && draft.message) window.sessionStorage.setItem(key, JSON.stringify(draft));
    else window.sessionStorage.removeItem(key);
  } catch {
    // Storage can be blocked; the form still works without a saved draft.
  }
}

/**
 * The message box of a ticket.
 *
 * Who can read the message is chosen above the box and repeated on the
 * button: "Reply to customer" ends with Send reply, "Staff note" says only
 * staff can read it and ends with Save note. The draft is kept in this
 * browser tab until it is sent, so a failed send loses nothing.
 */
export function ReplyForm({
  ticketId,
  choices,
  sent,
  action,
}: {
  ticketId: string;
  choices: { id: string; name: string; body: string }[];
  /** True right after a successful send: the saved draft is cleared. */
  sent: boolean;
  action: (formData: FormData) => void | Promise<void>;
}) {
  const id = useId();
  const storageKey = `ticket-draft:${ticketId}`;
  const [message, setMessage] = useState('');
  const [audience, setAudience] = useState<Audience>('customer');

  useEffect(() => {
    if (sent) {
      writeDraft(storageKey, null);
      return;
    }
    const draft = readDraft(storageKey);
    if (draft) {
      // The draft lives in sessionStorage, which only exists after hydration,
      // so it is restored here rather than in the initial state.
      // eslint-disable-next-line react-hooks/set-state-in-effect
      setMessage(draft.message);
      setAudience(draft.audience === 'staff' ? 'staff' : 'customer');
    }
  }, [sent, storageKey]);

  useEffect(() => {
    writeDraft(storageKey, { message, audience });
  }, [audience, message, storageKey]);

  const staff = audience === 'staff';

  return (
    <form action={action} className="form" style={{ marginTop: 10 }}>
      <input type="hidden" name="ticket_id" value={ticketId} />
      <fieldset className="audience">
        <legend>Who can read this?</legend>
        <label className="audience-option">
          <input
            checked={!staff}
            name="audience"
            onChange={() => setAudience('customer')}
            type="radio"
            value="customer"
          />
          Reply to customer
        </label>
        <label className="audience-option">
          <input
            checked={staff}
            name="audience"
            onChange={() => setAudience('staff')}
            type="radio"
            value="staff"
          />
          Staff note
        </label>
      </fieldset>
      <p className={`audience-note${staff ? ' audience-staff' : ''}`} id={`${id}-who`}>
        {staff ? 'Only staff can read this.' : 'The customer will see this message.'}
      </p>
      {choices.length > 0 && !staff ? (
        <label className="field">
          Insert saved reply
          <select
            className="input"
            onChange={(event) => {
              const choice = choices.find((c) => c.id === event.target.value);
              if (choice) setMessage((text) => (text ? `${text}\n${choice.body}` : choice.body));
            }}
            value=""
          >
            <option value="">Choose a reply</option>
            {choices.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </label>
      ) : null}
      <label className="field">
        {staff ? 'Note' : 'Message'}
        <textarea
          aria-describedby={`${id}-who`}
          className={`input${staff ? ' input-staff' : ''}`}
          name="message"
          onChange={(event) => setMessage(event.target.value)}
          required
          rows={5}
          value={message}
        />
      </label>
      <div>
        <button className={`btn ${staff ? 'btn-staff' : 'btn-primary'}`} type="submit">
          {staff ? 'Save note' : 'Send reply'}
        </button>
      </div>
    </form>
  );
}
