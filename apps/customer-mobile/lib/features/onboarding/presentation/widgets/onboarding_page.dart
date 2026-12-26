import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/text_styles.dart';
import '../../domain/entities/onboarding_slide.dart';
import 'animated_text_reveal.dart';
import 'onboarding_scenes.dart';

/// One slide: an app preview on top, a left-aligned headline below.
/// [pageOffset] gives the preview a light parallax while swiping.
class OnboardingPage extends StatelessWidget {
  const OnboardingPage({
    super.key,
    required this.slide,
    required this.index,
    required this.count,
    this.pageOffset = 0,
  });

  final OnboardingSlide slide;
  final int index;
  final int count;
  final double pageOffset;

  @override
  Widget build(BuildContext context) {
    final parallax = (pageOffset * 24).clamp(-24.0, 24.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Transform.translate(
            offset: Offset(parallax, 0),
            child: OnboardingSceneView(scene: slide.scene),
          ),
        ),
        const SizedBox(height: 28),
        AnimatedTextReveal(
          child: Text(
            '${(index + 1).toString().padLeft(2, '0')} / '
            '${count.toString().padLeft(2, '0')}',
            style: TextStyles.overline.copyWith(
              color: context.colors.primary,
              letterSpacing: 1.2,
            ),
          ),
        ),
        const SizedBox(height: 8),
        AnimatedTextReveal(
          delay: const Duration(milliseconds: 80),
          child: Text(
            slide.title,
            style: TextStyles.display.copyWith(
              fontSize: 30,
              height: 1.15,
              letterSpacing: -0.6,
              color: context.colors.onSurface,
            ),
          ),
        ),
        const SizedBox(height: 10),
        AnimatedTextReveal(
          delay: const Duration(milliseconds: 160),
          child: Text(
            slide.description,
            style: TextStyles.body.copyWith(
              fontSize: 15,
              height: 1.5,
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
