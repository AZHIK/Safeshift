import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:safeshift_shared/safeshift_shared.dart' show tr;

import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/text_styles.dart';
import '../../../../core/widgets/buttons/primary_button.dart';
import '../../providers/ride_provider.dart';

final _tzs = NumberFormat('#,##0');

/// Opens the parcel-details dialog (NOT a new screen): description,
/// photos, weight and approximate value. Stays on top of RideScreen.
Future<void> showParcelDialog(BuildContext context, WidgetRef ref) =>
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const _ParcelDialog(),
    );

class _ParcelDialog extends ConsumerStatefulWidget {
  const _ParcelDialog();

  @override
  ConsumerState<_ParcelDialog> createState() => _ParcelDialogState();
}

class _ParcelDialogState extends ConsumerState<_ParcelDialog> {
  late final TextEditingController _desc;
  late final TextEditingController _weight;
  late final TextEditingController _volume;
  late final TextEditingController _value;
  final _picker = ImagePicker();
  bool _picking = false;
  static const int _maxPhotos = 4;

  @override
  void initState() {
    super.initState();
    final ride = ref.read(rideProvider);
    _desc = TextEditingController(text: ride.parcelDescription ?? '');
    _weight = TextEditingController(
      text: ride.parcelWeightKg != null
          ? ride.parcelWeightKg!.toStringAsFixed(
              ride.parcelWeightKg! % 1 == 0 ? 0 : 1,
            )
          : '',
    );
    _volume = TextEditingController(
      text: ride.parcelVolumeM3 != null
          ? ride.parcelVolumeM3!.toStringAsFixed(
              ride.parcelVolumeM3! % 1 == 0 ? 0 : 1,
            )
          : '',
    );
    _value = TextEditingController(
      text: ride.parcelValueTzs != null ? '${ride.parcelValueTzs}' : '',
    );
  }

  @override
  void dispose() {
    _desc.dispose();
    _weight.dispose();
    _volume.dispose();
    _value.dispose();
    super.dispose();
  }

