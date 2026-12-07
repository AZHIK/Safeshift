import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

import '../../shared/services/storage_service.dart';
import '../network/supabase_client.dart';

/// Where the chosen language is kept on the device.
const String languageStorageKey = 'app_language';

/// Reads the saved language and makes it active, before the first frame.
///
/// Returns null when the person has not chosen a language yet: the app then
/// runs in Swahili and asks for a choice at the start of onboarding.
Future<String?> loadSavedLanguage({StorageService? storage}) async {
  final saved = await (storage ?? StorageService()).readValue(
    languageStorageKey,
  );
  final chosen = saved == 'en' || saved == 'sw' ? saved : null;
  applyLanguage(chosen ?? safeShiftDefaultLocale.languageCode);
  // Month and day names for both languages.
  await initializeDateFormatting();
  return chosen;
}

/// Makes [code] the language for strings and date or number formats.
void applyLanguage(String code) => Intl.defaultLocale = code;

/// The language in use when the app started; main() overrides it.
final initialLanguageProvider = Provider<String>(
  (ref) => safeShiftDefaultLocale.languageCode,
);

/// The app language. Swahili unless the person chose English.
final appLocaleProvider = NotifierProvider<AppLocale, Locale>(AppLocale.new);

class AppLocale extends Notifier<Locale> {
  @override
  Locale build() => Locale(ref.read(initialLanguageProvider));

  /// Shows the app in [code] without saving it, while the person is still
  /// choosing.
  void preview(String code) {
    applyLanguage(code);
    state = Locale(code);
  }

  /// Switches the app to [code] ('sw' or 'en') and remembers the choice on
  /// the device and, when signed in, on the profile.
  Future<void> choose(String code) async {
    applyLanguage(code);
    state = Locale(code);
    await StorageService().writeValue(languageStorageKey, code);
    unawaited(saveProfileLanguage(ref.read(supabaseProvider), code));
  }
}
