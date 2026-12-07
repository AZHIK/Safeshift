// Planned: render the digital receipt (amount, route, rating CTA) in the mock
// UI
// phase. Placeholder widget only.
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

class ReceiptCard extends StatelessWidget {
  const ReceiptCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Text(
        tr(
          'Digital receipt coming soon',
          'Risiti ya kidijitali inakuja hivi karibuni',
        ),
      ),
    );
  }
}
