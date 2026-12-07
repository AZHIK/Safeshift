// Planned: add paste-from-SMS autofill (sms_autofill) and haptic feedback.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/theme/text_styles.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../../../core/widgets/inputs/otp_boxes.dart';
import '../../../../core/widgets/feedback/app_snackbar.dart';
import '../../providers/auth_provider.dart';
import '../widgets/phone_input_field.dart';

// SMS OTP verification screen with 6 digit boxes and a resend timer.
class OtpScreen extends ConsumerStatefulWidget {
  const OtpScreen({super.key});

  @override
  ConsumerState<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends ConsumerState<OtpScreen> {
  static const int _codeLength = 6;
  static const int _resendSeconds = 45;

  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  Timer? _timer;
  Timer? _autoSubmit;
  String _code = '';
  int _secondsLeft = _resendSeconds;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _focusNode = FocusNode()..addListener(_onFocusChanged);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_secondsLeft > 0 && mounted) {
        setState(() => _secondsLeft--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _autoSubmit?.cancel();
    _focusNode
      ..removeListener(_onFocusChanged)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _onCodeChanged(String value) {
    _autoSubmit?.cancel();
    setState(() => _code = value);
  }

  void _onCodeCompleted(String value) {
    _autoSubmit?.cancel();
    if (value.length == _codeLength) {
      _autoSubmit = Timer(const Duration(milliseconds: 300), () {
        if (mounted) {
          _verify(_code);
        }
      });
    }
  }

  Future<void> _verify(String value) async {
    if (value.length != _codeLength) {
      return;
    }
    if (ref.read(authProvider).isLoading) {
      return;
    }
    final phone = ref.read(authProvider).phoneNumber;
    if (phone == null || phone.isEmpty) {
      AppSnackbar.showError(
        context,
        tr(
          'No phone number found. Request an OTP first.',
          'Hakuna namba ya simu. Omba msimbo kwanza.',
        ),
      );
      return;
    }
    try {
      await ref.read(authProvider.notifier).verifyOtp(value);
      if (mounted) {
        context.go('/home');
      }
    } on Failure catch (e) {
      _autoSubmit?.cancel();
      _controller.clear();
      if (mounted) {
        setState(() => _code = '');
        AppSnackbar.showError(context, e.message);
        _focusNode.requestFocus();
      }
    }
  }

  Future<void> _resend() async {
    final phone = ref.read(authProvider).phoneNumber;
    if (phone == null || phone.isEmpty) return;
    setState(() => _secondsLeft = _resendSeconds);
    try {
      await ref.read(authProvider.notifier).sendOtp(phone);
      if (mounted) {
        AppSnackbar.showInfo(
          context,
          tr('A new code is on its way.', 'Msimbo mpya unakuja.'),
        );
        _focusNode.requestFocus();
      }
    } on Failure catch (e) {
      if (mounted) AppSnackbar.showError(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final phoneLabel = authState.phoneNumber != null
        ? formatPhoneDisplay(authState.phoneNumber!)
        : tr('your number', 'namba yako');
    final isComplete = _code.length == _codeLength;

    return Scaffold(
      backgroundColor: context.colors.surface,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: context.colors.onSurface),
          onPressed: () => context.pop(),
        ),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    context.colors.primaryContainer,
                    context.colors.surface,
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.5],
                ),
              ),
            ),
          ),
          const Positioned(
            left: -60,
            top: -40,
            child: _TintOrb(size: 200, color: Color(0x222E9BFF)),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: IntrinsicHeight(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSizes.lg,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const SizedBox(height: AppSizes.sm),
                          Center(
                            child: Container(
                              width: 76,
                              height: 76,
                              decoration: BoxDecoration(
                                gradient: AppColors.brandGradient,
                                borderRadius: const BorderRadius.all(
                                  Radius.circular(24),
                                ),
                                border: Border.all(
                                  color: context.colors.outlineVariant,
                                  width: 2,
                                ),
                                boxShadow: AppColors.cardShadow,
                              ),
                              child: const Icon(
                                Icons.mark_chat_read_rounded,
                                size: 36,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSizes.md),
                          Text(
                            tr(
                              'Enter verification code',
                              'Weka msimbo wa uthibitisho',
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyles.headline,
                          ),
                          const SizedBox(height: AppSizes.xs),
                          Text(
                            tr(
                              'We sent a 6-digit code to $phoneLabel',
                              'Tumetuma msimbo wa tarakimu 6 kwa $phoneLabel',
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyles.body.copyWith(
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: AppSizes.xs),
                          GestureDetector(
                            onTap: () => context.pop(),
                            child: Text(
                              tr('Change number', 'Badilisha namba'),
                              textAlign: TextAlign.center,
                              style: TextStyles.body.copyWith(
                                color: context.colors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSizes.sm),
                          Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .scaffoldBackgroundColor,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: context.colors.outlineVariant,
                                ),
                              ),
                              child: Text(
                                tr(
                                  'Step 2 of 2 · Code',
                                  'Hatua 2 kati ya 2 · Msimbo',
                                ),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: context.colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSizes.md),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 18,
                            ),
                            decoration: BoxDecoration(
                              color: context.colors.surface,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: context.colors.outlineVariant,
                              ),
                              boxShadow: AppColors.cardShadow,
                            ),
                            child: Column(
                              children: [
                                OtpBoxes(
                                  controller: _controller,
                                  focusNode: _focusNode,
                                  length: _codeLength,
                                  onChanged: _onCodeChanged,
                                  onCompleted: _onCodeCompleted,
                                ),
                                const SizedBox(height: AppSizes.md),
                                _secondsLeft > 0
                                    ? Text(
                                        tr(
                                          'Resend code in ${_secondsLeft}s',
                                          'Tuma msimbo tena baada ya sekunde $_secondsLeft',
                                        ),
                                        style: TextStyles.body.copyWith(
                                          color:
                                              context.colors.onSurfaceVariant,
                                        ),
                                      )
                                    : GestureDetector(
                                        onTap: _resend,
                                        child: Text(
                                          tr('Resend code', 'Tuma msimbo tena'),
                                          style: TextStyles.body.copyWith(
                                            color: context.colors.primary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          const SizedBox(height: AppSizes.lg),
                          SizedBox(
                            height: AppSizes.buttonHeight,
                            width: double.infinity,
                            child: PrimaryButton(
                              label: tr('Verify', 'Thibitisha'),
                              icon: Icons.check_rounded,
                              isLoading: authState.isLoading,
                              onPressed: isComplete && !authState.isLoading
                                  ? () => _verify(_code)
                                  : null,
                            ),
                          ),
                          const SizedBox(height: AppSizes.sm),
                          Text(
                            tr('Check your SMS inbox', 'Angalia SMS zako'),
                            textAlign: TextAlign.center,
                            style: TextStyles.caption.copyWith(
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: AppSizes.md),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TintOrb extends StatelessWidget {
  const _TintOrb({required this.size, required this.color});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(colors: [color, Colors.transparent]),
    ),
  );
}
