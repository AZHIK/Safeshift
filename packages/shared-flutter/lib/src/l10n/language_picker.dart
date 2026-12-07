import 'package:material_ui/material_ui.dart';
import 'package:supabase/supabase.dart';

/// One language the apps can be used in.
class SafeShiftLanguage {
  const SafeShiftLanguage(this.code, this.nativeName, this.otherName);

  /// Language code: 'sw' or 'en'.
  final String code;

  /// The language's own name for itself.
  final String nativeName;

  /// Its name in the other app language, shown underneath.
  final String otherName;
}

/// The app languages, default (Swahili) first.
const List<SafeShiftLanguage> safeShiftLanguages = <SafeShiftLanguage>[
  SafeShiftLanguage('sw', 'Kiswahili', 'Swahili'),
  SafeShiftLanguage('en', 'English', 'Kiingereza'),
];

/// The native name of [code], e.g. "Kiswahili".
String languageName(String code) => safeShiftLanguages
    .firstWhere(
      (language) => language.code == code,
      orElse: () => safeShiftLanguages.first,
    )
    .nativeName;

/// A choice between the app languages, one card each.
class LanguagePicker extends StatelessWidget {
  const LanguagePicker({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  /// The chosen language code.
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final language in safeShiftLanguages) ...[
          _LanguageCard(
            language: language,
            selected: language.code == selected,
            colors: colors,
            onTap: () => onChanged(language.code),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _LanguageCard extends StatelessWidget {
  const _LanguageCard({
    required this.language,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final SafeShiftLanguage language;
  final bool selected;
  final ColorScheme colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? colors.primary.withValues(alpha: 0.10)
            : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: colors.primaryContainer,
                  child: Text(
                    language.code.toUpperCase(),
                    style: TextStyle(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        language.nativeName,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        language.otherName,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected ? colors.primary : colors.outline,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Records [code] as the signed-in person's preferred language, so messages
/// sent from the server can use it too. Does nothing when nobody is signed
/// in; failures are ignored, since the choice is also kept on the device.
Future<void> saveProfileLanguage(SupabaseClient client, String code) async {
  final userId = client.auth.currentUser?.id;
  if (userId == null) return;
  try {
    final language = await client
        .from('languages')
        .select('id')
        .eq('code', code)
        .maybeSingle();
    final languageId = language?['id'];
    if (languageId == null) return;
    await client
        .from('profiles')
        .update({'preferred_language_id': languageId})
        .eq('id', userId);
  } catch (_) {
    // Kept on the device; the next change or sign-in tries again.
  }
}

/// Opens a sheet to change the app language; calls [onChanged] with the
/// chosen code and closes.
Future<void> showLanguageSheet(
  BuildContext context, {
  required String selected,
  required ValueChanged<String> onChanged,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (sheetContext) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            selected == 'en' ? 'Language' : 'Lugha',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          LanguagePicker(
            selected: selected,
            onChanged: (code) {
              Navigator.of(sheetContext).pop();
              if (code != selected) onChanged(code);
            },
          ),
        ],
      ),
    ),
  ),
);
