import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../domain/entities/onboarding_slide.dart';
import '../../../../core/constants/app_colors.dart';

List<OnboardingSlide> get onboardingSlides => <OnboardingSlide>[
  OnboardingSlide(
    title: tr('Drive with SafeShift', 'Endesha na SafeShift'),
    description: tr(
      'Move goods for customers across Dar es Salaam.',
      'Safirisha mizigo ya wateja ndani ya Dar es Salaam.',
    ),
    lottieAsset: 'assets/lottie/onboarding_drive.json',
    accentColor: AppColors.primary,
    badgeLabel: tr('Verified drivers', 'Madereva waliothibitishwa'),
    badgeIcon: Icons.verified_outlined,
  ),
  OnboardingSlide(
    title: tr('Get jobs nearby', 'Pata kazi karibu nawe'),
    description: tr(
      'Go online and receive move requests near you.',
      'Ingia mtandaoni upokee maombi ya kazi karibu nawe.',
    ),
    lottieAsset: 'assets/lottie/onboarding_jobs.json',
    accentColor: AppColors.primary,
    badgeLabel: tr('Jobs near you', 'Kazi karibu nawe'),
    badgeIcon: Icons.location_on_outlined,
  ),
  OnboardingSlide(
    title: tr('Track your earnings', 'Fuatilia mapato yako'),
    description: tr(
      'See every trip and what you earned, in one place.',
      'Ona kila safari na ulichopata, mahali pamoja.',
    ),
    lottieAsset: 'assets/lottie/onboarding_earnings.json',
    accentColor: AppColors.primary,
    badgeLabel: tr('Paid in TZS', 'Malipo kwa TZS'),
    badgeIcon: Icons.account_balance_wallet_outlined,
  ),
];
