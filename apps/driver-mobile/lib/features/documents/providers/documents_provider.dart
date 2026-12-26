import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/cache/cache_service.dart';
import '../../../core/network/supabase_client.dart';
import '../../auth/providers/auth_provider.dart';
import '../../home/data/driver_repository.dart';

/// Not the key older versions used: their rows lack the owner and number.
const _cacheKey = 'driver_my_documents';

class DocumentsNotifier extends AsyncNotifier<List<DriverDocumentSnapshot>> {
  @override
  Future<List<DriverDocumentSnapshot>> build() async {
    final user = ref.watch(authProvider).currentUser;
    if (user == null) return const <DriverDocumentSnapshot>[];
    final cache = ref.read(cacheServiceProvider);
    final cached = _readCache(cache, user.id);
    if (cached.isNotEmpty) {
      unawaited(_refresh(user.id));
      return cached;
    }
    return _refresh(user.id);
  }

  Future<List<DriverDocumentSnapshot>> _refresh(String userId) async {
    final docs = await DriverRepository(ref.read(supabaseProvider)).documents();
    await ref.read(cacheServiceProvider).putJson(userId, _cacheKey, [
      for (final doc in docs) doc.toJson(),
    ]);
    return docs;
  }

  Future<void> refresh() async {
    final user = ref.read(authProvider).currentUser;
    if (user == null) {
      state = const AsyncData(<DriverDocumentSnapshot>[]);
      return;
    }
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _refresh(user.id));
  }

  Future<void> replace(
    DriverDocumentSnapshot document, {
    required Uint8List bytes,
    required String extension,
    required String mimeType,
    required String documentNumber,
    DateTime? expiresAt,
    String? issuer,
  }) async {
    await DriverRepository(ref.read(supabaseProvider)).replaceDocument(
      document,
      bytes: bytes,
      extension: extension,
      mimeType: mimeType,
      documentNumber: documentNumber,
      expiresAt: expiresAt,
      issuer: issuer,
    );
    await refresh();
  }

  List<DriverDocumentSnapshot> _readCache(CacheService cache, String userId) {
    final raw = cache.getJson(userId, _cacheKey);
    if (raw is! List) return const <DriverDocumentSnapshot>[];
    return [
      for (final item in raw)
        if (item is Map)
          DriverDocumentSnapshot.fromJson(item.cast<String, dynamic>()),
    ];
  }
}

final documentsStateProvider =
    AsyncNotifierProvider<DocumentsNotifier, List<DriverDocumentSnapshot>>(
      DocumentsNotifier.new,
    );
