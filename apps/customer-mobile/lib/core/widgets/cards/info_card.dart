import 'package:material_ui/material_ui.dart';

import '../../constants/app_colors.dart';

/// Flat card: white surface, 1px border, the app-wide 8 radius.
/// [selected] switches to a brand-coloured border.
class InfoCard extends StatelessWidget {
  const InfoCard({
    super.key,
    required this.child,
    this.padding = 16,
    this.radius = 8,
    this.selected = false,
  });

  final Widget child;
  final double padding;
  final double radius;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.all(Radius.circular(radius)),
        border: Border.all(
          color: selected
              ? context.colors.primary
              : context.colors.outlineVariant,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: child,
    );
  }
}
