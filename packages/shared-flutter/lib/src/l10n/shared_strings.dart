import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

/// The languages the SafeShift apps ship in, default first.
const List<Locale> safeShiftLocales = <Locale>[Locale('sw'), Locale('en')];

/// Swahili is the default language of every SafeShift app.
const Locale safeShiftDefaultLocale = Locale('sw');

/// The active language code ('sw' or 'en').
///
/// The apps keep `Intl.defaultLocale` in step with the language the person
/// chose, so code without a [BuildContext] (validators, models) and the date
/// and number formatters follow it too.
String get safeShiftLanguageCode {
  final code = Intl.defaultLocale;
  if (code == null || code.isEmpty) return safeShiftDefaultLocale.languageCode;
  return code.toLowerCase().startsWith('en') ? 'en' : 'sw';
}

/// Picks the wording for the active language: [en] for English, [sw] for
/// Swahili.
///
/// Reads the language the person chose (see [safeShiftLanguageCode]). The
/// apps rebuild their screens when the language changes, so a widget that
/// calls this in `build` always shows the current language.
String tr(String en, String sw) => safeShiftLanguageCode == 'en' ? en : sw;

/// Strings owned by the shared package, in English and Swahili.
@immutable
class SharedStrings {
  const SharedStrings._(this.languageCode);

  final String languageCode;

  /// Strings for the active language. Prefer [of] inside widgets so they
  /// rebuild when the language changes.
  static SharedStrings get current => SharedStrings._(safeShiftLanguageCode);

  /// Strings for the language of [context]'s nearest [Localizations].
  static SharedStrings of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    if (locale == null) return current;
    return SharedStrings._(locale.languageCode == 'en' ? 'en' : 'sw');
  }

  bool get _sw => languageCode != 'en';
  String _t(String en, String sw) => _sw ? sw : en;

  // Catalogue.
  String get noVehiclesTitle =>
      _t('No vehicles available yet', 'Bado hakuna magari');
  String get noCargoTitle =>
      _t('No cargo types available yet', 'Bado hakuna aina za mizigo');
  String get noVehiclesBody => _t(
    'No vehicle categories are published for your market yet. Please check back shortly.',
    'Bado hakuna aina za magari zilizochapishwa kwa eneo lako. Tafadhali angalia tena baadaye.',
  );
  String get noCargoBody => _t(
    'No cargo types are published for your market yet. '
        'You can still book a vehicle and describe the load in the notes.',
    'Bado hakuna aina za mizigo zilizochapishwa kwa eneo lako. '
        'Bado unaweza kuagiza gari na kueleza mzigo kwenye maelezo.',
  );
  String capacityTonnes(int tonnes) =>
      _t('Up to $tonnes tonne${tonnes >= 2 ? 's' : ''}', 'Hadi tani $tonnes');
  String capacityKg(int kg) => _t('Up to $kg kg', 'Hadi kilo $kg');

  // Phone numbers.
  String get phoneNumber => _t('Phone number', 'Namba ya simu');
  String get phoneEmpty => _t('Enter a phone number', 'Weka namba ya simu');
  String get phoneDigitsOnly => _t(
    'Use digits only, with an optional +',
    'Tumia tarakimu tu, unaweza kuanza na +',
  );
  String get phoneUnknownCountry => _t(
    'Unknown country code. Start with + and the country code',
    'Msimbo wa nchi haujulikani. Anza na + na msimbo wa nchi',
  );
  String get phoneInvalid =>
      _t('Enter a valid phone number', 'Weka namba ya simu sahihi');
  String get phoneHomeCountry => _t('Tanzanian', 'Tanzania');
  String phoneWrongLength(String country) => _t(
    'This $country number has the wrong number of digits',
    'Namba hii ya $country ina idadi isiyo sahihi ya tarakimu',
  );
  String get phoneNotMobile => _t(
    'Enter a mobile number that can receive SMS',
    'Weka namba ya simu ya mkononi inayoweza kupokea SMS',
  );
  String phoneNotValidFor(String country) => _t(
    'This is not a valid $country number',
    'Hii si namba sahihi ya $country',
  );

  // Sign-in.
  String get continueWithGoogle =>
      _t('Continue with Google', 'Endelea na Google');

  // Inbox.
  String get inbox => _t('Inbox', 'Ujumbe');
  String get openInbox => _t('Open inbox', 'Fungua ujumbe');
  String get inboxLoadFailed =>
      _t('Could not load messages.', 'Imeshindikana kupakia ujumbe.');
  String get inboxEmpty => _t('No messages yet.', 'Bado hakuna ujumbe.');
  String get inboxMarkReadFailed => _t(
    'Could not mark this message as read.',
    'Imeshindikana kuweka ujumbe huu kama umesomwa.',
  );

  // Ratings.
  String get ratingSendFailed => _t(
    'Could not send your rating. Try again.',
    'Imeshindikana kutuma tathmini yako. Jaribu tena.',
  );
  String stars(int count) =>
      _t('$count star${count == 1 ? '' : 's'}', 'Nyota $count');
  String ratingWentWell(String word) =>
      _t('$word! What went well?', '$word! Nini kilienda vizuri?');
  String ratingWentWrong(String word) =>
      _t('$word. What went wrong?', '$word. Nini hakikwenda vizuri?');
  String get ratingCommentHint =>
      _t('Anything else? (optional)', 'Kuna jingine? (si lazima)');
  String get addComment => _t('Add a comment', 'Ongeza maoni');
  String get updateRating => _t('Update rating', 'Sasisha tathmini');
  String get submitRating => _t('Submit rating', 'Tuma tathmini');
  String get ratingsAnonymous =>
      _t('Ratings are anonymous.', 'Tathmini hazionyeshi jina lako.');
  String get ratingThanks =>
      _t('Thanks for your rating', 'Asante kwa tathmini yako');
  String get editRating => _t('Edit rating', 'Badilisha tathmini');

  String ratingScoreWord(int score) => switch (score) {
    1 => _t('Terrible', 'Mbaya sana'),
    2 => _t('Bad', 'Mbaya'),
    3 => _t('Okay', 'Sawa'),
    4 => _t('Good', 'Nzuri'),
    5 => _t('Excellent', 'Bora kabisa'),
    _ => '',
  };

  /// Wording for a rating quick-tag code, or null when the code is unknown.
  String? ratingTag(String code) => switch (code) {
    'on_time' => _t('On time', 'Kwa wakati'),
    'careful_handling' => _t('Careful with items', 'Makini na mizigo'),
    'friendly' => _t('Friendly', 'Mkarimu'),
    'clean_vehicle' => _t('Clean vehicle', 'Gari safi'),
    'good_route' => _t('Good route', 'Njia nzuri'),
    'late' => _t('Late', 'Alichelewa'),
    'rough_handling' => _t('Rough handling', 'Hakuwa makini na mizigo'),
    'vehicle_condition' => _t('Vehicle condition', 'Hali ya gari'),
    'poor_route' => _t('Poor route', 'Njia mbaya'),
    'damaged_items' => _t('Items damaged', 'Mizigo iliharibika'),
    'ready_on_time' => _t('Ready on time', 'Alikuwa tayari kwa wakati'),
    'clear_directions' => _t('Clear directions', 'Maelekezo yalikuwa wazi'),
    'helped_loading' => _t('Helped loading', 'Alisaidia kupakia'),
    'polite' => _t('Polite', 'Mwenye adabu'),
    'accurate_cargo' => _t('Cargo as described', 'Mzigo kama ulivyoelezwa'),
    'kept_waiting' => _t('Kept me waiting', 'Alinisubirisha'),
    'cargo_not_as_described' => _t(
      'Cargo not as described',
      'Mzigo si kama ulivyoelezwa',
    ),
    'hard_to_reach' => _t('Hard to reach', 'Vigumu kumpata'),
    'unsafe_loading' => _t('Unsafe loading', 'Upakiaji usio salama'),
    'rude' => _t('Rude', 'Mkorofi'),
    _ => null,
  };

  // Languages, for the pickers in both apps.
  String get languageSwahili => 'Kiswahili';
  String get languageEnglish => 'English';
}

