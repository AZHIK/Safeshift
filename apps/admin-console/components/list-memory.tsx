'use client';

import { usePathname, useSearchParams } from 'next/navigation';
import { useEffect, useSyncExternalStore } from 'react';

const KEY = 'console:list';

/** Addresses that open as a dialog over a list (see app/(console)/@modal). */
const DIALOG_ROUTES = [/\/new$/, /\/edit$/, /^\/catalog\/(vehicle|cargo)-types\/[^/]+$/];

export function isDialogRoute(pathname: string): boolean {
  return DIALOG_ROUTES.some((pattern) => pattern.test(pathname));
}

/** Remembers the last list page shown, so a dialog can return to it. */
export function ListMemory() {
  const pathname = usePathname() ?? '';
  const search = useSearchParams()?.toString() ?? '';
  useEffect(() => {
    if (isDialogRoute(pathname)) return;
    const clean = new URLSearchParams(search);
    for (const name of ['ok', 'error', 'done', 'failed']) clean.delete(name);
    const query = clean.toString();
    try {
      window.sessionStorage.setItem(KEY, query ? `${pathname}?${query}` : pathname);
    } catch {
      // Storage can be blocked; saves then go to the record page instead.
    }
  }, [pathname, search]);
  return null;
}

function readList(): string {
  try {
    return window.sessionStorage.getItem(KEY) ?? '';
  } catch {
    return '';
  }
}

/**
 * A hidden return_to field for a form shown in a dialog: after saving, the
 * person is taken back to the list they opened the dialog from.
 */
export function ReturnToField() {
  const value = useSyncExternalStore(
    () => () => {},
    readList,
    () => '',
  );
  return value ? <input name="return_to" type="hidden" value={value} /> : null;
}
