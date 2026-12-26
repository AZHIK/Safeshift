import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:safeshift_driver/features/home/data/driver_repository.dart';
import 'package:safeshift_driver/features/vehicle/presentation/widgets/vehicle_photo_gallery.dart';
import 'package:safeshift_driver/features/vehicle/providers/vehicle_provider.dart';

class _Vehicle extends VehicleNotifier {
  _Vehicle(this.photos);
  final List<String> photos;

  @override
  Future<DriverVehicleSnapshot?> build() async => DriverVehicleSnapshot(
    id: 'v1',
    registrationNumber: 'T 123 ABC',
    vehicleType: 'Boda',
    verificationStatus: 'verified',
    photoUrls: photos,
  );
}

void main() {
  Future<void> show(WidgetTester tester, List<String> photos) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vehicleStateProvider.overrideWith(() => _Vehicle(photos))],
        child: const MaterialApp(home: Scaffold(body: VehiclePhotoGallery())),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('photos are shown, counted and enlarged', (tester) async {
    await show(tester, ['https://x.test/1.jpg', 'https://x.test/2.jpg']);
    final image = tester.widget<Image>(find.byType(Image).first);
    expect((image.image as NetworkImage).url, 'https://x.test/1.jpg');
    expect(find.text('1 / 2'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-700, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);

    await tester.tap(find.byType(PageView));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
  });

  testWidgets('a vehicle without photos says so', (tester) async {
    await show(tester, const []);
    expect(find.text('No vehicle photo yet.'), findsOneWidget);
  });
}
