import 'package:flutter_test/flutter_test.dart';
import 'package:safeshift_customer/features/ride/providers/ride_provider.dart';
import 'package:safeshift_shared/safeshift_shared.dart';

VehicleTypeOption vehicle(String code, {double min = 0, double max = 0}) =>
    VehicleTypeOption(
      id: 'v-$code',
      code: code,
      name: code,
      capacityKgMin: min,
      capacityKgMax: max,
    );

void main() {
  group('canVehicleCarryCargo', () {
    test('ignores the vehicle weight range: weight is never asked for', () {
      expect(
        canVehicleCarryCargo(vehicle('truck', min: 1000, max: 7000), null),
        isTrue,
      );
      expect(canVehicleCarryCargo(vehicle('boda', max: 20), null), isTrue);
    });

    test('follows the cargo type allowed and prohibited vehicles', () {
      const fridge = CargoTypeOption(
        id: 'c1',
        code: 'appliance',
        name: 'Appliance',
        allowedVehicleTypeCodes: ['pickup', 'canter'],
        prohibitedVehicleTypeCodes: ['canter'],
      );
      expect(canVehicleCarryCargo(vehicle('pickup'), fridge), isTrue);
      expect(canVehicleCarryCargo(vehicle('boda'), fridge), isFalse);
      expect(canVehicleCarryCargo(vehicle('canter'), fridge), isFalse);
    });
  });
}
