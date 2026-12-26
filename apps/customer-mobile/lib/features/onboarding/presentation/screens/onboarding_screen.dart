import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../data/models/onboarding_slide_model.dart';
import '../../providers/onboarding_provider.dart';
import '../widgets/onboarding_page.dart';
import '../widgets/page_indicator.dart';

/// Illustrated introduction to the app.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentIndex = 0;
  double _pageOffset = 0;

  @override
  void initState() {
    super.initState();
    _pageController.addListener(_trackOffset);
  }

  void _trackOffset() {
    if (!_pageController.hasClients) return;
    final page = _pageController.page ?? _currentIndex.toDouble();
    setState(() => _pageOffset = (page - _currentIndex).clamp(-1.0, 1.0));
  }

  @override
  void dispose() {
    _pageController
      ..removeListener(_trackOffset)
      ..dispose();
    super.dispose();
  }

  Future<void> _complete() async {
    await ref.read(onboardingProvider.notifier).completeOnboarding();
    if (mounted) context.go('/login');
  }

  void _continue() {
    if (_currentIndex < onboardingSlides.length - 1) {
      _pageController.animateToPage(
        _currentIndex + 1,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _complete();
    }
  }

  void _back() {
    if (_currentIndex > 0) {
      _pageController.animateToPage(
        _currentIndex - 1,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _currentIndex == onboardingSlides.length - 1;
    return Scaffold(
      backgroundColor: context.colors.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            children: [
              // Top bar: brand (or back) on the left, Skip on the right.
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: _currentIndex > 0
                          ? _OutlineIcon(
                              key: const ValueKey('back'),
                              icon: Icons.arrow_back_rounded,
                              tooltip: tr('Back', 'Rudi'),
                              onTap: _back,
                            )
                          : const _Brand(key: ValueKey('brand')),
                    ),
                    const Spacer(),
                    if (!last)
                      TextButton(
                        onPressed: _complete,
                        style: TextButton.styleFrom(
                          foregroundColor: context.colors.onSurfaceVariant,
                        ),
                        child: Text(tr('Skip', 'Ruka')),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: onboardingSlides.length,
                  onPageChanged: (index) => setState(() {
                    _currentIndex = index;
                    _pageOffset = 0;
                  }),
                  itemBuilder: (context, index) => OnboardingPage(
                    key: ValueKey<int>(index),
                    slide: onboardingSlides[index],
                    index: index,
                    count: onboardingSlides.length,
                    pageOffset: index == _currentIndex ? _pageOffset : 0,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  PageIndicator(
                    currentIndex: _currentIndex,
                    count: onboardingSlides.length,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Full-width, rectangular call to action.
              PrimaryButton(
                label: last
                    ? tr('Get started', 'Anza sasa')
                    : tr('Next', 'Endelea'),
                icon: last ? null : Icons.arrow_forward_rounded,
                onPressed: _continue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.asset(
          'assets/images/logos/app_icon.png',
          width: 32,
          height: 32,
        ),
      ),
      const SizedBox(width: 10),
      Text(
        'SafeShift',
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: context.colors.onSurface,
        ),
      ),
    ],
  );
}

class _OutlineIcon extends StatelessWidget {
  const _OutlineIcon({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: tooltip,
    icon: Icon(icon, size: 22, color: context.colors.onSurface),
    style: IconButton.styleFrom(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: context.colors.outlineVariant),
      ),
    ),
  );
}
