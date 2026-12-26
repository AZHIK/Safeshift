import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_colors.dart';

/// Page dots; the current one stretches into a short bar.
class PageIndicator extends StatelessWidget {
  const PageIndicator({super.key, required this.currentIndex, this.count = 3});

  final int currentIndex;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Page ${currentIndex + 1} of $count',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(count, (index) {
          final active = index == currentIndex;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            width: active ? 22 : 8,
            height: 8,
            margin: const EdgeInsets.only(right: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              color: active
                  ? context.colors.primary
                  : context.colors.outlineVariant,
            ),
          );
        }),
      ),
    );
  }
}
