import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';

class TripStatusStepper extends StatelessWidget {
  const TripStatusStepper({super.key, required this.currentStep});
  final int currentStep;

  static List<String> get _labels => <String>[
    tr('Heading to Pickup', 'Kuelekea Kuchukua'),
    tr('At pickup', 'Mahali pa kuchukua'),
    tr('Cargo verified', 'Mzigo umethibitishwa'),
    tr('Loading', 'Inapakia'),
    tr('In Transit', 'Safarini'),
    tr('At destination', 'Imefika unakoenda'),
    tr('Delivered', 'Imefikishwa'),
  ];

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: <Widget>[
        for (var index = 0; index < _labels.length; index++) ...<Widget>[
          SizedBox(
            width: 66,
            child: Column(
              children: <Widget>[
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: index < currentStep
                        ? context.colors.secondary
                        : index == currentStep
                        ? context.colors.primary
                        : Theme.of(context).scaffoldBackgroundColor,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: index <= currentStep
                          ? Colors.transparent
                          : context.colors.outlineVariant,
                    ),
                  ),
                  child: Icon(
                    index < currentStep ? Icons.check_rounded : _iconFor(index),
                    color: index < currentStep
                        ? context.colors.onSecondary
                        : index == currentStep
                        ? context.colors.onPrimary
                        : context.colors.onSurfaceVariant,
                    size: 15,
                  ),
                ),
                const SizedBox(height: AppSizes.xs),
                Text(
                  _labels[index],
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.15,
                    color: index <= currentStep
                        ? context.colors.onSurface
                        : context.colors.onSurfaceVariant,
                    fontWeight: index == currentStep
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          if (index < _labels.length - 1)
            Container(
              width: 18,
              height: 2,
              margin: const EdgeInsets.only(bottom: 18),
              color: index < currentStep
                  ? context.colors.secondary
                  : context.colors.outlineVariant,
            ),
        ],
      ],
    ),
  );

  IconData _iconFor(int index) => switch (index) {
    0 => Icons.directions_car_rounded,
    1 => Icons.place_rounded,
    2 => Icons.inventory_2_rounded,
    3 => Icons.inventory_rounded,
    4 => Icons.local_shipping_rounded,
    5 => Icons.place_rounded,
    _ => Icons.check_rounded,
  };
}
