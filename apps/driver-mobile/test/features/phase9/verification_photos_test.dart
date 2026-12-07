import 'package:flutter_test/flutter_test.dart';
import 'package:safeshift_driver/features/phase9/presentation/verification_photos.dart';

void main() {
  test('photo content type matches what the buckets accept', () {
    expect(photoMimeType('png'), 'image/png');
    expect(photoMimeType('WEBP'), 'image/webp');
    expect(photoMimeType('jpg'), 'image/jpeg');
    expect(photoMimeType('heic'), 'image/jpeg');
  });

  test('vehicle photos are kept newest first', () {
    expect(mergeVehiclePhotoPaths([], ['a', 'b']), ['b', 'a']);
    expect(mergeVehiclePhotoPaths(['b', 'a'], ['c']), ['c', 'a', 'b']);
  });

  test('at most six vehicle photos are kept', () {
    final merged = mergeVehiclePhotoPaths(
      ['1', '2', '3', '4', '5'],
      ['6', '7', '8'],
    );
    expect(merged, ['8', '7', '6', '5', '4', '3']);
  });
}
