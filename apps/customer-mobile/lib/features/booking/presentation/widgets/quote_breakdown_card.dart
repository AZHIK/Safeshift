// Planned: render the fee breakdown (base, distance, time, total in TZS) in the
// mock UI phase. Placeholder widget only.
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

class QuoteBreakdownCard extends StatelessWidget {
  const QuoteBreakdownCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Text(
        tr(
          'Fare breakdown coming soon',
          'Mchanganuo wa nauli unakuja hivi karibuni',
        ),
      ),
    );
  }
}
