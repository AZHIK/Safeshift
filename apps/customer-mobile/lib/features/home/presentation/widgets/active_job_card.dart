// Planned: render the active job from home state in the mock UI phase.
// Placeholder widget only.
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

class ActiveJobCard extends StatelessWidget {
  const ActiveJobCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Text(
        tr('No active job right now', 'Hakuna kazi inayoendelea sasa'),
      ),
    );
  }
}
