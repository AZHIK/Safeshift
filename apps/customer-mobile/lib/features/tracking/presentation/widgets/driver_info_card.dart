// Planned: render driver name, photo, vehicle, and rating in the mock UI phase.
// Placeholder widget only.
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

class DriverInfoCard extends StatelessWidget {
  const DriverInfoCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Text(
        tr(
          'Driver details coming soon',
          'Maelezo ya dereva yanakuja hivi karibuni',
        ),
      ),
    );
  }
}
