import 'package:material_ui/material_ui.dart';

/// SafeShift brand palette shared by the customer and driver apps.
abstract final class SafeShiftColors {
  static const Color primary = Color(0xFF0050F0); // matches the app icon
  static const Color primaryDark = Color(0xFF0042C7);
  static const Color primaryDeep = Color(0xFF1F2937);
  static const Color primaryLight = Color(0xFFE6EEFF);
  static const Color glow = Color(0xFF7ED7FF);
  static const Color secondary = Color(0xFFFF8F00);
  static const Color lime = Color(0xFFC6F135);
  static const Color background = Color(0xFFF6F7F9);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color error = Color(0xFFD32F2F);
  static const Color success = Color(0xFF15803D);
  static const Color warning = Color(0xFFB45309);
  static const Color textPrimary = Color(0xFF111827);
  static const Color textSecondary = Color(0xFF4B5563);
  static const Color textDisabled = Color(0xFF9CA3AF);
  static const Color divider = Color(0xFFE5E7EB);
  static const Color transparent = Color(0x00000000);

  /// Deprecated look: the customer app uses solid [primary] instead.
  static const LinearGradient brandGradient = LinearGradient(
    colors: [Color(0xFF0956B7), Color(0xFF1468B8)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient heroGradient = LinearGradient(
    colors: [primaryDeep, Color(0xFF7A8DA3), primary],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const List<BoxShadow> glowShadow = [
    BoxShadow(color: Color(0x662E9BFF), blurRadius: 24, offset: Offset(0, 8)),
  ];

  /// Subtle lift for floating elements (map buttons, sheets). Flat cards
  /// use a 1px border instead of a shadow.
  static const List<BoxShadow> cardShadow = [
    BoxShadow(color: Color(0x0F111827), blurRadius: 8, offset: Offset(0, 2)),
  ];
}

/// Consistent spacing scale for padding, gaps, and margins.
abstract final class SafeShiftSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
}

/// Shared corner radius. Every component (buttons, inputs, chips, cards,
/// sheets, dialogs) uses the same [base] radius so the UI stays consistent.
/// [pill] is only for true circles such as dots and avatars.
abstract final class SafeShiftRadii {
  static const double base = 8;
  static const double sm = base;
  static const double md = base;
  static const double lg = base;
  static const double pill = 999;
}

/// Color roles from the nearest Material theme, including during theme changes.
extension SafeShiftThemeContext on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
}
