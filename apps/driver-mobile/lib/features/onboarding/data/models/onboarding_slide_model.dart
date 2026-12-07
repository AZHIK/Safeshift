import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../domain/entities/onboarding_slide.dart';
import '../../../../core/constants/app_colors.dart';

List<OnboardingSlide> get onboardingSlides => <OnboardingSlide>[
  OnboardingSlide(
    title: tr('Drive with SafeShift', 'Endesha na SafeShift'),
    description: tr(
      'Join verified drivers moving people\'s property safely.',
      'Jiunge na madereva waliothibitishwa wanaohamisha mali za watu kwa usalama.',
    ),
    lottieAsset: 'assets/lottie/onboarding_drive.json',
    accentColor: AppColors.primary,
    badgeLabel: tr('Verified drivers', 'Madereva waliothibitishwa'),
    badgeIcon: Icons.verified_rounded,
    glow: const Color(0x552E9BFF),
    artScale: 1.0,
  ),
  OnboardingSlide(
    title: tr('Get Jobs Nearby', 'Pata Kazi Karibu Nawe'),
    description: tr(
      'Go online and receive job requests from customers in your zone.',
      'Ingia mtandaoni upokee maombi ya kazi kutoka kwa wateja wa eneo lako.',
    ),
    lottieAsset: 'assets/lottie/onboarding_jobs.json',
    accentColor: AppColors.lime,
    badgeLabel: tr('Jobs in your zone', 'Kazi katika eneo lako'),
    badgeIcon: Icons.bolt_rounded,
    glow: const Color(0x44C6F135),
  ),
  OnboardingSlide(
    title: tr('Track Your Earnings', 'Fuatilia Mapato Yako'),
    description: tr(
      'See every trip, every fare, and your payout — all in one place.',
      'Ona kila safari, kila nauli, na malipo yako — yote mahali pamoja.',
    ),
    lottieAsset: 'assets/lottie/onboarding_earnings.json',
    accentColor: AppColors.glow,
    badgeLabel: tr('TZS payouts', 'Malipo kwa TZS'),
    badgeIcon: Icons.account_balance_wallet_rounded,
    glow: const Color(0x557ED7FF),
  ),
];
