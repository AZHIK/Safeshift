import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart'
    show checkMobileMoneyPhone, tr;

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/buttons/primary_button.dart';
import '../../../core/widgets/cards/info_card.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/job_payment_provider.dart';

/// Payment of a delivered job: pay, wait for approval, paid, or what went
/// wrong. The outcome is always shown here, never only in a snackbar.
class JobPaymentCard extends ConsumerWidget {
  const JobPaymentCard({super.key, required this.jobId, required this.isCash});

  final String jobId;
  final bool isCash;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payment = ref.watch(jobPaymentProvider(jobId));
    if (payment.phase == JobPaymentPhase.paid) {
      return _Note(
        icon: Icons.check_circle_rounded,
        color: context.colors.secondary,
        text: tr(
          'Payment received. Thank you.',
          'Malipo yamepokelewa. Asante.',
        ),
      );
    }
    if (isCash) {
      return _Note(
        icon: Icons.payments_rounded,
        text: tr('Pay the driver in cash.', 'Mlipe dereva pesa taslimu.'),
      );
    }
    if (payment.phase == JobPaymentPhase.waiting) {
      return _Note(
        icon: Icons.phonelink_ring_rounded,
        text: tr(
          'Enter your PIN on your phone to approve the payment. This updates by itself.',
          'Weka PIN kwenye simu yako kuthibitisha malipo. Hapa patajisasisha penyewe.',
        ),
        busy: true,
      );
    }
    final busy = payment.phase != JobPaymentPhase.unpaid;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (payment.error != null) ...[
          _Note(
            icon: Icons.error_outline_rounded,
            color: context.colors.error,
            text: payment.error!,
          ),
          const SizedBox(height: 10),
        ],
        PrimaryButton(
          label: tr('Pay with mobile money', 'Lipa kwa simu'),
          icon: Icons.phone_android_rounded,
          isLoading: busy,
          onPressed: busy ? null : () => _pay(context, ref),
        ),
      ],
    );
  }

  Future<void> _pay(BuildContext context, WidgetRef ref) async {
    // Read before the dialog: the job can complete while it is open, which
    // replaces this card with the one on the "Delivered" screen. The payment
    // belongs to the job, so it goes ahead and shows there.
    final notifier = ref.read(jobPaymentProvider(jobId).notifier);
    final initialPhone = ref.read(authProvider).currentUser?.phone ?? '';
    final phone = await showDialog<String>(
      context: context,
      builder: (_) => _PaymentPhoneDialog(initialPhone: initialPhone),
    );
    if (phone == null) return;
    await notifier.pay(phone);
  }
}

class _Note extends StatelessWidget {
  const _Note({
    required this.icon,
    required this.text,
    this.color,
    this.busy = false,
  });

  final IconData icon;
  final String text;
  final Color? color;
  final bool busy;

  @override
  Widget build(BuildContext context) => InfoCard(
    child: Row(
      children: [
        Icon(icon, color: color ?? context.colors.primary),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
        if (busy) ...[
          const SizedBox(width: 10),
          const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ],
      ],
    ),
  );
}

/// Asks for the mobile-money number. It owns its text controller so the
/// controller lives until the dialog has finished closing: disposing it as
/// soon as showDialog returns tears down the still-visible, focused field
/// and crashes with `_dependents.isEmpty`.
class _PaymentPhoneDialog extends StatefulWidget {
  const _PaymentPhoneDialog({required this.initialPhone});

  final String initialPhone;

  @override
  State<_PaymentPhoneDialog> createState() => _PaymentPhoneDialogState();
}

class _PaymentPhoneDialogState extends State<_PaymentPhoneDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialPhone,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _send() {
    final result = checkMobileMoneyPhone(_controller.text);
    if (result.phone == null) {
      setState(() => _error = result.error);
      return;
    }
    _close(result.phone);
  }

  void _close([String? phone]) {
    FocusScope.of(context).unfocus();
    Navigator.pop(context, phone);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Approve payment', 'Thibitisha malipo')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'We will send the payment prompt to this number. Any network works.',
              'Tutatuma ombi la malipo kwenye namba hii. Mtandao wowote unakubalika.',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: tr('Mobile-money number', 'Namba ya fedha za simu'),
              hintText: '0712 345 678',
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: _close, child: Text(tr('Cancel', 'Ghairi'))),
        FilledButton(
          onPressed: _send,
          child: Text(tr('Send prompt', 'Tuma ombi')),
        ),
      ],
    );
  }
}
