// Phase 8 auth guard. Pure function so it is unit-testable without a router.

/// Pure auth redirect decision used by the customer app router.
///
/// - The router must not redirect until session recovery completes.
/// - Unauthenticated users visiting a protected route go to /login, unless
///   a session still exists ([hasSession]): then the profile just failed to
///   load (e.g. offline) and the user has not signed out.
/// - A session alone also keeps users away from /login, /otp, /onboarding.
/// - Authenticated users visiting /login, /otp, or /onboarding go to /home.
/// - Returns null when navigation is allowed.
String? authRedirect({
  required bool isAuthenticated,
  required bool isInitialized,
  required String location,
  bool hasSession = false,
}) {
  if (!isInitialized) return null;
  // Choosing the language comes first, signed in or not.
  if (location == '/language') return null;

  const publicPaths = <String>['/login', '/otp', '/onboarding'];
  final isPublic = publicPaths.contains(location);

  final signedIn = isAuthenticated || hasSession;
  if (!signedIn && !isPublic) {
    return '/login';
  }
  if (signedIn && isPublic) {
    return '/home';
  }
  return null;
}
