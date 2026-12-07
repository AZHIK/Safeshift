// Photos a driver must give to be verified (migration 0194):
//
//   * A profile picture: private profile-photos bucket, one folder per
//     person; profiles.avatar_url holds the path.
//   * At least one vehicle photo: vehicle-documents bucket, in the vehicle's
//     folder; vehicles.photo_urls holds the paths, newest first, at most six.
//
// Approval refuses a driver or vehicle without them
// (private.missing_required_documents).

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/app_sizes.dart';
import '../../../core/network/supabase_client.dart';
import '../../../core/widgets/feedback/app_snackbar.dart';

const _profileBucket = 'profile-photos';
const _vehicleBucket = 'vehicle-documents';

/// The most vehicle photos kept, as the fleet console keeps.
const maxVehiclePhotos = 6;

/// A picked photo, read into memory so it can be previewed and uploaded.
class PickedPhoto {
  const PickedPhoto({required this.bytes, required this.extension});
  final Uint8List bytes;
  final String extension;

  String get mimeType => photoMimeType(extension);
}

/// The content type for a file extension. The buckets take JPEG, PNG and
/// WebP; the picker re-encodes anything else as JPEG.
String photoMimeType(String extension) => switch (extension.toLowerCase()) {
  'png' => 'image/png',
  'webp' => 'image/webp',
  _ => 'image/jpeg',
};

/// The vehicle's photo paths after adding [added]: newest first, at most
/// [maxVehiclePhotos], the same order fleet_add_vehicle_photos keeps.
List<String> mergeVehiclePhotoPaths(
  List<String> existing,
  List<String> added,
) => [...existing, ...added].reversed.take(maxVehiclePhotos).toList();

Future<PickedPhoto> _read(XFile file) async {
  final name = file.name.toLowerCase();
  final extension = name.contains('.') ? name.split('.').last : 'jpg';
  return PickedPhoto(
    bytes: await file.readAsBytes(),
    extension: extension == 'png' || extension == 'webp' ? extension : 'jpg',
  );
}

Future<ImageSource?> _askSource(
  BuildContext context, {
  required String cameraLabel,
  required IconData cameraIcon,
  required String galleryLabel,
}) => showModalBottomSheet<ImageSource>(
  context: context,
  showDragHandle: true,
  builder: (sheetContext) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: Icon(cameraIcon),
          title: Text(cameraLabel),
          onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
        ),
        ListTile(
          leading: const Icon(Icons.photo_library_outlined),
          title: Text(galleryLabel),
          onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
        ),
      ],
    ),
  ),
);

/// Asks whether to take a selfie or choose a photo, then picks it.
Future<PickedPhoto?> pickProfilePhoto(BuildContext context) async {
  final source = await _askSource(
    context,
    cameraLabel: tr('Take a selfie', 'Piga picha yako'),
    cameraIcon: Icons.photo_camera_front_outlined,
    galleryLabel: tr('Choose from gallery', 'Chagua kutoka picha'),
  );
  if (source == null) return null;
  final file = await ImagePicker().pickImage(
    source: source,
    preferredCameraDevice: CameraDevice.front,
    imageQuality: 85,
    maxWidth: 1080,
    maxHeight: 1080,
  );
  return file == null ? null : _read(file);
}

/// Takes or chooses a photo of a document.
Future<PickedPhoto?> pickDocumentPhoto(BuildContext context) async {
  final source = await _askSource(
    context,
    cameraLabel: tr('Take a photo', 'Piga picha'),
    cameraIcon: Icons.photo_camera_outlined,
    galleryLabel: tr('Choose from gallery', 'Chagua kutoka picha'),
  );
  if (source == null) return null;
  final file = await ImagePicker().pickImage(
    source: source,
    imageQuality: 80,
    maxWidth: 2200,
  );
  return file == null ? null : _read(file);
}

