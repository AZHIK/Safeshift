import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../domain/entities/onboarding_slide.dart';

List<OnboardingSlide> get onboardingSlides => <OnboardingSlide>[
  OnboardingSlide(
    title: tr('Welcome to safeshift', 'Karibu safeshift'),
    description: tr(
      'Moving people\'s property safely — verified drivers, right from your phone.',
      'Tunahamisha mali za watu kwa usalama — madereva waliothibitishwa, moja kwa moja kutoka kwenye simu yako.',
    ),
    lottieAsset: 'assets/lottie/truck.lottie',
    accentColor: AppColors.primary,
    badgeLabel: tr('Verified drivers', 'Madereva waliothibitishwa'),
    badgeIcon: Icons.verified_rounded,
    glow: const Color(0x552E9BFF),
    artScale: 1.4,
  ),
  OnboardingSlide(
    title: tr('Book in Seconds', 'Agiza kwa Sekunde'),
    description: tr(
      'Pickup + destination, parcel details, vehicle — one transparent TZS quote. No haggling.',
      'Mahali pa kuchukua + unakoenda, maelezo ya mzigo, gari — bei moja wazi kwa TZS. Hakuna kujadiliana.',
    ),
    lottieAsset: 'assets/lottie/delivery_bike.lottie',
    accentColor: AppColors.lime,
    badgeLabel: tr('TZS 45,000 instant quote', 'Bei ya papo hapo TZS 45,000'),
    badgeIcon: Icons.bolt_rounded,
    glow: const Color(0x44C6F135),
  ),
  OnboardingSlide(
    title: tr('Track Every Move', 'Fuatilia Kila Safari'),
    description: tr(
      'Live map, M-Pesa / cash / card (mock), digital proof of delivery and claims protection.',
      'Ramani ya moja kwa moja, M-Pesa / pesa taslimu / kadi (majaribio), uthibitisho wa kidijitali wa kufikishwa na ulinzi wa madai.',
    ),
    lottieAsset: 'assets/lottie/Global delivery.lottie',
    accentColor: AppColors.glow,
    badgeLabel: tr('Live tracking', 'Ufuatiliaji wa moja kwa moja'),
    badgeIcon: Icons.radar_rounded,
    glow: const Color(0x557ED7FF),
  ),
];
