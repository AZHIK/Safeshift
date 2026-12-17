import 'package:flutter_test/flutter_test.dart';
import 'package:safeshift_customer/features/ride/providers/ride_provider.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

VehicleTypeOption vehicle(double min, double max) => VehicleTypeOption(
  id: 'v-$min-$max',
  code: 'v_${min.round()}_${max.round()}',
  name: 'Vehicle',
  capacityKgMin: min,
  capacityKgMax: max,
);

void main() {
  group('canVehicleCarryCargo weight range', () {
    final pickup = vehicle(100, 1000);

    test('shows the vehicle when the weight is inside its range', () {
      expect(canVehicleCarryCargo(pickup, null, 500), isTrue);
    });

    test('includes both ends of the range', () {
      expect(canVehicleCarryCargo(pickup, null, 100), isTrue);
      expect(canVehicleCarryCargo(pickup, null, 1000), isTrue);
    });

    test('hides the vehicle when the load is too heavy', () {
      expect(canVehicleCarryCargo(pickup, null, 1000.5), isFalse);
    });

    test('hides the vehicle when the load is lighter than its minimum', () {
      expect(canVehicleCarryCargo(pickup, null, 99), isFalse);
    });

    test('shows every vehicle while no weight is entered', () {
      expect(canVehicleCarryCargo(pickup, null, null), isTrue);
    });

    test('treats a zero bound as not set', () {
      expect(canVehicleCarryCargo(vehicle(0, 500), null, 1), isTrue);
      expect(canVehicleCarryCargo(vehicle(50, 0), null, 5000), isTrue);
      expect(canVehicleCarryCargo(vehicle(50, 0), null, 10), isFalse);
    });
  });
}
