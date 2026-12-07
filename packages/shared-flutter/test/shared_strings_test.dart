import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

void main() {
  tearDown(() => Intl.defaultLocale = null);

  test('Swahili is the default language', () {
    Intl.defaultLocale = null;
    expect(safeShiftLanguageCode, 'sw');
    expect(checkPhone('').error, 'Weka namba ya simu');
    expect(ratingScoreWord(5), 'Bora kabisa');
  });

  test('English follows the chosen locale', () {
    Intl.defaultLocale = 'en';
    expect(safeShiftLanguageCode, 'en');
    expect(checkPhone('').error, 'Enter a phone number');
    expect(ratingTagLabel('on_time'), 'On time');
  });
}
