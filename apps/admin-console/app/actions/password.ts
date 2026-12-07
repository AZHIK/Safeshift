'use server';

import { redirect } from 'next/navigation';

import { MIN_PASSWORD_LENGTH } from '@/lib/password';
import { createClient } from '@/lib/supabase/server';

export type PasswordState = { error: string | null; field?: 'password' | 'confirm' };

/**
 * Sets the signed-in person's own password and clears the "temporary
 * password" flag in the same call, so the two can never disagree.
 */
export async function changePasswordAction(
  _previous: PasswordState,
  formData: FormData,
): Promise<PasswordState> {
  const password = String(formData.get('password') ?? '');
  const confirm = String(formData.get('confirm') ?? '');

  if (password.length < MIN_PASSWORD_LENGTH) {
    return {
      error: `Use at least ${MIN_PASSWORD_LENGTH} characters. A short sentence is easy to remember.`,
      field: 'password',
    };
  }
  if (password !== confirm) {
    return {
      error: 'The two passwords are not the same. Type the new password again.',
      field: 'confirm',
    };
  }

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect('/login');

  const { error } = await supabase.auth.updateUser({
    password,
    data: { must_change_password: false },
  });
  if (!error) {
    // The console reads must_change_password from the access token, so issue
    // a fresh token that no longer carries the old flag.
    await supabase.auth.refreshSession();
  }
  if (error) {
    const same = /different|same/i.test(error.message);
    return {
      error: same
        ? 'Choose a password that is different from the temporary one.'
        : `Your password was not changed: ${error.message}`,
      field: 'password',
    };
  }

  redirect('/dashboard?ok=Your password is changed.');
}
