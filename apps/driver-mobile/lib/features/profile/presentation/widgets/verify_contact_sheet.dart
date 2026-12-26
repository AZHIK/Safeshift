import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/error_handler.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/widgets/feedback/app_snackbar.dart';
import '../../../../core/widgets/inputs/otp_boxes.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../data/contact_verifier.dart';
import '../../providers/profile_provider.dart';

/// Opens the verification of [value] and refreshes the profile once done.
/// Closing it changes nothing: the driver can verify later.
Future<void> verifyContact(
  BuildContext context,
  WidgetRef ref,
  ContactKind kind,
  String value,
) async {
  final verified = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => VerifyContactSheet(kind: kind, value: value),
  );
  if (verified != true || !context.mounted) return;
  AppSnackbar.showSuccess(
    context,
    kind == ContactKind.phone
        ? tr('Phone number verified.', 'Namba ya simu imethibitishwa.')
        : tr('Email verified.', 'Barua pepe imethibitishwa.'),
  );
  await ref.read(authProvider.notifier).refreshProfile();
  if (context.mounted) ref.invalidate(driverProfileStateProvider);
}

/// Sends a code to a phone number or email and checks it.
class VerifyContactSheet extends ConsumerStatefulWidget {
  const VerifyContactSheet({
    super.key,
    required this.kind,
    required this.value,
  });

  final ContactKind kind;
  final String value;

  @override
  ConsumerState<VerifyContactSheet> createState() => _VerifyContactSheetState();
}

class _VerifyContactSheetState extends ConsumerState<VerifyContactSheet> {
  static const _resendSeconds = 60;

  final _code = TextEditingController();
  Timer? _timer;
  int _secondsLeft = 0;
  bool _sent = false;
  bool _busy = false;
  String? _error;

  bool get _isEmail => widget.kind == ContactKind.email;

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(ContactVerifier) action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(ref.read(contactVerifierProvider));
    } catch (error, stack) {
      if (!mounted) return;
      _code.clear();
      _error = error is Failure
          ? error.message
          : ErrorHandler.map(error, stackTrace: stack).message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _run((verifier) async {
    await verifier.send(widget.kind, widget.value);
    if (!mounted) return;
    _sent = true;
    _secondsLeft = _resendSeconds;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _secondsLeft--);
      if (_secondsLeft <= 0) timer.cancel();
    });
  });

  Future<void> _confirm(String code) => _run((verifier) async {
    await verifier.confirm(widget.kind, widget.value, code);
    if (mounted) Navigator.pop(context, true);
  });

  Future<void> _checkLink() => _run((verifier) async {
    final opened = await verifier.emailLinkOpened(widget.value);
    if (!mounted) return;
    if (opened) {
      Navigator.pop(context, true);
    } else {
      _error = tr(
        'The link has not been opened yet. Check your inbox and spam folder.',
        'Kiungo bado hakijafunguliwa. Angalia barua pepe zako na folda ya spam.',
      );
    }
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSizes.lg,
          0,
          AppSizes.lg,
          MediaQuery.viewInsetsOf(context).bottom + AppSizes.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _isEmail
                  ? tr('Verify your email', 'Thibitisha barua pepe yako')
                  : tr(
                      'Verify your phone number',
                      'Thibitisha namba yako ya simu',
                    ),
              style: TextStyles.headline,
            ),
            const SizedBox(height: AppSizes.xs),
            Text(
              !_sent
                  ? tr(
                      'We will send a code to ${widget.value}.',
                      'Tutatuma msimbo kwa ${widget.value}.',
                    )
                  : _isEmail
                  ? tr(
                      'We sent an email to ${widget.value}. Enter its 6-digit code, or open its link and come back here.',
                      'Tumetuma barua pepe kwa ${widget.value}. Weka msimbo wake wa tarakimu 6, au fungua kiungo chake kisha urudi hapa.',
                    )
                  : tr(
                      'We sent a 6-digit code to ${widget.value}.',
                      'Tumetuma msimbo wa tarakimu 6 kwa ${widget.value}.',
                    ),
              style: TextStyles.body.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: AppSizes.lg),
            if (_sent) ...[
              OtpBoxes(controller: _code, onCompleted: _confirm),
              const SizedBox(height: AppSizes.md),
            ],
            if (_error != null) ...[
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyles.body.copyWith(color: colors.error),
              ),
              const SizedBox(height: AppSizes.md),
            ],
            if (_busy)
              const Center(child: CircularProgressIndicator())
            else ...[
              if (!_sent)
                FilledButton(
                  onPressed: _send,
                  child: Text(tr('Send code', 'Tuma msimbo')),
                )
              else ...[
                if (_isEmail)
                  FilledButton(
                    onPressed: _checkLink,
                    child: Text(tr('I opened the link', 'Nimefungua kiungo')),
                  ),
                TextButton(
                  onPressed: _secondsLeft > 0 ? null : _send,
                  child: Text(
                    _secondsLeft > 0
                        ? tr(
                            'Resend code in ${_secondsLeft}s',
                            'Tuma msimbo tena baada ya sekunde $_secondsLeft',
                          )
                        : tr('Resend code', 'Tuma msimbo tena'),
                  ),
                ),
              ],
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('Later', 'Baadaye')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
