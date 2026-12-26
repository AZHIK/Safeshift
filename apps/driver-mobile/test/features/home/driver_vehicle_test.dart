import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:safeshift_driver/features/home/data/driver_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  /// A repository whose server answers every call with [body].
  Future<DriverRepository> answering(Object? body) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await request.drain<void>();
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(body));
      await request.response.close();
    });
    final client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(() async {
      await client.dispose();
      await server.close(force: true);
    });
    return DriverRepository(client);
  }

  test('a driver without a vehicle gets none, not an error', () async {
    expect(await (await answering(null)).vehicle(), isNull);
  });

  test('the vehicle is read', () async {
    final repository = await answering({
      'id': 'v1',
      'registration_number': 'T 123 ABC',
      'verification_status': 'verified',
    });
    final vehicle = await repository.vehicle();
    expect(vehicle?.registrationNumber, 'T 123 ABC');
    expect(vehicle?.verificationStatus, 'verified');
  });
}
