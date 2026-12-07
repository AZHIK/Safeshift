import { secondFactorVerified } from './second-factor';
import { cache } from 'react';
import { redirect } from 'next/navigation';

import { createClient } from './supabase/server';

export type AdminSession = {
  userId: string;
  email: string | null;
  name: string;
  role: string;
};

export const getAdminSession = cache(async (): Promise<AdminSession | null> => {
  const supabase = await createClient();
  // Verified locally against the project's signing keys (no Auth server
  // round trip); middleware has already refreshed the session.
  const { data } = await supabase.auth.getClaims();
  const claims = data?.claims;
  if (!claims?.sub) return null;
  const userEmail = typeof claims.email === 'string' && claims.email ? claims.email : null;

  // One parallel round trip for everything the console frame needs.
  const [{ data: role, error }, { data: profile }, verified] = await Promise.all([
    supabase.rpc('admin_console_role'),
    supabase
      .from('profiles')
      .select('full_name, display_name, email')
      .eq('id', claims.sub)
      .maybeSingle(),
    secondFactorVerified(supabase, claims.aal ?? null),
  ]);
  if (error || !role) return null;
  if (!verified) redirect('/mfa');

  return {
    userId: claims.sub,
    email: profile?.email ?? userEmail,
    name: profile?.full_name ?? profile?.display_name ?? userEmail ?? 'Admin',
    role: String(role),
  };
});
