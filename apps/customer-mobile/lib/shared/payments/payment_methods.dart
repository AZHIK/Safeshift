import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

/// Payment choices we support at launch.
///
/// The customer chooses a rail (or cash), never a gateway. The server selects
/// the current country default provider so a provider failover never requires
/// an app release or teaches customers internal provider names.
class PaymentMethod {
  const PaymentMethod({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
    required this.isCash,
  });

  final String id;
  final String name;
  final IconData icon;
  final Color color;
  final bool isCash;

  Color iconColor(Brightness brightness) => brightness == Brightness.dark
      ? Color.lerp(color, Colors.white, 0.5)!
      : color;
}

/// These are payment rails, not payment providers. A configured provider
/// collects the mobile-money request after delivery; cash is recorded only by
/// the assigned driver after they have the fare in hand.
List<PaymentMethod> get paymentMethods => <PaymentMethod>[
  const PaymentMethod(
    id: 'mpesa',
    name: 'M-Pesa',
    icon: Icons.phone_android_rounded,
    color: Color(0xFFE53935),
    isCash: false,
  ),
  const PaymentMethod(
    id: 'tigopesa',
    name: 'Mixx by Yas',
    icon: Icons.phone_android_rounded,
    color: Color(0xFF1565C0),
    isCash: false,
  ),
  const PaymentMethod(
    id: 'airtelmoney',
    name: 'Airtel Money',
    icon: Icons.phone_android_rounded,
    color: Color(0xFFC62828),
    isCash: false,
  ),
  PaymentMethod(
    id: 'cash',
    name: tr('Cash', 'Pesa taslimu'),
    icon: Icons.payments_outlined,
    color: const Color(0xFF2E7D32),
    isCash: true,
  ),
];
