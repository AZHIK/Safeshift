import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../domain/entities/onboarding_slide.dart';

List<OnboardingSlide> get onboardingSlides => <OnboardingSlide>[
  OnboardingSlide(
    title: tr('Move anything in Dar', 'Hamisha chochote Dar'),
    description: tr(
      'Furniture, appliances, shop stock or a full house move. '
          'Book a vehicle that fits, with a verified driver.',
      'Samani, vifaa vya nyumbani, mzigo wa duka au kuhama nyumba nzima. '
          'Agiza gari linalofaa, na dereva aliyethibitishwa.',
    ),
    lottieAsset: 'assets/lottie/truck.lottie',
    accentColor: AppColors.primary,
    badgeLabel: tr('Verified drivers', 'Madereva waliothibitishwa'),
    badgeIcon: Icons.verified_outlined,
    artScale: 1.4,
  ),
  OnboardingSlide(
    title: tr('Know the price first', 'Jua bei kwanza'),
    description: tr(
      'See the price in TZS before you book. No bargaining with the driver.',
      'Ona bei kwa TZS kabla ya kuagiza. Hakuna kujadiliana bei na dereva.',
    ),
    lottieAsset: 'assets/lottie/delivery_bike.lottie',
    accentColor: AppColors.primary,
    badgeLabel: tr('Clear price in TZS', 'Bei wazi kwa TZS'),
    badgeIcon: Icons.receipt_long_outlined,
  ),
  OnboardingSlide(
    title: tr('Track it, pay your way', 'Fuatilia, lipa unavyotaka'),
    description: tr(
      'Follow your goods live on the map. After delivery, pay with M-Pesa, '
          'Mixx by Yas, Airtel Money or cash.',
      'Fuatilia mzigo wako moja kwa moja kwenye ramani. Baada ya kufikishwa, '
          'lipa kwa M-Pesa, Mixx by Yas, Airtel Money au pesa taslimu.',
    ),
    lottieAsset: 'assets/lottie/Global delivery.lottie',
    accentColor: AppColors.primary,
    badgeLabel: tr('Live tracking', 'Ufuatiliaji wa moja kwa moja'),
    badgeIcon: Icons.location_on_outlined,
  ),
];
