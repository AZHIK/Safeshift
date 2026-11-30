'use client';

import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import {
  type ReactNode,
  useCallback,
  useEffect,
  useId,
  useRef,
  useState,
  useSyncExternalStore,
} from 'react';
import { createPortal } from 'react-dom';

import { friendlyError } from '@/lib/errors';

const subscribeNothing = () => () => {};

const FOCUSABLE =
  'a[href], button:not([disabled]), input:not([disabled]):not([type="hidden"]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])';

/**
 * The modal frame every add and edit form opens in.
 *
 * Focus moves into the dialog and stays there (Tab wraps), Escape and the
 * backdrop close it, and focus returns to whatever opened it.
 */
export function ModalFrame({
  title,
  description,
  wide = false,
  onClose,
  children,
}: {
  title: string;
  description?: ReactNode;
  wide?: boolean;
  onClose: () => void;
  children: ReactNode;
}) {
  const titleId = useId();
  const panel = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const opener = document.activeElement as HTMLElement | null;
    const first =
      panel.current?.querySelector<HTMLElement>(
        '.dialog-body input:not([type="hidden"]):not([disabled]), .dialog-body select, .dialog-body textarea',
      ) ?? panel.current?.querySelector<HTMLElement>(FOCUSABLE);
    first?.focus();
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => {
      document.body.style.overflow = previousOverflow;
      opener?.focus?.();
    };
  }, []);

  function onKeyDown(event: React.KeyboardEvent) {
    // A dialog opened from this one is a separate portal: its keys are its own.
    if (!panel.current?.contains(event.target as Node)) return;
    if (event.key === 'Escape') {
      event.stopPropagation();
      onClose();
      return;
    }
    if (event.key !== 'Tab' || !panel.current) return;
    const items = Array.from(panel.current.querySelectorAll<HTMLElement>(FOCUSABLE)).filter(
      (el) => el.offsetParent !== null || el === document.activeElement,
    );
    if (items.length === 0) return;
    const first = items[0];
    const last = items[items.length - 1];
    if (event.shiftKey && document.activeElement === first) {
      event.preventDefault();
      last.focus();
    } else if (!event.shiftKey && document.activeElement === last) {
      event.preventDefault();
      first.focus();
    }
  }

  return createPortal(
    <div
      className="dialog-backdrop"
      onMouseDown={(event) => event.target === event.currentTarget && onClose()}
      role="presentation"
    >
      <div
        aria-labelledby={titleId}
        aria-modal="true"
        className={`dialog${wide ? ' dialog-wide' : ''}`}
        onKeyDown={onKeyDown}
        ref={panel}
        role="dialog"
      >
        <div className="dialog-head">
          <div>
            <h2 className="dialog-title" id={titleId}>
              {title}
            </h2>
            {description ? (
              <p className="small muted" style={{ margin: '4px 0 0' }}>
                {description}
              </p>
            ) : null}
          </div>
          <button aria-label="Close" className="btn btn-sm" onClick={onClose} type="button">
            ✕
          </button>
        </div>
        <div className="dialog-body">{children}</div>
      </div>
    </div>,
    document.body,
  );
}

/**
 * A button that opens a form in a modal.
 *
 * The form inside is an ordinary server-action form. Its action redirects
 * back with ?ok= or ?error=: on ok the modal closes; on error it stays open
 * with the message at the top and the typed answers kept.
 */
export function FormDialog({
  trigger,
  title,
  description,
  wide = false,
  buttonClassName = 'btn btn-primary',
  children,
}: {
  trigger: ReactNode;
  title: string;
  description?: ReactNode;
  wide?: boolean;
  buttonClassName?: string;
  children: ReactNode;
}) {
  const [open, setOpen] = useState(false);
  // The form element passed in at the moment of submitting. When the server
  // answers (redirect + refresh), the page is rendered again and a new form
  // element arrives: that is the signal the save finished.
  const [pending, setPending] = useState<ReactNode | null>(null);
  const [failure, setFailure] = useState<string | null>(null);
  const params = useSearchParams();
  // Actions report failures as ?error= (page notices) or ?failed= (toasts).
  const error = params?.get('error') ?? params?.get('failed') ?? null;

  if (pending !== null && children !== pending) {
    setPending(null);
    if (error) {
      setFailure(friendlyError(error));
    } else {
      setFailure(null);
      setOpen(false);
    }
  }

  const close = useCallback(() => {
    setPending(null);
    setFailure(null);
    setOpen(false);
  }, []);

  return (
    <>
      <button
        className={buttonClassName}
        onClick={() => {
          setFailure(null);
          setOpen(true);
        }}
        type="button"
      >
        {trigger}
      </button>
      {open ? (
        <ModalFrame description={description} onClose={close} title={title} wide={wide}>
          {failure ? (
            <div className="notice notice-error" role="alert" style={{ marginBottom: 12 }}>
              {failure}
            </div>
          ) : null}
          <div
            className="dialog-form"
            onSubmitCapture={(event) => {
              // A dialog opened from this form (a "+" beside a dropdown) has
              // its own form; its submit is not this form being saved.
              if (!event.currentTarget.contains(event.target as Node)) return;
              // A confirm dialog that was cancelled stops the submit first.
              if (!event.defaultPrevented) setPending(children);
            }}
          >
            {children}
          </div>
        </ModalFrame>
      ) : null}
    </>
  );
}

/**
 * A whole page shown as a modal over the list it was opened from (an
 * intercepted route). Closing goes back to that list. Opening the same
 * address directly still shows the full page.
 *
 * A soft navigation keeps the @modal slot's last content on screen, so the
 * dialog hides itself once the address moves away from the one it opened at.
 */
export function RouteModal({
  title,
  wide = false,
  children,
}: {
  title: string;
  wide?: boolean;
  children: ReactNode;
}) {
  const router = useRouter();
  const pathname = usePathname();
  const [openedAt] = useState(pathname);
  // Portals need the browser document; render nothing on the server.
  const mounted = useSyncExternalStore(
    subscribeNothing,
    () => true,
    () => false,
  );
  if (!mounted || pathname !== openedAt) return null;
  return (
    <ModalFrame onClose={() => router.back()} title={title} wide={wide}>
      <div className="route-modal">{children}</div>
    </ModalFrame>
  );
}
