import 'package:safeshift_shared/safeshift_shared.dart' show tr;

// Planned: replace with generated localization via lib/l10n/app_en.arb in a
// later sprint. All user-facing text must move to .arb files.
abstract final class AppStrings {
  static const String appName = 'SafeShift Driver';
  static String get tagline => tr(
    'Moving people\'s property safely.',
    'Tunahamisha mali za watu kwa usalama.',
  );
  static String get loginTitle =>
      tr('Sign in to drive with SafeShift', 'Ingia ili uendeshe na SafeShift');
  static String get loginSubtitle => tr(
    'We\'ll send you a verification code',
    'Tutakutumia msimbo wa uthibitisho',
  );
  static String get otpTitle => tr('Verify OTP', 'Thibitisha msimbo');
  static String get homeTitle => tr('Home', 'Mwanzo');
  static String get tripsTitle => tr('Your trips', 'Safari zako');
  static String get earningsTitle => tr('Earnings', 'Mapato');
  static String get profileTitle => tr('Profile', 'Wasifu');
  static String get vehicleTitle => tr('Vehicle', 'Gari');
  static String get documentsTitle => tr('Documents', 'Nyaraka');
  static String get ratingsTitle => tr('Ratings', 'Tathmini');
  static String get goOnlineLabel =>
      tr('Go online to receive jobs', 'Ingia mtandaoni upokee kazi');
  static String get offlineLabel => tr('You\'re offline', 'Uko nje ya mtandao');
  static String get onlineLabel => tr('You\'re online', 'Uko mtandaoni');
  static String get searchingLabel =>
      tr('Looking for jobs…', 'Inatafuta kazi…');
  static const String appVersion = 'v0.1.0';
}