  Future<void> _pickPhotos() async {
    if (_picking) return;
    final current = ref.read(rideProvider).parcelPhotoPaths;
    final remaining = _maxPhotos - current.length;
    if (remaining <= 0) return;
    setState(() => _picking = true);
    try {
      final files = await _picker.pickMultiImage(
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 82,
      );
      if (files.isNotEmpty) {
        final paths = [...current, ...files.take(remaining).map((f) => f.path)];
        ref.read(rideProvider.notifier).setParcelDetails(photoPaths: paths);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Could not open gallery', 'Imeshindikana kufungua picha'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _takePhoto() async {
    if (_picking) return;
    final current = ref.read(rideProvider).parcelPhotoPaths;
    if (current.length >= _maxPhotos) return;
    setState(() => _picking = true);
    try {
      final file = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 82,
      );
      if (file != null) {
        ref
            .read(rideProvider.notifier)
            .setParcelDetails(photoPaths: [...current, file.path]);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Camera unavailable', 'Kamera haipatikani')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _save() {
    final weightText = _weight.text.trim().replaceAll(',', '.');
    final weight = weightText.isEmpty ? null : double.tryParse(weightText);
    if (weight != null && weight <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Enter a weight greater than zero.',
              'Weka uzito zaidi ya sifuri.',
            ),
          ),
        ),
      );
      return;
    }
    final volumeText = _volume.text.trim().replaceAll(',', '.');
    final volume = volumeText.isEmpty ? null : double.tryParse(volumeText);
    if (volumeText.isNotEmpty && (volume == null || volume <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Enter a volume greater than zero.',
              'Weka ujazo zaidi ya sifuri.',
            ),
          ),
        ),
      );
      return;
    }
    final valueText = _value.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final value = valueText.isEmpty ? null : int.tryParse(valueText);
    if (value == null || value <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Add an approximate value for the parcel.',
              'Ongeza thamani ya takriban ya mzigo.',
            ),
          ),
        ),
      );
      return;
    }
    final photos = ref.read(rideProvider).parcelPhotoPaths;
    if (photos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Add at least one photo of the parcel.',
              'Ongeza angalau picha moja ya mzigo.',
            ),
          ),
        ),
      );
      return;
    }
    ref
        .read(rideProvider.notifier)
        .setParcelDetails(
          description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
          weightKg: weight != null && weight > 0 ? weight : null,
          volumeM3: volume,
          clearVolume: volume == null,
          valueTzs: value,
        );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final ride = ref.watch(rideProvider);
    final photos = ride.parcelPhotoPaths;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      backgroundColor: Colors.transparent,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 620),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(26),
          boxShadow: AppColors.cardShadow,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      gradient: AppColors.brandGradient,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: AppColors.cardShadow,
                    ),
                    child: const Icon(
                      Icons.inventory_2_rounded,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Describe your parcel', 'Eleza mzigo wako'),
                          style: TextStyles.title,
                        ),
                        Text(
                          tr(
                            'Photos · weight · volume · value',
                            'Picha · uzito · ujazo · thamani',
                          ),
                          style: TextStyle(
                            fontSize: 11,
                            color: context.colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                children: [
                  Text(
                    tr('What are you moving?', 'Unahamisha nini?'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _desc,
                    maxLines: 3,
                    minLines: 2,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: tr(
                        'e.g. 2-seater sofa + 4 boxes of kitchenware, fragile glassware on top',
                        'mfano sofa ya watu 2 + maboksi 4 ya vyombo vya jikoni, vyombo vya kioo juu',
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    tr('Photos (up to 4) *', 'Picha (hadi 4) *'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 84,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: photos.length + 1,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, i) {
                        if (i >= photos.length) {
                          return _AddPhotoTile(
                            loading: _picking,
                            onGallery: _pickPhotos,
                            onCamera: _takePhoto,
                          );
                        }
                        final path = photos[i];
                        return _PhotoThumb(
                          path: path,
                          onRemove: () {
                            final next = [...photos]..removeAt(i);
                            ref
                                .read(rideProvider.notifier)
                                .setParcelDetails(photoPaths: next);
                          },
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr(
                                'Weight (kg, optional)',
                                'Uzito (kg, si lazima)',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _weight,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                hintText: 'e.g. 120',
                                suffixText: 'kg',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr(
                                'Approx. value (TZS) *',
                                'Thamani ya takriban (TZS) *',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _value,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                hintText: 'e.g. 850000',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    tr('Volume (m³, optional)', 'Ujazo (m³, si lazima)'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _volume,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      hintText: tr(
                        'e.g. 2.5 (a 1 m × 1 m × 1 m box is 1 m³)',
                        'mfano 2.5 (boksi la m 1 × m 1 × m 1 ni m³ 1)',
                      ),
                      suffixText: 'm³',
                    ),
                  ),
                  if (ride.parcelValueTzs != null ||
                      _value.text.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        tr(
                          'Declared: TZS ${_tzs.format(int.tryParse(_value.text.trim().replaceAll(RegExp(r'[^0-9]'), '')) ?? ride.parcelValueTzs ?? 0)} · helps with handling & claims',
                          'Thamani iliyotajwa: TZS ${_tzs.format(int.tryParse(_value.text.trim().replaceAll(RegExp(r'[^0-9]'), '')) ?? ride.parcelValueTzs ?? 0)} · husaidia ushughulikiaji na madai',
                        ),
                        style: TextStyle(
                          fontSize: 10,
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Row(
                children: [
                  if (ride.hasParcelDetails)
                    TextButton(
                      onPressed: () {
                        ref.read(rideProvider.notifier).clearParcelDetails();
                        _desc.clear();
                        _weight.clear();
                        _volume.clear();
                        _value.clear();
                      },
                      child: Text(tr('Clear', 'Futa')),
                    ),
                  const Spacer(),
                  SizedBox(
                    width: 170,
                    child: PrimaryButton(
                      compact: true,
                      label: tr('Save details', 'Hifadhi maelezo'),
                      onPressed: _save,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddPhotoTile extends StatelessWidget {
  const _AddPhotoTile({
    required this.loading,
    required this.onGallery,
    required this.onCamera,
  });
  final bool loading;
  final VoidCallback onGallery;
  final VoidCallback onCamera;

  @override
  Widget build(BuildContext context) => Container(
    width: 150,
    decoration: BoxDecoration(
      color: Theme.of(context).scaffoldBackgroundColor,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: context.colors.outlineVariant),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    child: loading
        ? const Center(
            child: SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        : Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onGallery,
                  borderRadius: BorderRadius.circular(10),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.photo_library_outlined,
                        color: context.colors.primary,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr('Gallery', 'Picha'),
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const VerticalDivider(width: 8),
              Expanded(
                child: InkWell(
                  onTap: onCamera,
                  borderRadius: BorderRadius.circular(10),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.photo_camera_outlined,
                        color: context.colors.primary,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr('Camera', 'Kamera'),
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
  );
}

class _PhotoThumb extends StatelessWidget {
  const _PhotoThumb({required this.path, required this.onRemove});
  final String path;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final file = File(path);
    final exists = file.existsSync();
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: exists
              ? Image.file(
                  file,
                  width: 84,
                  height: 84,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _fallback(context),
                )
              : _fallback(context),
        ),
        Positioned(
          top: 4,
          right: 4,
          child: GestureDetector(
            onTap: onRemove,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: context.colors.onSurface,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.close_rounded,
                size: 14,
                color: context.colors.surface,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _fallback(BuildContext context) => Container(
    width: 84,
    height: 84,
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Icon(Icons.image_outlined, color: context.colors.onSurfaceVariant),
  );
}
