import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_colors.dart';

/// Simple dots showing the current onboarding page.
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
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            width: 8,
            height: 8,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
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
