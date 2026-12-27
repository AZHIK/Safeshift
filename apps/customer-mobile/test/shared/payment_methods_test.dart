import 'package:flutter_test/flutter_test.dart';

import 'package:safeshift_customer/shared/payments/payment_methods.dart';

void main() {
  test('only mobile money and cash are offered', () {
    expect(paymentMethods.map((m) => m.id), ['mobile_money', 'cash']);
  });

  test('jobs booked with a network read as mobile money', () {
    for (final old in ['mpesa', 'tigopesa', 'airtelmoney', 'halopesa']) {
      expect(paymentMethodFor(old).id, 'mobile_money');
    }
    expect(paymentMethodFor('cash').isCash, isTrue);
    expect(paymentMethodLabel(null), 'Mobile money');
  });

  test('any Tanzanian mobile number is accepted, on any network', () {
    // Vodacom, Yas (Tigo), Airtel, Halotel, in local and international form.
    for (final input in [
      '0754 123 456',
      '0655123456',
      '+255 688 123 456',
      '255621123456',
      '0712345678',
    ]) {
      final result = checkMobileMoneyPhone(input);
      expect(result.error, isNull, reason: input);
      expect(result.phone, startsWith('255'), reason: input);
      expect(result.phone, hasLength(12), reason: input);
    }
    expect(checkMobileMoneyPhone('0754 123 456').phone, '255754123456');
  });

  test('foreign, landline and malformed numbers are refused', () {
    for (final input in ['+254712345678', '0222123456', '07541', '', 'abc']) {
      expect(checkMobileMoneyPhone(input).phone, isNull, reason: input);
      expect(checkMobileMoneyPhone(input).error, isNotNull, reason: input);
    }
  });
}
