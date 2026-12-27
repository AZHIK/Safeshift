import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:safeshift_customer/features/services/domain/service_booking.dart';
import 'package:safeshift_customer/features/services/presentation/service_intake.dart';
import 'package:safeshift_customer/features/services/providers/service_booking_provider.dart';

void main() {
  group('ServiceBooking', () {
    test('api values match the database enum', () {
      expect(SafeShiftService.values.map((s) => s.apiValue), [
        'kuhama',
        'after_shopping',
        'tuma_mkoani',
        'pokea_mkoani',
        'delivery',
      ]);
      expect(
        SafeShiftService.fromApi('pokea_mkoani'),
        SafeShiftService.pokeaMkoani,
      );
      expect(SafeShiftService.fromApi('general'), isNull);
    });

    test('a move needs a size and a time at least 2 hours ahead', () {
      final now = DateTime(2027, 1, 2, 8);
      const house = ServiceBooking(
        service: SafeShiftService.kuhama,
        details: {'move_kind': 'house'},
      );
      expect(house.missing(now: now), 'Choose the house size.');

      final sized = house.withDetail('move_size', 'room');
      expect(sized.missing(now: now), 'Choose when you are moving.');
      expect(
        sized.missing(now: now, scheduledAt: now.add(const Duration(hours: 1))),
        'Book a move at least 2 hours ahead.',
      );
      expect(
        sized.missing(now: now, scheduledAt: now.add(const Duration(hours: 3))),
        isNull,
      );
      expect(sized.apiDetails, {'move_kind': 'house', 'move_size': 'room'});
    });

    test('shopping asks nothing; the others ask only the essentials', () {
      expect(
        const ServiceBooking(service: SafeShiftService.afterShopping).missing(),
        isNull,
      );
      const tuma = ServiceBooking(
        service: SafeShiftService.tumaMkoani,
        details: {'bus_operator': 'Example Coach', 'destination_town': 'Mbeya'},
      );
      expect(tuma.missing(), isNotNull);
      final withPhone = tuma.withDetail('receiver_phone', '0712 345 678');
      expect(withPhone.missing(), isNotNull, reason: 'station still missing');
      expect(
        withPhone.withDetail('receiving_station', 'Mbeya bus stand').missing(),
        isNull,
      );
      expect(
        const ServiceBooking(
          service: SafeShiftService.pokeaMkoani,
          details: {'bus_operator': 'Example Coach', 'waybill_number': 'A1'},
        ).missing(),
        isNull,
      );
      expect(
        const ServiceBooking(
          service: SafeShiftService.delivery,
          details: {'recipient_name': 'Asha', 'recipient_phone': '0712345678'},
        ).missing(),
        isNull,
      );
    });

    test('a blank detail is removed', () {
      const booking = ServiceBooking(
        service: SafeShiftService.delivery,
        details: {'recipient_name': 'Asha'},
      );
      expect(booking.withDetail('recipient_name', '  ').details, isEmpty);
    });
  });

  testWidgets(
    'home tiles show the four main services and mark the chosen one',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: ServiceTiles())),
        ),
      );

      for (final label in ['Moving', 'Shopping', 'Delivery']) {
        expect(find.text(label), findsOneWidget);
      }
      // Tuma mkoani waits for the bus companies' systems.
      expect(find.text('Upcountry'), findsNothing);

      container
          .read(serviceBookingProvider.notifier)
          .select(const ServiceBooking(service: SafeShiftService.delivery));
      await tester.pump();

      bool selected(String label) => tester
          .widget<Semantics>(
            find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.label == label,
            ),
          )
          .properties
          .selected!;
      expect(selected('Delivery'), isTrue);
      expect(selected('Moving'), isFalse);
    },
  );

  testWidgets('kuhama asks only house or office, size and when, inline', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(children: [ServiceTiles(), ServiceDetailsPanel()]),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Moving'));
    await tester.pumpAndSettle();

    // Same screen: no route pushed, no sheet opened.
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('House'), findsOneWidget);
    expect(find.text('Office'), findsOneWidget);
    expect(find.text('How big?'), findsOneWidget);
    expect(find.text('When?'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('2 bedrooms'));
    await tester.pump();
    expect(
      container.read(serviceBookingProvider)!.details['move_size'],
      'two_bedroom',
    );

    await tester.tap(find.text('Office'));
    await tester.pump();
    expect(find.text('Small office'), findsOneWidget);
    expect(container.read(serviceBookingProvider)!.details, {
      'move_kind': 'office',
    });

    // Tapping the chosen tile again removes the service.
    await tester.tap(find.text('Moving'));
    await tester.pump();
    expect(container.read(serviceBookingProvider), isNull);
    expect(find.text('How big?'), findsNothing);
  });
}
