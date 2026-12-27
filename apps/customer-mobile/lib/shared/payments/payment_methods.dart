import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show checkPhone, tr;

/// Payment choices: mobile money or cash.
///
/// Mobile money works on every Tanzanian network (Snippe collects using only
/// the phone number), so the customer never picks a network.
class PaymentMethod {
  const PaymentMethod({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
    required this.isCash,
  });

  /// The `public.payment_method` value stored on the job.
  final String id;
  final String name;
  final IconData icon;
  final Color color;
  final bool isCash;

  Color iconColor(Brightness brightness) => brightness == Brightness.dark
      ? Color.lerp(color, Colors.white, 0.5)!
      : color;
}

PaymentMethod get mobileMoney => PaymentMethod(
  id: 'mobile_money',
  name: tr('Mobile money', 'Lipa kwa simu'),
  icon: Icons.phone_android_rounded,
  color: const Color(0xFF1565C0),
  isCash: false,
);

PaymentMethod get cashPayment => PaymentMethod(
  id: 'cash',
  name: tr('Cash', 'Pesa taslimu'),
  icon: Icons.payments_outlined,
  color: const Color(0xFF2E7D32),
  isCash: true,
);

/// Mobile money is collected after delivery, once the final total is known;
/// cash is recorded only by the assigned driver after they have the fare.
List<PaymentMethod> get paymentMethods => [mobileMoney, cashPayment];

/// The method for a stored `payment_method` value. Jobs booked before the
/// network choice was removed (mpesa, tigopesa, ...) read as mobile money.
PaymentMethod paymentMethodFor(String? id) =>
    id == 'cash' ? cashPayment : mobileMoney;

/// Customer-facing name for a stored `payment_method` value.
String paymentMethodLabel(String? id) => paymentMethodFor(id).name;

/// Checks a mobile-money number: any Tanzanian mobile number, on any
/// network. Returns it as 255XXXXXXXXX, or an error to show.
({String? phone, String? error}) checkMobileMoneyPhone(String input) {
  final check = checkPhone(input);
  if (!check.isValid) return (phone: null, error: check.error);
  if (check.isoCode != 'TZ') {
    return (
      phone: null,
      error: tr(
        'Use a Tanzanian mobile number.',
        'Tumia namba ya simu ya Tanzania.',
      ),
    );
  }
  return (phone: check.e164!.replaceFirst('+', ''), error: null);
}
