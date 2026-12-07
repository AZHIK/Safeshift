// Planned: build vehicle class options (pickup, small/medium truck) in the mock
// UI phase. Placeholder widget only.
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

class VehicleClassSelector extends StatelessWidget {
  const VehicleClassSelector({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Text(
        tr(
          'Vehicle selection coming soon',
          'Kuchagua gari kunakuja hivi karibuni',
        ),
      ),
    );
  }
}
