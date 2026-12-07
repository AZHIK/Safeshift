import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

class MockPaymentMethod {
  const MockPaymentMethod({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
  });

  final String id;
  final String name;
  final IconData icon;
  final Color color;

  Color iconColor(Brightness brightness) => brightness == Brightness.dark
      ? Color.lerp(color, Colors.white, 0.5)!
      : color;
}

List<MockPaymentMethod> get mockPaymentMethods => <MockPaymentMethod>[
  const MockPaymentMethod(
    id: 'mpesa',
    name: 'M-Pesa',
    icon: Icons.phone_android_rounded,
    color: Color(0xFFE53935),
  ),
  const MockPaymentMethod(
    id: 'tigopesa',
    name: 'Tigo Pesa',
    icon: Icons.phone_android_rounded,
    color: Color(0xFF1565C0),
  ),
  const MockPaymentMethod(
    id: 'airtelmoney',
    name: 'Airtel Money',
    icon: Icons.phone_android_rounded,
    color: Color(0xFFC62828),
  ),
  MockPaymentMethod(
    id: 'cash',
    name: tr('Cash', 'Pesa taslimu'),
    icon: Icons.payments_outlined,
    color: const Color(0xFF2E7D32),
  ),
];