/// Takes one vehicle photo or chooses up to [limit] from the gallery.
Future<List<PickedPhoto>> pickVehiclePhotos(
  BuildContext context, {
  int limit = maxVehiclePhotos,
}) async {
  if (limit <= 0) return const [];
  final source = await _askSource(
    context,
    cameraLabel: tr('Take a photo', 'Piga picha'),
    cameraIcon: Icons.photo_camera_outlined,
    galleryLabel: limit == 1
        ? tr('Choose from gallery', 'Chagua kutoka picha')
        : tr('Choose up to $limit', 'Chagua hadi $limit'),
  );
  if (source == null) return const [];
  final picker = ImagePicker();
  final List<XFile> files;
  if (source == ImageSource.camera || limit == 1) {
    final file = await picker.pickImage(
      source: source,
      imageQuality: 80,
      maxWidth: 1600,
      maxHeight: 1600,
    );
    files = file == null ? const [] : [file];
  } else {
    files = await picker.pickMultiImage(
      imageQuality: 80,
      maxWidth: 1600,
      maxHeight: 1600,
      limit: limit,
    );
  }
  return Future.wait(files.take(limit).map(_read));
}

/// Uploads the photo to the driver's folder and points avatar_url at it.
Future<String> uploadProfilePhoto(
  SupabaseClient client,
  String userId,
  PickedPhoto photo,
) async {
  final path =
      '$userId/${DateTime.now().microsecondsSinceEpoch}_profile.${photo.extension}';
  await client.storage
      .from(_profileBucket)
      .uploadBinary(
        path,
        photo.bytes,
        fileOptions: FileOptions(contentType: photo.mimeType, upsert: false),
      );
  await client.from('profiles').update({'avatar_url': path}).eq('id', userId);
  return path;
}

/// Uploads photos to the vehicle's folder and adds them to photo_urls.
/// Returns the vehicle's photo paths afterwards.
Future<List<String>> addVehiclePhotos(
  SupabaseClient client,
  String vehicleId,
  List<PickedPhoto> photos, {
  List<String> existing = const [],
}) async {
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final added = <String>[];
  for (var i = 0; i < photos.length; i++) {
    final photo = photos[i];
    final path = '$vehicleId/${stamp}_photo_$i.${photo.extension}';
    await client.storage
        .from(_vehicleBucket)
        .uploadBinary(
          path,
          photo.bytes,
          fileOptions: FileOptions(contentType: photo.mimeType, upsert: false),
        );
    added.add(path);
  }
  final paths = mergeVehiclePhotoPaths(existing, added);
  final updated = await client
      .from('vehicles')
      .update({'photo_urls': paths})
      .eq('id', vehicleId)
      .select('id');
  if (updated.isEmpty) {
    throw StateError('You cannot change the photos of this vehicle.');
  }
  return paths;
}

/// A round photo slot: the picked photo, a remote one, or a placeholder.
class ProfilePhotoAvatar extends StatelessWidget {
  const ProfilePhotoAvatar({
    super.key,
    this.bytes,
    this.url,
    this.radius = 44,
    this.missing = false,
  });

  final Uint8List? bytes;
  final String? url;
  final double radius;
  final bool missing;

