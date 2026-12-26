import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_shared/safeshift_shared.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/constants/app_sizes.dart';
import '../../../../core/network/supabase_client.dart';
import '../../providers/vehicle_provider.dart';

/// Links to the photos of the driver's vehicle, in their saved order. The
/// files are private, so the links are made each time the page opens.
final vehiclePhotoLinksProvider = FutureProvider.autoDispose<List<String>>((
  ref,
) async {
  final vehicle = await ref.watch(vehicleStateProvider.future);
  final photos = vehicle?.photoUrls ?? const <String>[];
  bool isLink(String photo) => photo.startsWith(RegExp('https?://'));
  final paths = photos.where((photo) => !isLink(photo)).toList();
  final links = <String, String>{};
  if (paths.isNotEmpty) {
    final signed = await ref
        .watch(supabaseProvider)
        .storage
        .from('vehicle-documents')
        .createSignedUrlsResult(paths, 60 * 60);
    for (final photo in signed.whereType<SignedUrlSuccess>()) {
      links[photo.path] = photo.signedUrl;
    }
  }
  return [
    for (final photo in photos)
      if (isLink(photo)) photo else ?links[photo],
  ];
});

/// The vehicle's photos: swipe between them, tap one to enlarge it.
class VehiclePhotoGallery extends ConsumerStatefulWidget {
  const VehiclePhotoGallery({super.key});

  @override
  ConsumerState<VehiclePhotoGallery> createState() =>
      _VehiclePhotoGalleryState();
}

class _VehiclePhotoGalleryState extends ConsumerState<VehiclePhotoGallery> {
  int _page = 0;

  void _enlarge(String link) => showDialog<void>(
    context: context,
    builder: (context) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              maxScale: 5,
              child: _Photo(link, fit: BoxFit.contain),
            ),
          ),
          SafeArea(
            child: IconButton(
              tooltip: tr('Close', 'Funga'),
              color: Colors.white,
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final links = ref.watch(vehiclePhotoLinksProvider);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: ColoredBox(
          color: context.colors.surfaceContainerHighest,
          child: links.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => _Message(
              Icons.broken_image_outlined,
              tr('The photo could not be loaded.', 'Picha haikuweza kupakiwa.'),
            ),
            data: (links) => links.isEmpty
                ? _Message(
                    Icons.add_a_photo_outlined,
                    tr('No vehicle photo yet.', 'Bado hakuna picha ya gari.'),
                  )
                : Stack(
                    children: [
                      PageView(
                        onPageChanged: (page) => setState(() => _page = page),
                        children: [
                          for (final link in links)
                            GestureDetector(
                              onTap: () => _enlarge(link),
                              child: Semantics(
                                button: true,
                                label: tr('Vehicle photo', 'Picha ya gari'),
                                child: _Photo(link, fit: BoxFit.cover),
                              ),
                            ),
                        ],
                      ),
                      if (links.length > 1)
                        Positioned(
                          right: AppSizes.sm,
                          bottom: AppSizes.sm,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${_page.clamp(0, links.length - 1) + 1} / ${links.length}',
                              style: TextStyles.caption.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _Photo extends StatelessWidget {
  const _Photo(this.link, {required this.fit});

  final String link;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => Image.network(
    link,
    fit: fit,
    loadingBuilder: (_, child, progress) => progress == null
        ? child
        : const Center(child: CircularProgressIndicator()),
    errorBuilder: (_, _, _) => _Message(
      Icons.broken_image_outlined,
      tr('The photo could not be loaded.', 'Picha haikuweza kupakiwa.'),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.onSurfaceVariant;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 36, color: color),
          const SizedBox(height: AppSizes.sm),
          Text(text, style: TextStyles.body.copyWith(color: color)),
        ],
      ),
    );
  }
}
