import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/env_config.dart';
import '../config/supabase_config.dart';
import 'secure_local_storage.dart';

/// Idempotent Supabase bootstrap. Call once from `main()` before `runApp`.
abstract final class SupabaseInit {
  static Future<void>? _initialization;
  static SupabaseClient? _client;
  static SecureLocalStorage? _storage;

  /// Whether a signed-in session is saved on this device. Read at startup,
  /// before the SDK has finished restoring it, so the app can open straight
  /// on home instead of flashing the login screen.
  static Future<bool> hasStoredSession() async {
    await ensureInitialized();
    if (_client?.auth.currentSession != null) return true;
    try {
      return await _storage?.hasAccessToken() ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Ensures the Supabase SDK is initialized exactly once.
  ///
  /// Safe to call from tests, hot restart, and repeated app boots. The future
  /// is cached so concurrent callers await the same initialization.
  static Future<void> ensureInitialized() {
    return _initialization ??= _initialize();
  }

  static Future<void> _initialize() async {
    if (_client != null) return;

    final env = EnvConfig.current;
    env.validate();
    final config = SupabaseConfig.fromEnvironment(env);

    final host = Uri.parse(config.url).host.split('.').first;
    final supabase = await Supabase.initialize(
      url: config.url,
      publishableKey: config.anonKey,
      debug: false,
      authOptions: FlutterAuthClientOptions(
        // Session is stored in Keychain / EncryptedSharedPreferences.
        localStorage: _storage = SecureLocalStorage(
          persistSessionKey: 'sb-$host-auth-token',
        ),
        // Deep links are handled by DeepLinkService (getSessionFromUrl for OAuth).
        detectSessionInUri: false,
        autoRefreshToken: true,
        persistSession: true,
      ),
    );
    _client = supabase.client;

    if (kDebugMode) {
      debugPrint(
        'SafeShift Supabase initialized for ENV=${env.environment.label} '
        '(${config.isLocal ? 'local' : 'remote'})',
      );
    }
  }

  /// The initialized client. Throws if [ensureInitialized] has not run.
  static SupabaseClient get client {
    final existing = _client;
    if (existing != null) return existing;
    throw StateError('SupabaseInit.ensureInitialized() must be called first.');
  }
}
