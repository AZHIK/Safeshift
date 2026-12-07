import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

import 'package:safeshift_driver/core/l10n/app_locale.dart';
import 'package:safeshift_driver/core/router/route_guards.dart';

void main() {
  tearDown(() => Intl.defaultLocale = 'en');

  test('Swahili is the default language', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(appLocaleProvider).languageCode, 'sw');
    expect(safeShiftLocales.first.languageCode, 'sw');
  });

  test('previewing a language switches the strings', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final locale = container.read(appLocaleProvider.notifier);

    locale.preview('sw');
    expect(container.read(appLocaleProvider).languageCode, 'sw');
    expect(tr('Continue', 'Endelea'), 'Endelea');

    locale.preview('en');
    expect(container.read(appLocaleProvider).languageCode, 'en');
    expect(tr('Continue', 'Endelea'), 'Continue');
  });

  test('a saved English choice is used at start', () {
    final container = ProviderContainer(
      overrides: [initialLanguageProvider.overrideWithValue('en')],
    );
    addTearDown(container.dispose);
    expect(container.read(appLocaleProvider).languageCode, 'en');
  });

  test('the language step is never redirected', () {
    for (final signedIn in [true, false]) {
      expect(
        authRedirect(
          isAuthenticated: signedIn,
          isInitialized: true,
          isDriverRegistered: true,
          location: '/language',
        ),
        isNull,
      );
    }
  });
}
