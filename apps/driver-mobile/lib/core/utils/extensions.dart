// Planned: add currency (TZS) and distance formatting extensions in a later
// sprint.
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

extension BuildContextX on BuildContext {
  ThemeData get theme => Theme.of(this);
  TextTheme get textTheme => Theme.of(this).textTheme;
  Size get screenSize => MediaQuery.sizeOf(this);
  double get screenWidth => MediaQuery.sizeOf(this).width;
  double get screenHeight => MediaQuery.sizeOf(this).height;
}

extension StringX on String {
  String capitalize() {
    if (isEmpty) {
      return this;
    }
    return '${this[0].toUpperCase()}${substring(1)}';
  }

  bool get isPhone => trim().length >= 9;
}

extension DateTimeX on DateTime {
  String formatShort() {
    return DateFormat('dd MMM yyyy').format(this);
  }

  String formatRelative() {
    final diff = DateTime.now().difference(this);
    if (diff.inDays > 0) {
      return tr('${diff.inDays}d ago', 'siku ${diff.inDays} zilizopita');
    }
    if (diff.inHours > 0) {
      return tr('${diff.inHours}h ago', 'saa ${diff.inHours} zilizopita');
    }
    if (diff.inMinutes > 0) {
      return tr(
        '${diff.inMinutes}m ago',
        'dakika ${diff.inMinutes} zilizopita',
      );
    }
    return tr('Just now', 'Sasa hivi');
  }
}
