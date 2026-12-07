// Planned: build pickup/destination inputs with map autocomplete in the mock UI
// phase. Placeholder widget only.
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

class LocationInputCard extends StatelessWidget {
  const LocationInputCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Text(
        tr(
          'Pickup and destination search coming soon',
          'Utafutaji wa mahali pa kuchukua na unakoenda unakuja hivi karibuni',
        ),
      ),
    );
  }
}
