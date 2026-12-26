// Phase 8 driver auth + registration guard. Pure function for unit tests.

/// Pure auth + driver-registration redirect decision.
///
/// - The router must not redirect until session recovery completes.
/// - Unauthenticated users visiting a protected route go to /login, unless
///   a session still exists ([hasSession]): the profile just failed to load
///   (e.g. offline) and the driver has not signed out. Registration is then
///   unknown, so no registration redirect happens either.
/// - Authenticated users without a drivers row, or whose documents are not all
///   on file, go to /driver-onboarding.
/// - Registered drivers visiting /login, /otp, /onboarding, or
///   /driver-onboarding go to /home.
String? authRedirect({
  required bool isAuthenticated,
  required bool isInitialized,
  required bool isDriverRegistered,
  required String location,
  bool hasSession = false,
}) {
  if (!isInitialized) return null;
  // Choosing the language comes first, signed in or not.
  if (location == '/language') return null;

  const publicPaths = <String>['/login', '/otp', '/onboarding'];
  const onboardingPath = '/driver-onboarding';

  final isPublic = publicPaths.contains(location);
  final isOnboarding = location == onboardingPath;

  if (!isAuthenticated) {
    if (!hasSession) return isPublic ? null : '/login';
    // Signed in, profile not loaded: keep them off sign-in screens only.
    return isPublic ? '/home' : null;
  }
  if (isAuthenticated && isPublic) {
    return isDriverRegistered ? '/home' : onboardingPath;
  }
  if (isAuthenticated && !isDriverRegistered && !isOnboarding) {
    return onboardingPath;
  }
  if (isAuthenticated && isDriverRegistered && isOnboarding) {
    return '/home';
  }
  return null;
}