  @override
  Widget build(BuildContext context) {
    final ImageProvider? image = bytes != null
        ? MemoryImage(bytes!)
        : (url != null ? NetworkImage(url!) : null);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          width: 2,
          color: missing ? context.colors.error : context.colors.primary,
        ),
      ),
      child: CircleAvatar(
        radius: radius,
        backgroundColor: context.colors.surfaceContainerHighest,
        foregroundImage: image,
        child: Icon(
          Icons.person_outline_rounded,
          size: radius,
          color: context.colors.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// A square vehicle photo, from memory or a signed URL, with an optional
/// remove button.
class VehiclePhotoThumb extends StatelessWidget {
  const VehiclePhotoThumb({super.key, this.bytes, this.url, this.onRemove});

  final Uint8List? bytes;
  final String? url;
  final VoidCallback? onRemove;

  static const double size = 84;

  @override
  Widget build(BuildContext context) {
    final Widget image = bytes != null
        ? Image.memory(bytes!, fit: BoxFit.cover)
        : url != null
        ? Image.network(
            url!,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
          )
        : const Icon(Icons.local_shipping_outlined);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppSizes.radiusMd),
            child: ColoredBox(
              color: context.colors.surfaceContainerHighest,
              child: image,
            ),
          ),
          if (onRemove != null)
            Positioned(
              top: 2,
              right: 2,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onRemove,
                  child: const Padding(
                    padding: EdgeInsets.all(3),
                    child: Icon(Icons.close, size: 16, color: Colors.white),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The dashed "add" square in a row of vehicle photos.
class AddVehiclePhotoTile extends StatelessWidget {
  const AddVehiclePhotoTile({
    super.key,
    required this.onTap,
    this.missing = false,
  });

  final VoidCallback? onTap;
  final bool missing;

  @override
  Widget build(BuildContext context) {
    final color = missing ? context.colors.error : context.colors.primary;
    return SizedBox(
      width: VehiclePhotoThumb.size,
      height: VehiclePhotoThumb.size,
      child: Material(
        color: color.withValues(alpha: 0.06),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSizes.radiusMd),
          side: BorderSide(color: color.withValues(alpha: 0.5)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppSizes.radiusMd),
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_a_photo_outlined, color: color),
              const SizedBox(height: AppSizes.xs),
              Text(
                tr('Add', 'Ongeza'),
                style: TextStyles.caption.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The profile photo on the verification status screen, so a driver who
/// applied without one (or must replace it) can add it.
class ProfilePhotoCard extends ConsumerStatefulWidget {
  const ProfilePhotoCard({super.key});

  @override
  ConsumerState<ProfilePhotoCard> createState() => _ProfilePhotoCardState();
}

class _ProfilePhotoCardState extends ConsumerState<ProfilePhotoCard> {
  bool _loading = true;
  bool _saving = false;
  String? _path;
  String? _url;
  Uint8List? _justUploaded;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final client = ref.read(supabaseProvider);
    final uid = client.auth.currentUser?.id;
    try {
      if (uid == null) return;
      final row = await client
          .from('profiles')
          .select('avatar_url')
          .eq('id', uid)
          .single();
      final path = (row['avatar_url'] as String?)?.trim();
      _path = (path == null || path.isEmpty) ? null : path;
      if (_path != null) {
        _url = await client.storage
            .from(_profileBucket)
            .createSignedUrl(_path!, 60 * 60);
      }
    } catch (_) {
      // The card still lets the driver upload a photo.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _change() async {
    final photo = await pickProfilePhoto(context);
    if (photo == null || !mounted) return;
    final client = ref.read(supabaseProvider);
    final uid = client.auth.currentUser?.id;
    if (uid == null) return;
    setState(() => _saving = true);
    try {
      _path = await uploadProfilePhoto(client, uid, photo);
      _justUploaded = photo.bytes;
      if (mounted) {
        AppSnackbar.showSuccess(
          context,
          tr('Profile photo saved.', 'Picha ya wasifu imehifadhiwa.'),
        );
      }
    } catch (error) {
      if (mounted) AppSnackbar.showError(context, error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final missing = !_loading && _path == null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSizes.md),
        child: Row(
          children: [
            _loading
                ? const SizedBox(
                    width: 64,
                    height: 64,
                    child: Center(child: CircularProgressIndicator()),
                  )
                : ProfilePhotoAvatar(
                    bytes: _justUploaded,
                    url: _url,
                    radius: 30,
                    missing: missing,
                  ),
            const SizedBox(width: AppSizes.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Profile photo', 'Picha ya wasifu'),
                    style: TextStyles.title.copyWith(fontSize: 16),
                  ),
                  const SizedBox(height: AppSizes.xs),
                  Text(
                    missing
                        ? tr(
                            'Required. Your application cannot be approved without a clear photo of your face.',
                            'Inahitajika. Maombi yako hayawezi kuidhinishwa bila picha wazi ya uso wako.',
                          )
                        : tr(
                            'Shown to customers so they know who is coming.',
                            'Huonyeshwa kwa wateja ili wajue nani anakuja.',
                          ),
                    style: TextStyles.caption.copyWith(
                      color: missing
                          ? context.colors.error
                          : context.colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: _loading || _saving ? null : _change,
              child: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      missing ? tr('Add', 'Ongeza') : tr('Change', 'Badilisha'),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The vehicle's photos on the verification status screen. A driver who owns
/// the vehicle can add photos; a fleet owner adds them for a fleet vehicle.
class VehiclePhotosCard extends ConsumerStatefulWidget {
  const VehiclePhotosCard({super.key});

  @override
  ConsumerState<VehiclePhotosCard> createState() => _VehiclePhotosCardState();
}

class _VehiclePhotosCardState extends ConsumerState<VehiclePhotosCard> {
  bool _loading = true;
  bool _saving = false;
  String? _vehicleId;
  String? _registration;
  bool _canEdit = false;
  List<String> _paths = const [];
  Map<String, String> _urls = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final client = ref.read(supabaseProvider);
    final uid = client.auth.currentUser?.id;
    try {
      if (uid == null) return;
      final row = await client
          .from('vehicles')
          .select('id, registration_number, owner_profile_id, photo_urls')
          .or('primary_driver_id.eq.$uid,owner_profile_id.eq.$uid')
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (row == null) return;
      _vehicleId = row['id'] as String;
      _registration = row['registration_number'] as String?;
      _canEdit = row['owner_profile_id'] == uid;
      _paths = ((row['photo_urls'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
      await _sign(client);
    } catch (_) {
      // Shown as no photos; the driver can still add them.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sign(SupabaseClient client) async {
    if (_paths.isEmpty) {
      _urls = const {};
      return;
    }
    final signed = await client.storage
        .from(_vehicleBucket)
        .createSignedUrlsResult(_paths, 60 * 60);
    _urls = {
      for (final s in signed.whereType<SignedUrlSuccess>()) s.path: s.signedUrl,
    };
  }

  Future<void> _add() async {
    final photos = await pickVehiclePhotos(context);
    if (photos.isEmpty || !mounted || _vehicleId == null) return;
    final client = ref.read(supabaseProvider);
    setState(() => _saving = true);
    try {
      _paths = await addVehiclePhotos(
        client,
        _vehicleId!,
        photos,
        existing: _paths,
      );
      await _sign(client);
      if (mounted) {
        AppSnackbar.showSuccess(
          context,
          tr('Vehicle photos saved.', 'Picha za gari zimehifadhiwa.'),
        );
      }
    } catch (error) {
      if (mounted) AppSnackbar.showError(context, error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loading && _vehicleId == null) return const SizedBox.shrink();
    final missing = !_loading && _paths.isEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSizes.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _registration == null
                  ? tr('Vehicle photos', 'Picha za gari')
                  : tr(
                      'Vehicle photos · $_registration',
                      'Picha za gari · $_registration',
                    ),
              style: TextStyles.title.copyWith(fontSize: 16),
            ),
            const SizedBox(height: AppSizes.xs),
            Text(
              missing
                  ? (_canEdit
                        ? tr(
                            'Required. Add at least one clear photo of your vehicle with the plate visible.',
                            'Inahitajika. Ongeza angalau picha moja wazi ya gari lako na namba ya usajili ionekane.',
                          )
                        : tr(
                            'Required. Ask your fleet owner to add a photo of this vehicle.',
                            'Inahitajika. Muombe mmiliki wa magari aongeze picha ya gari hili.',
                          ))
                  : tr(
                      'Up to $maxVehiclePhotos photos. The newest are kept.',
                      'Hadi picha $maxVehiclePhotos. Mpya zaidi ndizo huhifadhiwa.',
                    ),
              style: TextStyles.caption.copyWith(
                color: missing
                    ? context.colors.error
                    : context.colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSizes.sm),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else
              Wrap(
                spacing: AppSizes.sm,
                runSpacing: AppSizes.sm,
                children: [
                  for (final path in _paths)
                    VehiclePhotoThumb(url: _urls[path]),
                  if (_canEdit)
                    _saving
                        ? const SizedBox(
                            width: VehiclePhotoThumb.size,
                            height: VehiclePhotoThumb.size,
                            child: Center(child: CircularProgressIndicator()),
                          )
                        : AddVehiclePhotoTile(onTap: _add, missing: missing),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
