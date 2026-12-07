import 'dart:async';

import 'package:intl/intl.dart';

/// Runs before every test file. The apps default to Swahili; most tests
/// check the English wording, so English is the language under test unless
/// a test switches it (see l10n tests).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Intl.defaultLocale = 'en';
  await testMain();
}
