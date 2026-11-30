'use client';

import { useActionState } from 'react';

import { changePasswordAction, type PasswordState } from '@/app/actions/password';
import { MIN_PASSWORD_LENGTH } from '@/lib/password';

export function PasswordForm() {
  const [state, action, pending] = useActionState<PasswordState, FormData>(changePasswordAction, {
    error: null,
  });
  const invalid = (field: 'password' | 'confirm') => (state.field === field ? true : undefined);

  return (
    <form action={action} className="form" style={{ marginTop: 16 }}>
      <label className="field" htmlFor="new-password">
        New password
        <input
          aria-describedby="new-password-help"
          aria-invalid={invalid('password')}
          autoComplete="new-password"
          className="input"
          id="new-password"
          minLength={MIN_PASSWORD_LENGTH}
          name="password"
          required
          type="password"
        />
        <span className="small muted" id="new-password-help">
          At least {MIN_PASSWORD_LENGTH} characters. Do not reuse a password from another site.
        </span>
      </label>
      <label className="field" htmlFor="confirm-password">
        Type it again
        <input
          aria-invalid={invalid('confirm')}
          autoComplete="new-password"
          className="input"
          id="confirm-password"
          minLength={MIN_PASSWORD_LENGTH}
          name="confirm"
          required
          type="password"
        />
      </label>
      {state.error ? (
        <p className="notice notice-error" role="alert">
          {state.error}
        </p>
      ) : null}
      <button className="btn btn-primary" disabled={pending} type="submit">
        {pending ? 'Saving…' : 'Save my password'}
      </button>
    </form>
  );
}
