import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'package:safeshift_customer/core/l10n/app_locale.dart';
import 'package:safeshift_customer/features/onboarding/presentation/screens/language_screen.dart';

void main() {
  tearDown(() => Intl.defaultLocale = 'en');

  testWidgets('starts in Swahili and switches to English when tapped', (
    tester,
  ) async {
    Intl.defaultLocale = 'sw';
    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (context, ref, _) => MaterialApp(
            locale: ref.watch(appLocaleProvider),
            home: const LanguageScreen(),
          ),
        ),
      ),
    );

    expect(find.text('Chagua lugha yako'), findsOneWidget);
    expect(find.text('Endelea'), findsOneWidget);

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();

    expect(find.text('Choose your language'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
  });
}
