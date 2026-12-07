// Planned: render quick actions (Book, Track, History) in the mock UI phase.
// Placeholder widget only.
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

class QuickActionGrid extends StatelessWidget {
  const QuickActionGrid({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Text(
        tr(
          'Quick actions coming soon',
          'Njia za haraka zinakuja hivi karibuni',
        ),
      ),
    );
  }
}
