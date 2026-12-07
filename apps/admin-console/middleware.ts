import { createServerClient } from '@supabase/ssr';
import { secondFactorVerified } from '@/lib/second-factor';
import { NextResponse, type NextRequest } from 'next/server';

import { supabaseAnonKey, supabaseUrl } from './lib/supabase/config';

export async function middleware(request: NextRequest) {
  let response = NextResponse.next({ request });

  const supabase = createServerClient(supabaseUrl, supabaseAnonKey, {
    cookies: {
      getAll() {
        return request.cookies.getAll();
      },
      setAll(cookiesToSet) {
        cookiesToSet.forEach(({ name, value }) => request.cookies.set(name, value));
        response = NextResponse.next({ request });
        cookiesToSet.forEach(({ name, value, options }) =>
          response.cookies.set(name, value, options),
        );
      },
    },
  });

  // getClaims refreshes an expired session and verifies the access token
  // locally against the project's signing keys, so a page load does not wait
  // on the Auth server. Sign-out and data access are still enforced by Auth
  // and by RLS.
  const { data } = await supabase.auth.getClaims();
  const user = data?.claims ?? null;

  const path = request.nextUrl.pathname;
  const isPublic = path === '/login' || path.startsWith('/trip/');
  if (!user && !isPublic) {
    const url = request.nextUrl.clone();
    url.pathname = '/login';
    url.searchParams.set('next', path);
    return NextResponse.redirect(url);
  }

  if (user && !isPublic && path !== '/mfa') {
    if (!(await secondFactorVerified(supabase, user.aal ?? null))) {
      const target = NextResponse.redirect(new URL('/mfa', request.url));
      for (const cookie of response.cookies.getAll()) target.cookies.set(cookie);
      return target;
    }
    // A staff account created in the console starts with a temporary
    // password. Until its owner chooses their own, /password is the only page.
    if (path !== '/password' && user.user_metadata?.must_change_password === true) {
      const target = NextResponse.redirect(new URL('/password', request.url));
      for (const cookie of response.cookies.getAll()) target.cookies.set(cookie);
      return target;
    }
  }
  return response;
}

export const config = {
  matcher: ['/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|gif|webp)$).*)'],
};
