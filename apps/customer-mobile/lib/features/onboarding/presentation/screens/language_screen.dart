import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

import '../../../../core/l10n/app_locale.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../../../shared/services/storage_service.dart';

/// First onboarding step: choose the app language. Swahili is selected to
/// start with; the screen switches language as soon as one is tapped.
class LanguageScreen extends ConsumerStatefulWidget {
  const LanguageScreen({super.key});

  @override
  ConsumerState<LanguageScreen> createState() => _LanguageScreenState();
}

class _LanguageScreenState extends ConsumerState<LanguageScreen> {
  bool _saving = false;

  Future<void> _continue() async {
    setState(() => _saving = true);
    final code = ref.read(appLocaleProvider).languageCode;
    // Saving also records the choice, so this screen is not shown again.
    await ref.read(appLocaleProvider.notifier).choose(code);
    final onboarded =
        await StorageService().readValue('onboarding_completed') == 'true';
    // A signed-in person is sent on from /login by the router.
    if (mounted) context.go(onboarded ? '/login' : '/onboarding');
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selected = ref.watch(appLocaleProvider).languageCode;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.translate_rounded, size: 40, color: colors.primary),
              const SizedBox(height: 20),
              Text(
                tr('Choose your language', 'Chagua lugha yako'),
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'You can change it any time in your profile.',
                  'Unaweza kuibadilisha wakati wowote kwenye wasifu wako.',
                ),
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 28),
              LanguagePicker(
                selected: selected,
                onChanged: ref.read(appLocaleProvider.notifier).preview,
              ),
              const Spacer(),
              PrimaryButton(
                label: tr('Continue', 'Endelea'),
                icon: Icons.arrow_forward_rounded,
                isLoading: _saving,
                onPressed: _saving ? null : _continue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
