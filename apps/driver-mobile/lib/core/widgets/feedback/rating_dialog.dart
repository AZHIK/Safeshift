import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../constants/app_colors.dart';
import '../../constants/app_sizes.dart';
import '../../theme/text_styles.dart';

class RatingDialog extends StatelessWidget {
  const RatingDialog({
    super.key,
    required this.driverName,
    required this.onRatingSubmitted,
  });
  final String driverName;
  final ValueChanged<int> onRatingSubmitted;

  @override
  Widget build(BuildContext context) {
    var rating = 5;
    return AlertDialog(
      title: Text(tr('Rate your driver', 'Mpe dereva tathmini')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            tr(
              'How was your experience with $driverName?',
              'Ulionaje huduma ya $driverName?',
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSizes.md),
          StatefulBuilder(
            builder: (context, setStars) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List<Widget>.generate(
                5,
                (index) => IconButton(
                  onPressed: () {
                    rating = index + 1;
                    setStars(() {});
                  },
                  color: rating > index
                      ? context.colors.tertiary
                      : context.colors.outlineVariant,
                  icon: const Icon(Icons.star_rounded),
                  iconSize: 36,
                ),
              ),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Skip', 'Ruka')),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            onRatingSubmitted(rating);
          },
          child: Text(tr('Submit', 'Tuma'), style: TextStyles.button),
        ),
      ],
    );
  }
}
