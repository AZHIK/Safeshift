/// Which app preview a slide shows.
enum OnboardingScene { route, price, track }

class OnboardingSlide {
  const OnboardingSlide({
    required this.title,
    required this.description,
    required this.scene,
  });

  final String title;
  final String description;
  final OnboardingScene scene;
}
