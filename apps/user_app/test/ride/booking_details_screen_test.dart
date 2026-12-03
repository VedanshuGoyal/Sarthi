import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sarthi_shared/sarthi_shared.dart';
import 'package:user_app/features/ride/data/cars_repository.dart';
import 'package:user_app/features/ride/domain/car.dart';
import 'package:user_app/features/ride/domain/car_type.dart';
import 'package:user_app/features/ride/domain/geo_point.dart';
import 'package:user_app/features/ride/domain/hire_booking.dart';
import 'package:user_app/features/ride/domain/pay_as_you_go_booking.dart';
import 'package:user_app/features/ride/domain/pickup_location.dart';
import 'package:user_app/features/ride/domain/round_trip_booking.dart';
import 'package:user_app/features/ride/domain/transmission.dart';
import 'package:user_app/features/ride/ride_providers.dart';
import 'package:user_app/features/ride/view/booking_details_screen.dart';
import 'package:user_app/features/ride/view/widgets/fare_summary.dart';
import 'package:user_app/features/ride/view/widgets/hours_selector.dart';
import 'package:user_app/features/ride/view_model/booking_details_view_model.dart';
import 'package:user_app/features/ride/view_model/saved_cars_view_model.dart';
import 'package:user_app/features/ride/view_model/trip_start_view_model.dart';
import 'package:user_app/l10n/l10n.dart';

import '../support/fake_location_repository.dart';

const _pickup = PickupLocation(
  address: 'Connaught Place, New Delhi',
  point: GeoPoint(latitude: 28.6315, longitude: 77.2167),
);

const _sedan = Car(
  id: 'c1',
  registration: 'DL01AB1234',
  type: CarType.sedan,
  transmission: Transmission.manual,
);

const _luxury = Car(
  id: 'c2',
  registration: 'DL53LX9000',
  type: CarType.luxury,
  transmission: Transmission.automatic,
);

/// Fills the pickup row as if GPS had found [_pickup], without the plugin.
Override _gpsPickup() => tripStartViewModelProvider.overrideWith(
  (ref) => TripStartViewModel(
    repository: FakeLocationRepository(),
    initialStart: _pickup,
  ),
);

/// Seeds the saved-car dropdown so no network request is made. The repository
/// is never invoked — the seeded state skips the load.
Override _savedCars({List<Car> cars = const [_sedan, _luxury]}) =>
    savedCarsViewModelProvider.overrideWith(
      (ref) =>
          SavedCarsViewModel(repository: CarsRepository(), initialCars: cars),
    );

