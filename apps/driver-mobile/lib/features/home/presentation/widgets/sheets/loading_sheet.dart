import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../../core/constants/app_colors.dart';
import '../../../../../core/constants/app_sizes.dart';
import '../../../../../core/theme/text_styles.dart';
import '../../../../../core/widgets/buttons/primary_button.dart';
import '../../../../../core/widgets/cards/info_card.dart';
import '../../../providers/home_provider.dart';
import 'sheet_handle.dart';

/// Loading checklist sheet.
class LoadingSheet extends ConsumerStatefulWidget {
  const LoadingSheet({super.key});

  @override
  ConsumerState<LoadingSheet> createState() => _LoadingSheetState();
}

class _LoadingSheetState extends ConsumerState<LoadingSheet> {
  final List<bool> _checked = <bool>[false, false, false, false];
  bool _uploading = false;

  static List<String> get _items => <String>[
    tr('Cargo matches the booking', 'Mzigo unalingana na agizo'),
    tr('Fragile items secured', 'Vitu dhaifu vimefungwa salama'),
    tr('Cargo photos uploaded', 'Picha za mzigo zimepakiwa'),
    tr('Customer confirmed load', 'Mteja amethibitisha mzigo'),
  ];

  Future<void> _uploadPhoto() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      imageQuality: 85,
      maxWidth: 2000,
    );
    if (picked == null) return;
    setState(() => _uploading = true);
    final ok = await ref
        .read(homeProvider.notifier)
        .uploadEvidence(
          evidenceType: 'pickup_photo',
          bytes: await picked.readAsBytes(),
          fileName: picked.name,
          mimeType: picked.mimeType ?? 'image/jpeg',
        );
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (ok) _checked[2] = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final allChecked = _checked.every((c) => c);
    return ListView(
      shrinkWrap: true,
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSizes.lg,
        AppSizes.sm,
        AppSizes.lg,
        AppSizes.lg,
      ),
      children: [
        const SheetHandle(),
        Text(
          tr('Loading', 'Inapakia'),
          style: TextStyles.headline.copyWith(fontSize: 18),
        ),
        const SizedBox(height: AppSizes.sm),
        InfoCard(
          child: Column(
            children: [
              for (var i = 0; i < _items.length; i++)
                CheckboxListTile(
                  value: _checked[i],
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeColor: context.colors.secondary,
                  title: Text(_items[i], style: TextStyles.body),
                  onChanged: (v) => setState(() => _checked[i] = v ?? false),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSizes.sm),
        OutlinedButton.icon(
          onPressed: _uploading ? null : _uploadPhoto,
          icon: const Icon(Icons.photo_camera_outlined),
          label: Text(
            _uploading
                ? tr('Uploading…', 'Inapakia…')
                : tr('Take cargo photo', 'Piga picha ya mzigo'),
          ),
        ),
        const SizedBox(height: AppSizes.md),
        PrimaryButton(
          label: tr('Confirm loaded', 'Thibitisha umepakia'),
          icon: Icons.inventory_rounded,
          onPressed: allChecked
              ? () => ref.read(homeProvider.notifier).advanceStage()
              : null,
        ),
      ],
    );
  }
}
