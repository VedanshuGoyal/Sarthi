import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:user_app/features/ride/domain/car.dart';
import 'package:user_app/features/ride/domain/car_type.dart';
import 'package:user_app/features/ride/domain/geo_point.dart';
import 'package:user_app/features/ride/domain/hire_booking.dart';
import 'package:user_app/features/ride/domain/pickup_location.dart';
import 'package:user_app/features/ride/domain/transmission.dart';
import 'package:user_app/features/ride/view_model/booking_details_view_model.dart';

const _pickup = PickupLocation(
  address: 'Connaught Place, New Delhi',
  point: GeoPoint(latitude: 28.6315, longitude: 77.2167),
);

const _suv = Car(
  id: 'c1',
  registration: 'DL01AB1234',
  type: CarType.suv,
  transmission: Transmission.automatic,
);

const _sedan = Car(
  id: 'c2',
  registration: 'DL05MN0007',
  type: CarType.sedan,
  transmission: Transmission.manual,
);

const _luxury = Car(
  id: 'c3',
  registration: 'DL53LX9000',
  type: CarType.luxury,
  transmission: Transmission.automatic,
);

void main() {
  group('BookingDetailsViewModel', () {
    test('defaults: 2 hours, pre-filled time, awaiting a car', () {
      final vm = BookingDetailsViewModel();
      check(vm.hours).equals(2);
      check(vm.car).isNull();
      // The start time is pre-filled, so only the car is still needed.
      check(vm.scheduledAt).isNotNull();
      check(vm.canConfirm).isFalse();
      check(vm.bookingFrom(_pickup)).isNull();
    });

    test('defaultScheduledAt is one hour out, rounded to the nearest 15 min', () {
      // 10:07 → +1h = 11:07 → nearest quarter = 11:00.
      check(
        BookingDetailsViewModel.defaultScheduledAt(
          DateTime(2026, 7, 16, 10, 7),
        ),
      ).equals(DateTime(2026, 7, 16, 11, 0));
      // 10:08 → +1h = 11:08 → nearest quarter = 11:15.
      check(
        BookingDetailsViewModel.defaultScheduledAt(
          DateTime(2026, 7, 16, 10, 8),
        ),
      ).equals(DateTime(2026, 7, 16, 11, 15));
      // 23:53 → +1h = 00:53 next day → nearest quarter = 01:00, seconds dropped.
      check(
        BookingDetailsViewModel.defaultScheduledAt(
          DateTime(2026, 7, 16, 23, 53, 40),
        ),
      ).equals(DateTime(2026, 7, 17, 1, 0));
    });

    test('hours clamp to the allowed range and notify only on change', () {
      final vm = BookingDetailsViewModel();
      var notifications = 0;
      vm.addListener(() => notifications++);

      vm.decrementHours(); // 2 -> 1
      check(vm.hours).equals(1);
      check(vm.canDecrementHours).isFalse();

      vm.decrementHours(); // already at min: no-op, no notification
      check(vm.hours).equals(1);
      check(notifications).equals(1);

      vm.setHours(999); // clamps to max
      check(vm.hours).equals(BookingDetailsViewModel.maxHours);
      check(vm.canIncrementHours).isFalse();
    });

    test('picking a car is enough to confirm (time is pre-filled)', () {
      final vm = BookingDetailsViewModel();
      check(vm.canConfirm).isFalse();

      vm.selectCar(_suv);
      check(vm.canConfirm).isTrue();

      final booking = vm.bookingFrom(_pickup);
      check(booking).isNotNull();
      check(booking!.car).equals(_suv);
      check(booking.hours).equals(2);
      check(booking.scheduledAt).equals(vm.scheduledAt);
      check(booking.pickup.address).equals('Connaught Place, New Delhi');
    });

    // A fixed midday start keeps these fares free of the after-10pm surcharge.
    final noon = DateTime(2026, 7, 18, 12);

    // "Now" for the seeded July starts — early that morning, so they're
    // bookable.
    DateTime julyMorning() => DateTime(2026, 7, 18, 6);

    test(
      'fare tracks the hours at the standard rate until a car is chosen',
      () {
        final vm = BookingDetailsViewModel(initialScheduledAt: noon);
        vm.setHours(1);
        check(vm.fare).equals(139);
        vm.setHours(2);
        check(vm.fare).equals(240);
        vm.setHours(3); // +100 from the third hour on
        check(vm.fare).equals(340);
        vm.setHours(5);
        check(vm.fare).equals(540);
      },
    );

    test(
      'choosing a luxury car re-prices at the premium rate and quotes it',
      () {
        final vm = BookingDetailsViewModel(
          initialScheduledAt: noon,
          clock: julyMorning,
        );
        vm.setHours(3);
        check(vm.fare).equals(340); // standard preview

        vm.selectCar(_luxury);
        check(vm.fare).equals(440); // 330 + 110

        // A non-luxury pick falls back to the standard rate.
        vm.selectCar(_sedan);
        check(vm.fare).equals(340);

        // The confirmed booking carries the quoted fare.
        check(vm.bookingFrom(_pickup)!.fare).equals(340);
      },
    );

    test('a ride running past 10pm adds the flat + per-night-hour surcharge', () {
      // Starts 8pm for 3h → finishes 11pm: 1 hour after 10pm.
      final vm = BookingDetailsViewModel(
        initialHours: 3,
        initialScheduledAt: DateTime(2026, 7, 18, 20),
      );
      check(vm.baseFare).equals(340);
      check(vm.nightSurcharge).equals(74); // 50 + 24×1
      check(vm.fare).equals(414);

      // A later start drives more night hours: 11pm for 2h → 1am = 2 night hours.
      vm.setHours(2);
      vm.setScheduledAt(DateTime(2026, 7, 18, 23));
      check(vm.baseFare).equals(240);
      check(vm.nightSurcharge).equals(98); // 50 + 24×2
      check(vm.fare).equals(338);
    });

    test('a ride finishing by 10pm carries no night surcharge', () {
      final vm = BookingDetailsViewModel(
        initialHours: 2,
        initialScheduledAt: DateTime(2026, 7, 18, 20), // 8pm–10pm exactly
      );
      check(vm.nightSurcharge).equals(0);
      check(vm.fare).equals(240);
    });

    test('honours seeded initial state', () {
      final vm = BookingDetailsViewModel(
        initialHours: 6,
        initialScheduledAt: DateTime(2026, 7, 18, 9, 30),
        initialCar: _luxury,
        clock: julyMorning,
      );
      check(vm.canConfirm).isTrue();
      check(vm.hours).equals(6);
      check(vm.car).equals(_luxury);
    });

    test('a start under 45 minutes away blocks confirming', () {
      final vm = BookingDetailsViewModel(
        initialScheduledAt: DateTime(2026, 7, 18, 6, 30),
        initialCar: _sedan,
        clock: julyMorning, // 06:00
      );
      check(vm.isTooSoon).isTrue();
      check(vm.canConfirm).isFalse();
      check(vm.bookingFrom(_pickup)).isNull();

      // 06:45 is the earliest slot offered; 06:30 isn't.
      check(vm.isStartAvailable(DateTime(2026, 7, 18, 6, 45))).isTrue();
      check(vm.isStartAvailable(DateTime(2026, 7, 18, 6, 30))).isFalse();

      vm.setScheduledAt(DateTime(2026, 7, 18, 6, 45));
      check(vm.canConfirm).isTrue();
    });
  });

  group('BookingDetailsViewModel, pay as you go', () {
    final noon = DateTime(2026, 7, 18, 12);

    // "Now" for the seeded July starts: 06:00 that morning.
    DateTime julyMorning() => DateTime(2026, 7, 18, 6);

    test('starts by the hour; switching mode notifies only on a change', () {
      final vm = BookingDetailsViewModel();
      check(vm.mode).equals(HireMode.byTheHour);
      check(vm.isPayAsYouGo).isFalse();

      var notifications = 0;
      vm.addListener(() => notifications++);

      vm.setMode(HireMode.payAsYouGo);
      check(vm.mode).equals(HireMode.payAsYouGo);
      check(vm.isPayAsYouGo).isTrue();
      check(notifications).equals(1);

      vm.setMode(HireMode.payAsYouGo); // already there: no-op
      check(notifications).equals(1);

      vm.setMode(HireMode.byTheHour);
      check(vm.mode).equals(HireMode.byTheHour);
      check(notifications).equals(2);

      check(
        BookingDetailsViewModel(initialMode: HireMode.payAsYouGo).mode,
      ).equals(HireMode.payAsYouGo);
    });

    test('the rate shown is the standard one until a car is picked, and ₹3 a '
        'minute for a luxury car', () {
      final vm = BookingDetailsViewModel(initialMode: HireMode.payAsYouGo);
      check(vm.payAsYouGoTariff.minFare).equals(60);
      check(vm.payAsYouGoTariff.includedMinutes).equals(15);
      check(vm.payAsYouGoTariff.perMinute).equals(2);

      vm.selectCar(_luxury);
      check(vm.payAsYouGoTariff.minFare).equals(60);
      check(vm.payAsYouGoTariff.perMinute).equals(3);

      vm.selectCar(_suv);
      check(vm.payAsYouGoTariff.perMinute).equals(2);
    });

    test('payAsYouGoFrom(pickup) is null until a car is picked and the start '
        "isn't too soon", () {
      final vm = BookingDetailsViewModel(
        initialMode: HireMode.payAsYouGo,
        initialScheduledAt: DateTime(2026, 7, 18, 6, 30),
        clock: julyMorning, // 06:00
      );
      // No car yet.
      check(vm.payAsYouGoFrom(_pickup)).isNull();
      check(vm.hireFrom(_pickup)).isNull();

      // A car, but the start is under 45 minutes away.
      vm.selectCar(_luxury);
      check(vm.isTooSoon).isTrue();
      check(vm.payAsYouGoFrom(_pickup)).isNull();
      check(vm.hireFrom(_pickup)).isNull();

      vm.setScheduledAt(noon);
      final booking = vm.payAsYouGoFrom(_pickup);
      check(booking).isNotNull();
      check(booking!.pickup).equals(_pickup);
      check(booking.car).equals(_luxury);
      check(booking.scheduledAt).equals(noon);
      // The rate the page showed for that car.
      check(booking.tariff.minFare).equals(60);
      check(booking.tariff.includedMinutes).equals(15);
      check(booking.tariff.perMinute).equals(3);
      final json = booking.toJson();
      check(json['perMinutePaise']).equals(300);
      check(json.keys).not((keys) => keys.contains('hours'));
      check(json.keys).not((keys) => keys.contains('fare'));
    });

    test('the confirm button books whichever mode is selected', () {
      final vm = BookingDetailsViewModel(
        initialHours: 3,
        initialScheduledAt: noon,
        initialCar: _sedan,
        clock: julyMorning,
      );
      check(
        vm.hireFrom(_pickup),
      ).isA<HourlyHire>().has((h) => h.booking.hours, 'hours').equals(3);

      vm.setMode(HireMode.payAsYouGo);
      check(vm.hireFrom(_pickup))
          .isA<PayAsYouGoHire>()
          .has((h) => h.booking.tariff.perMinute, 'perMinute')
          .equals(2);
    });

    test('the by-the-hour booking is unchanged by the switch', () {
      final vm = BookingDetailsViewModel(
        initialHours: 3,
        initialScheduledAt: DateTime(2026, 7, 18, 20), // 8pm–11pm
        initialCar: _luxury,
        clock: julyMorning,
      );
      Map<String, dynamic> hourly() => vm.bookingFrom(_pickup)!.toJson();
      final before = hourly();
      check(before['hours']).equals(3);
      // 330 + 110 at the luxury rate, plus 50 + 24 for the hour past 10pm.
      check(before['fare']).equals(514);
      check(vm.fare).equals(514);

      // While pay as you go is selected the hourly choices are kept as they
      // were…
      vm.setMode(HireMode.payAsYouGo);
      check(vm.hours).equals(3);
      check(vm.fare).equals(514);
      check(hourly()).deepEquals(before);

      // …and switching back books exactly what it would have.
      vm.setMode(HireMode.byTheHour);
      check(hourly()).deepEquals(before);
      check(vm.hireFrom(_pickup))
          .isA<HourlyHire>()
          .has((h) => h.booking.toJson(), 'toJson')
          .deepEquals(before);
    });
  });
}
