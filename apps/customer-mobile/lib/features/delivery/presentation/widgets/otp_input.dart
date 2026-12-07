// Planned: build the OTP digit boxes with auto-focus in the mock UI phase.
// Placeholder widget only.
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

class OtpInput extends StatelessWidget {
  const OtpInput({super.key, this.onCompleted});

  final void Function(String)? onCompleted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Text(
        tr(
          'Delivery code entry coming soon',
          'Kuweka msimbo wa kufikisha kunakuja hivi karibuni',
        ),
      ),
    );
  }
}