/// A readable label for a server code such as `in_review` or `fare_dispute`,
/// in the active language. Codes without a Swahili wording are shown as
/// title-cased English ("Some New Code").
String codeLabel(Object? code) {
  final text = (code ?? '').toString();
  if (text.isEmpty) return tr('Unknown', 'Haijulikani');
  final sw = _swCodeLabels[text];
  final en = text
      .split('_')
      .map((p) => p.isEmpty ? p : '${p[0].toUpperCase()}${p.substring(1)}')
      .join(' ');
  return sw == null ? en : tr(en, sw);
}

const Map<String, String> _swCodeLabels = <String, String>{
  // Statuses.
  'open': 'Wazi',
  'pending': 'Inasubiri',
  'received': 'Imepokelewa',
  'requested': 'Imeombwa',
  'processing': 'Inashughulikiwa',
  'in_progress': 'Inaendelea',
  'in_review': 'Inakaguliwa',
  'identity_verifying': 'Inathibitisha utambulisho',
  'waiting_customer': 'Inasubiri mteja',
  'resolved': 'Imetatuliwa',
  'resolved_customer': 'Imetatuliwa kwa mteja',
  'resolved_driver': 'Imetatuliwa kwa dereva',
  'resolved_split': 'Imetatuliwa kwa kugawana',
  'dismissed': 'Imetupiliwa mbali',
  'escalated': 'Imepandishwa',
  'closed': 'Imefungwa',
  'completed': 'Imekamilika',
  'partially_completed': 'Imekamilika kwa sehemu',
  'succeeded': 'Imefanikiwa',
  'failed': 'Imeshindikana',
  'approved': 'Imeidhinishwa',
  'rejected': 'Imekataliwa',
  'expired': 'Imeisha muda',
  'cancelled': 'Imeghairiwa',
  'active': 'Inatumika',
  'paused': 'Imesitishwa',
  // Job statuses.
  'quoted': 'Bei imetolewa',
  'matched': 'Imepata dereva',
  'accepted': 'Imekubaliwa',
  'heading_to_pickup': 'Kuelekea kuchukua',
  'arrived': 'Amefika',
  'cargo_verified': 'Mzigo umethibitishwa',
  'loading': 'Inapakia',
  'in_transit': 'Safarini',
  'arrived_destination': 'Amefika unakoenda',
  'delivered': 'Imefikishwa',
  'disputed': 'Ina lalamiko',
  // Privacy requests.
  'export': 'Nakala ya data',
  'delete': 'Kufuta akaunti',
  'rectify': 'Kurekebisha data',
  'restrict_processing': 'Kuzuia matumizi ya data',
  // Dispute types.
  'damage': 'Uharibifu',
  'loss': 'Upotevu',
  'delay': 'Kuchelewa',
  'rude_behavior': 'Tabia mbaya',
  'fare_dispute': 'Lalamiko la nauli',
  'no_show': 'Hakufika',
  'safety': 'Usalama',
  'other': 'Mengineyo',
  // Notification categories and channels.
  'job_updates': 'Taarifa za kazi',
  'payment': 'Malipo',
  'promotions': 'Matangazo',
  'safety_alerts': 'Tahadhari za usalama',
  'chat': 'Mazungumzo',
  'system': 'Mfumo',
  'push': 'Arifa za programu',
  'sms': 'SMS',
  'email': 'Barua pepe',
};
