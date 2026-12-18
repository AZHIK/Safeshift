// App type scale. Poppins (see pubspec.yaml).
//
// One scale, two main weights (400 / 600, 700 for large titles and prices).
// Smallest text is 12 so everything stays readable outdoors.
import 'package:material_ui/material_ui.dart';

/// App text styles. Uses the Poppins font family (see pubspec.yaml).
abstract final class TextStyles {
  static const String fontFamily = 'Poppins';

  /// Large screen titles.
  static const TextStyle display = TextStyle(
    fontFamily: fontFamily,
    fontSize: 26,
    fontWeight: FontWeight.w700,
    height: 32 / 26,
    letterSpacing: -0.4,
  );

  /// Section and sheet titles.
  static const TextStyle headline = TextStyle(
    fontFamily: fontFamily,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 26 / 20,
    letterSpacing: -0.2,
  );

  /// Card titles, list item titles, prices.
  static const TextStyle title = TextStyle(
    fontFamily: fontFamily,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 20 / 15,
    letterSpacing: 0,
  );

  static const TextStyle body = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 20 / 14,
  );

  /// Secondary info: addresses, timestamps, helper text.
  static const TextStyle caption = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 16 / 12,
  );

  /// Small uppercase-style section labels.
  static const TextStyle overline = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.4,
  );

  static const TextStyle button = TextStyle(
    fontFamily: fontFamily,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.25,
    letterSpacing: 0,
  );
}