/// [onOk] hears a confirmed by-the-hour booking, [onPayAsYouGo] a
/// pay-as-you-go one; with neither, confirming pops the screen.
///
/// [viewModel] replaces the form's view model. A test that reads an hourly
/// fare passes one with a fixed start and clock: the default start follows
/// the real clock, and in the evening the after-10pm charge changes the fare.
Future<void> _pump(
  WidgetTester tester, {
  ValueChanged<RoundTripBooking>? onOk,
  ValueChanged<PayAsYouGoBooking>? onPayAsYouGo,
  BookingDetailsViewModel Function()? viewModel,
}) {
  // A tall surface so the whole scrolling form is laid out at once, letting the
  // test read and tap any section without scrolling.
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        _savedCars(),
        _gpsPickup(),
        if (viewModel != null)
          bookingDetailsViewModelProvider.overrideWith((ref) => viewModel()),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BookingDetailsScreen(
          onConfirmed: onOk == null && onPayAsYouGo == null
              ? null
              : (_, hire) => switch (hire) {
                  HourlyHire(:final booking) => onOk?.call(booking),
                  PayAsYouGoHire(:final booking) => onPayAsYouGo?.call(booking),
                },
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('shows the options and disables confirm until a car is picked', (
    tester,
  ) async {
    await _pump(tester);

    // Every requested control is on screen.
    expect(
      find.text('Connaught Place, New Delhi'),
      findsOneWidget,
    ); // pickup echo
    // The saved-car dropdown awaits a pick, with the add-car entry point.
    expect(find.text('Select your car'), findsOneWidget);
    expect(find.text('Add a car'), findsOneWidget);
    // No "Select date/time" placeholder — the schedule is pre-filled.
    expect(find.text('Select date'), findsNothing);
    expect(find.text('Select time'), findsNothing);

    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
  });

  testWidgets('with no saved cars, the dropdown gives way to the add prompt', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [_savedCars(cars: const [])],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BookingDetailsScreen(),
        ),
      ),
    );

    expect(find.text('Select your car'), findsNothing);
    expect(find.textContaining('No saved cars yet'), findsOneWidget);
    expect(find.text('Add a car'), findsOneWidget);
  });

  testWidgets('the hours stepper increments the shown duration', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.widgetWithIcon(IconButton, Icons.add));
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('the fare updates as hours and car change', (tester) async {
    // A fixed midday start keeps the shown fares clear of the after-10pm charge.
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          _savedCars(),
          _gpsPickup(),
          bookingDetailsViewModelProvider.overrideWith(
            (ref) => BookingDetailsViewModel(
              initialScheduledAt: DateTime(2026, 7, 18, 12),
            ),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BookingDetailsScreen(),
        ),
      ),
    );

    // Standard preview at the default 2 hours (the fare carries a `*` marker).
    expect(find.textContaining('₹240'), findsOneWidget);

    // A third hour adds ₹100 at the standard rate.
    await tester.tap(find.widgetWithIcon(IconButton, Icons.add));
    await tester.pumpAndSettle();
    expect(find.textContaining('₹340'), findsOneWidget);

    // The luxury car re-prices the same 3 hours at the premium rate (330 + 110).
    await tester.tap(find.text('Select your car'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DL53LX9000 · Luxury · Automatic').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('₹440'), findsOneWidget);
  });

  testWidgets('tapping the fare marker explains that prices may vary', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.textContaining('Prices may vary'), findsNothing);
    await tester.tap(find.textContaining('*'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Prices may vary'), findsOneWidget);
    expect(
      find.textContaining('Time past your booked hours is charged by the hour'),
      findsOneWidget,
    );
  });

  testWidgets('picking a saved car enables confirm', (tester) async {
    await _pump(tester);

    // Disabled up front (no car), prompting for one.
    expect(find.text('Choose your car to continue.'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );

    await tester.tap(find.text('Select your car'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DL01AB1234 · Sedan · Manual').last);
    await tester.pumpAndSettle();

    expect(find.text('Choose your car to continue.'), findsNothing);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
  });

  testWidgets('the time field offers only quarter-hour slots', (tester) async {
    // A fixed midday start makes the built slots deterministic.
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          _savedCars(),
          _gpsPickup(),
          bookingDetailsViewModelProvider.overrideWith(
            (ref) => BookingDetailsViewModel(
              initialScheduledAt: DateTime(2026, 7, 18, 12),
              clock: () => DateTime(2026, 7, 18, 9),
            ),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BookingDetailsScreen(),
        ),
      ),
    );

    await tester.tap(find.widgetWithText(InkWell, '12:00 PM'));
    await tester.pumpAndSettle();
    expect(find.text('Trips start every 15 minutes.'), findsOneWidget);

    await tester.tap(find.text('12:15 PM'));
    await tester.pumpAndSettle();

    // The sheet closed and the schedule field shows the picked slot.
    expect(find.text('Trips start every 15 minutes.'), findsNothing);
    expect(find.text('12:15 PM'), findsOneWidget);
  });

  testWidgets('confirming returns the assembled booking', (tester) async {
    RoundTripBooking? received;
    await _pump(tester, onOk: (b) => received = b);

    // The schedule is pre-filled, so a car is all that's needed.
    await tester.tap(find.text('Select your car'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DL01AB1234 · Sedan · Manual').last);
    await tester.pumpAndSettle();

    await tester.tap(
      find.widgetWithText(SarthiPrimaryButton, 'Confirm booking'),
    );
    await tester.pumpAndSettle();

    expect(received, isNotNull);
    expect(received!.pickup.address, 'Connaught Place, New Delhi');
    expect(received!.car, _sedan);
    expect(received!.scheduledAt.isAfter(DateTime.now()), isTrue);
  });

  testWidgets('the pickup row shows the GPS spot, tappable to change', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Connaught Place, New Delhi'), findsOneWidget);
    expect(find.text('Pickup · tap to change'), findsOneWidget);
  });

  testWidgets('without a pickup, confirm waits for one', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          _savedCars(),
          // GPS found nothing usable (never located, no remembered spot).
          tripStartViewModelProvider.overrideWith(
            (ref) => TripStartViewModel(repository: FakeLocationRepository()),
          ),
          bookingDetailsViewModelProvider.overrideWith(
            (ref) => BookingDetailsViewModel(initialCar: _sedan),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BookingDetailsScreen(),
        ),
      ),
    );

    expect(find.text('Choose a pickup'), findsOneWidget);
    expect(find.text('Choose your pickup to continue.'), findsOneWidget);
    final confirm = tester.widget<SarthiPrimaryButton>(
      find.widgetWithText(SarthiPrimaryButton, 'Confirm booking'),
    );
    expect(confirm.onPressed, isNull);
  });

  testWidgets('changing the pickup keeps the other choices', (tester) async {
    RoundTripBooking? received;
    await _pump(tester, onOk: (b) => received = b);
    await tester.tap(find.text('Select your car'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DL01AB1234 · Sedan · Manual').last);
    await tester.pumpAndSettle();

    const elsewhere = PickupLocation(
      address: 'Khan Market, New Delhi',
      point: GeoPoint(latitude: 28.6003, longitude: 77.2270),
    );
    ProviderScope.containerOf(
      tester.element(find.byType(BookingDetailsScreen)),
    ).read(tripStartViewModelProvider).setStart(elsewhere);
    await tester.pumpAndSettle();
    expect(find.text('Khan Market, New Delhi'), findsOneWidget);

    await tester.tap(
      find.widgetWithText(SarthiPrimaryButton, 'Confirm booking'),
    );
    await tester.pumpAndSettle();
    expect(received!.pickup.address, 'Khan Market, New Delhi');
    expect(received!.car, _sedan);
  });

  group('pay as you go', () {
    Future<void> pickCar(WidgetTester tester, String car) async {
      await tester.tap(find.text('Select your car'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(car).last);
      await tester.pumpAndSettle();
    }

    Future<void> switchTo(WidgetTester tester, String mode) async {
      await tester.tap(find.widgetWithText(ChoiceChip, mode));
      await tester.pumpAndSettle();
    }

    bool selected(WidgetTester tester, String mode) => tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, mode))
        .selected;

    testWidgets('the switch hides the hours picker and shows the rate', (
      tester,
    ) async {
      // A fixed midday start keeps the hourly fare clear of the after-10pm
      // charge, whatever time the test runs at.
      await _pump(
        tester,
        viewModel: () => BookingDetailsViewModel(
          initialScheduledAt: DateTime(2026, 7, 18, 12),
          clock: () => DateTime(2026, 7, 18, 9),
        ),
      );

      // By the hour is the default, and reads as it always has.
      expect(selected(tester, 'By the hour'), isTrue);
      expect(selected(tester, 'Pay as you go'), isFalse);
      expect(find.byType(HoursSelector), findsOneWidget);
      expect(find.byType(FareSummary), findsOneWidget);
      expect(find.text('Hire a driver by the hour.'), findsOneWidget);
      expect(find.textContaining('₹240'), findsOneWidget);
      expect(find.textContaining('first 15 minutes'), findsNothing);
      expect(find.text('From ₹60'), findsNothing);

      await switchTo(tester, 'Pay as you go');

      expect(selected(tester, 'Pay as you go'), isTrue);
      expect(selected(tester, 'By the hour'), isFalse);
      expect(find.byType(HoursSelector), findsNothing);
      expect(find.text('Hire a driver by the hour.'), findsNothing);
      // The standard rate until a car is picked.
      expect(
        find.text('₹60 for the first 15 minutes, then ₹2 a minute'),
        findsOneWidget,
      );
      // The night charge isn't in that rate: it's spelled out beside it.
      expect(
        find.text(
          'After 10 PM a night charge is added: ₹50, plus ₹24 for each '
          'hour or part of one.',
        ),
        findsOneWidget,
      );
      // The bottom bar: the minimum and the per-minute rate, not the hourly
      // estimate.
      expect(find.byType(FareSummary), findsNothing);
      expect(find.text('From ₹60'), findsOneWidget);
      expect(find.text('₹2/min after 15 min'), findsOneWidget);
      expect(find.textContaining('₹240'), findsNothing);
      // The same hint and the same gate on the button.
      expect(find.text('Choose your car to continue.'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );

      // A luxury car is ₹3 a minute.
      await pickCar(tester, 'DL53LX9000 · Luxury · Automatic');
      expect(
        find.text('₹60 for the first 15 minutes, then ₹3 a minute'),
        findsOneWidget,
      );
      expect(find.text('From ₹60'), findsOneWidget);
      expect(find.text('₹3/min after 15 min'), findsOneWidget);
      expect(find.text('Choose your car to continue.'), findsNothing);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );

      // Back to by the hour: the picker and its estimate return, at the
      // hours left there (330 for 2 h in the luxury car).
      await switchTo(tester, 'By the hour');
      expect(find.byType(HoursSelector), findsOneWidget);
      expect(find.byType(FareSummary), findsOneWidget);
      expect(find.textContaining('first 15 minutes'), findsNothing);
      expect(find.text('From ₹60'), findsNothing);
    });

    testWidgets('a start that is too soon is refused with the same hint', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            _savedCars(),
            _gpsPickup(),
            bookingDetailsViewModelProvider.overrideWith(
              (ref) => BookingDetailsViewModel(
                initialMode: HireMode.payAsYouGo,
                initialCar: _sedan,
                initialScheduledAt: DateTime(2026, 7, 18, 6, 30),
                clock: () => DateTime(2026, 7, 18, 6),
              ),
            ),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: BookingDetailsScreen(),
          ),
        ),
      );

      expect(find.text('From ₹60'), findsOneWidget);
      expect(
        find.text(lookupAppLocalizations(const Locale('en')).scheduleTooSoon),
        findsOneWidget,
      );
      final confirm = tester.widget<SarthiPrimaryButton>(
        find.widgetWithText(SarthiPrimaryButton, 'Confirm booking'),
      );
      expect(confirm.onPressed, isNull);
    });

    testWidgets('confirm returns a pay-as-you-go booking', (tester) async {
      PayAsYouGoBooking? received;
      RoundTripBooking? hourly;
      await _pump(
        tester,
        onOk: (b) => hourly = b,
        onPayAsYouGo: (b) => received = b,
      );

      await switchTo(tester, 'Pay as you go');
      await pickCar(tester, 'DL01AB1234 · Sedan · Manual');
      await tester.tap(
        find.widgetWithText(SarthiPrimaryButton, 'Confirm booking'),
      );
      await tester.pumpAndSettle();

      expect(hourly, isNull);
      expect(received, isNotNull);
      expect(received!.pickup.address, 'Connaught Place, New Delhi');
      expect(received!.car, _sedan);
      expect(received!.scheduledAt.isAfter(DateTime.now()), isTrue);
      expect(received!.tariff.minFare, 60);
      expect(received!.tariff.includedMinutes, 15);
      expect(received!.tariff.perMinute, 2);
      final json = received!.toJson();
      expect(json['minFarePaise'], 6000);
      expect(json['perMinutePaise'], 200);
      expect(json.containsKey('hours'), isFalse);
      expect(json.containsKey('fare'), isFalse);
    });

    testWidgets('by default, confirming pops the page with the booking', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      HireBooking? popped;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [_savedCars(), _gpsPickup()],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  popped = await Navigator.of(context).push<HireBooking>(
                    MaterialPageRoute(
                      builder: (_) => const BookingDetailsScreen(),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await switchTo(tester, 'Pay as you go');
      await pickCar(tester, 'DL53LX9000 · Luxury · Automatic');
      await tester.tap(
        find.widgetWithText(SarthiPrimaryButton, 'Confirm booking'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BookingDetailsScreen), findsNothing);
      expect(popped, isA<PayAsYouGoHire>());
      final booking = (popped! as PayAsYouGoHire).booking;
      expect(booking.car, _luxury);
      expect(booking.toJson()['perMinutePaise'], 300);
    });
  });
}
