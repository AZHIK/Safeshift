import { redirect } from 'next/navigation';

import { signOutAction } from '@/app/actions/auth';
import { createClient } from '@/lib/supabase/server';

import { PasswordForm } from './password-form';

export const dynamic = 'force-dynamic';

/**
 * Choose your own password. A new staff member lands here at their first
 * sign-in (the middleware sends them); anyone else can come here to change
 * their password.
 */
export default async function PasswordPage() {
  const client = await createClient();
  const {
    data: { user },
  } = await client.auth.getUser();
  if (!user) redirect('/login');
  const firstTime = user.user_metadata?.must_change_password === true;

  return (
    <main className="login-page">
      <section aria-labelledby="password-title" className="login-card">
        <h1 className="login-title" id="password-title">
          {firstTime ? 'Choose your password' : 'Change your password'}
        </h1>
        <p className="login-sub">
          {firstTime
            ? 'You signed in with a temporary password. Choose your own to continue. Only you will know it.'
            : 'Choose a new password for your console account.'}
        </p>
        <PasswordForm />
        <form action={signOutAction} style={{ marginTop: 16 }}>
          <button className="btn" type="submit">
            Sign out
          </button>
        </form>
      </section>
    </main>
  );
}
