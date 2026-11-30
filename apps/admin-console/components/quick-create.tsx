'use client';

import { type FormEvent, useEffect, useRef, useState } from 'react';

import {
  loadQuickCreateForm,
  quickCreatableTables,
  type QuickCreateForm,
  quickCreateRecord,
} from '@/app/(console)/data/quick-create';
import { ModalFrame } from '@/components/modal';
import { RecordFields } from '@/components/record-form';
import { titleize } from '@/lib/format';
import { isSystemColumn } from '@/lib/record-fields';
import type { ReferenceOption } from '@/lib/record-labels';

/** "cities" → "city", "vehicle_types" → "vehicle type". */
export function recordNoun(table: string): string {
  const words = titleize(table).toLowerCase();
  if (/ies$/.test(words)) return words.replace(/ies$/, 'y');
  if (/(s|x|ch|sh)es$/.test(words)) return words.replace(/es$/, '');
  return words.replace(/s$/, '');
}

/**
 * The "+" beside a dropdown that picks from a database table. It opens a
 * form for a new row of that table; once saved, the new row is handed to
 * onCreated so the dropdown can show and select it.
 */
export function QuickCreateButton({
  table,
  onCreated,
}: {
  table: string;
  onCreated: (option: ReferenceOption) => void;
}) {
  const [open, setOpen] = useState(false);
  const label = `Add a new ${recordNoun(table)}`;
  return (
    <>
      <button
        aria-label={label}
        className="btn quick-create-btn"
        onClick={() => setOpen(true)}
        title={label}
        type="button"
      >
        +
      </button>
      {open ? (
        <QuickCreateDialog
          onClose={() => setOpen(false)}
          onCreated={(option) => {
            setOpen(false);
            onCreated(option);
          }}
          table={table}
        />
      ) : null}
    </>
  );
}

function QuickCreateDialog({
  table,
  onClose,
  onCreated,
}: {
  table: string;
  onClose: () => void;
  onCreated: (option: ReferenceOption) => void;
}) {
  const [form, setForm] = useState<QuickCreateForm | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const body = useRef<HTMLFormElement>(null);

  useEffect(() => {
    let cancelled = false;
    loadQuickCreateForm(table).then(
      (next) => !cancelled && setForm(next),
      () => !cancelled && setForm({ ok: false, error: 'Could not load the form. Try again.' }),
    );
    return () => {
      cancelled = true;
    };
  }, [table]);

  // The fields arrive after the dialog opens: move focus to the first one.
  useEffect(() => {
    if (form?.ok) {
      body.current
        ?.querySelector<HTMLElement>('input:not([type="hidden"]):not([disabled]), select, textarea')
        ?.focus();
    }
  }, [form]);

  async function submit(event: FormEvent<HTMLFormElement>) {
    // This form sits (in React's tree) inside another form: keep the submit to itself.
    event.preventDefault();
    event.stopPropagation();
    if (saving) return;
    setSaving(true);
    setError(null);
    try {
      const result = await quickCreateRecord(table, new FormData(event.currentTarget));
      if (result.ok) onCreated(result.option);
      else setError(result.error);
    } catch {
      setError('Could not save. Try again.');
    } finally {
      setSaving(false);
    }
  }

  const noun = recordNoun(table);
  const columns = form?.ok ? form.columns.filter((c) => !isSystemColumn(c)) : [];
  const required = columns.filter((c) => !c.is_nullable && !c.has_default);
  const optional = columns.filter((c) => c.is_nullable || c.has_default);

  return (
    <ModalFrame
      description="It is added to the list and chosen for you."
      onClose={onClose}
      title={`Add a new ${noun}`}
    >
      {form === null ? <p className="muted">Loading…</p> : null}
      {form && !form.ok ? (
        <div className="notice notice-error" role="alert">
          {form.error}
        </div>
      ) : null}
      {form?.ok ? (
        <form className="form" onSubmit={submit} ref={body}>
          {error ? (
            <div className="notice notice-error" role="alert">
              {error}
            </div>
          ) : null}
          <RecordFields
            columns={required}
            mode="create"
            references={form.references}
            table={table}
          />
          {optional.length ? (
            <details className="quick-create-more" open={required.length === 0}>
              <summary>More fields ({optional.length})</summary>
              <div className="form">
                <RecordFields
                  columns={optional}
                  mode="create"
                  references={form.references}
                  table={table}
                />
              </div>
            </details>
          ) : null}
          <div className="inline" style={{ gap: 8 }}>
            <button className="btn btn-primary" disabled={saving} type="submit">
              {saving ? 'Saving…' : `Add ${noun}`}
            </button>
            <button className="btn" onClick={onClose} type="button">
              Cancel
            </button>
          </div>
        </form>
      ) : null}
    </ModalFrame>
  );
}

/**
 * Puts a new choice into a plain <select> found by id and selects it. The
 * page's own list may show the same row once the server sends it again;
 * the stand-in option then steps aside.
 */
export function chooseInSelect(selectId: string, option: ReferenceOption) {
  const select = document.getElementById(selectId);
  if (!(select instanceof HTMLSelectElement)) return;
  if (![...select.options].some((o) => o.value === option.value)) {
    const added = new Option(option.label, option.value);
    added.dataset.quickAdded = 'true';
    select.add(added);
    const observer = new MutationObserver(() => {
      const own = [...select.options].some((o) => o.value === option.value && o !== added);
      if (!own || !added.isConnected) return;
      const wasChosen = added.selected;
      added.remove();
      observer.disconnect();
      if (wasChosen) select.value = option.value;
    });
    observer.observe(select, { childList: true, subtree: true });
  }
  select.value = option.value;
  select.dispatchEvent(new Event('change', { bubbles: true }));
}

/** The "+" for a plain <select> whose options a page loaded itself. */
export function AddOptionButton({ table, selectId }: { table: string; selectId: string }) {
  return (
    <QuickCreateButton onCreated={(option) => chooseInSelect(selectId, option)} table={table} />
  );
}

// One question per table per page load: may this person add to it?
const allowedCache = new Map<string, Promise<boolean>>();

function mayQuickCreate(table: string): Promise<boolean> {
  let answer = allowedCache.get(table);
  if (!answer) {
    answer = quickCreatableTables([table]).then(
      (tables) => tables.includes(table),
      () => {
        allowedCache.delete(table);
        return false;
      },
    );
    allowedCache.set(table, answer);
  }
  return answer;
}

/**
 * The "+" for dropdowns inside client components. It asks the server once
 * whether the person may add to the table, and shows nothing otherwise.
 * Give selectId for a plain <select>, or onCreated to add the choice to
 * the component's own list.
 */
export function QuickAddButton({
  table,
  selectId,
  onCreated,
}: {
  table: string;
  selectId?: string;
  onCreated?: (option: ReferenceOption) => void;
}) {
  const [allowed, setAllowed] = useState(false);
  useEffect(() => {
    let cancelled = false;
    mayQuickCreate(table).then((yes) => !cancelled && setAllowed(yes));
    return () => {
      cancelled = true;
    };
  }, [table]);
  if (!allowed) return null;
  return (
    <QuickCreateButton
      onCreated={(option) => {
        if (selectId) chooseInSelect(selectId, option);
        onCreated?.(option);
      }}
      table={table}
    />
  );
}
