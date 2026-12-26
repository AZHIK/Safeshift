import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../domain/entities/onboarding_slide.dart';

List<OnboardingSlide> get onboardingSlides => <OnboardingSlide>[
  OnboardingSlide(
    title: tr('Move anything\nin Dar', 'Hamisha chochote\nDar'),
    description: tr(
      'Furniture, appliances, shop stock or a full house move. '
          'Pick a vehicle that fits, with a verified driver.',
      'Samani, vifaa vya nyumbani, mzigo wa duka au kuhama nyumba nzima. '
          'Chagua gari linalofaa, na dereva aliyethibitishwa.',
    ),
    scene: OnboardingScene.route,
  ),
  OnboardingSlide(
    title: tr('Know the price\nbefore you book', 'Jua bei\nkabla ya kuagiza'),
    description: tr(
      'One clear price in TZS, worked out from distance and vehicle. '
          'No bargaining with the driver.',
      'Bei moja wazi kwa TZS, kulingana na umbali na gari. '
          'Hakuna kujadiliana bei na dereva.',
    ),
    scene: OnboardingScene.price,
  ),
  OnboardingSlide(
    title: tr(
      'Track it live,\npay your way',
      'Fuatilia live,\nlipa unavyotaka',
    ),
    description: tr(
      'Watch your goods on the map until they arrive. Pay with M-Pesa, '
          'Mixx by Yas, Airtel Money or cash.',
      'Fuatilia mzigo wako kwenye ramani hadi ufike. Lipa kwa M-Pesa, '
          'Mixx by Yas, Airtel Money au pesa taslimu.',
    ),
    scene: OnboardingScene.track,
  ),
];
