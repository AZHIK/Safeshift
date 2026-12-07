import 'package:safeshift_shared/safeshift_shared.dart' show tr;

// Planned: replace with generated localization via lib/l10n/app_en.arb in a
// later sprint. All user-facing text must move to .arb files.
abstract final class AppStrings {
  static const String appName = 'safeshift';
  static String get tagline =>
      tr('Safe moves, delivered.', 'Usafirishaji salama, umefika.');
  static String get loginTitle => tr('Log in', 'Ingia');
  static String get otpTitle => tr('Verify OTP', 'Thibitisha msimbo');
  static String get homeTitle => tr('Home', 'Mwanzo');
  static String get bookingTitle => tr('Book a move', 'Agiza safari');
  static String get quoteTitle => tr('Your quote', 'Bei yako');
  static String get matchingTitle =>
      tr('Finding your driver', 'Inatafuta dereva wako');
  static String get trackingTitle =>
      tr('Track your move', 'Fuatilia safari yako');
  static String get deliveryTitle =>
      tr('Delivery confirmation', 'Uthibitisho wa kufikisha');
  static String get historyTitle => tr('Trip history', 'Historia ya safari');
  static String get profileTitle => tr('Profile', 'Wasifu');
}
