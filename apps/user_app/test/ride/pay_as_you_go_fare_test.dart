import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:user_app/features/ride/domain/car_type.dart';
import 'package:user_app/features/ride/domain/pay_as_you_go_fare.dart';

void main() {
  group('PayAsYouGoTariff', () {
    test('the rate per car type: ₹60 covers the first 15 minutes, then ₹2 a '
        'minute — ₹3 for a luxury car', () {
      for (final type in [CarType.hatchback, CarType.sedan, CarType.suv]) {
        final tariff = PayAsYouGoTariff.forCarType(type);
        check(because: '$type', tariff.minFare).equals(60);
        check(because: '$type', tariff.includedMinutes).equals(15);
        check(because: '$type', tariff.perMinute).equals(2);
      }

      final luxury = PayAsYouGoTariff.forCarType(CarType.luxury);
      check(luxury.minFare).equals(60);
      check(luxury.includedMinutes).equals(15);
      check(luxury.perMinute).equals(3);

      // Every car type is priced: none falls through to a missing rate.
      for (final type in CarType.values) {
        check(PayAsYouGoTariff.forCarType(type).perMinute).isGreaterThan(0);
      }
    });

    test('fareFor(minutes) at 0, 15, 16 and 60', () {
      const standard = PayAsYouGoTariff.standard;
      check(standard.fareFor(0)).equals(60);
      check(standard.fareFor(15)).equals(60);
      check(standard.fareFor(16)).equals(62);
      check(standard.fareFor(60)).equals(150);

      const luxury = PayAsYouGoTariff.luxury;
      check(luxury.fareFor(0)).equals(60);
      check(luxury.fareFor(15)).equals(60);
      check(luxury.fareFor(16)).equals(63);
      check(luxury.fareFor(60)).equals(195);

      // The spec's comparison table, standard car: 30 min, 2 h, 4 h.
      check(standard.fareFor(30)).equals(90);
      check(standard.fareFor(120)).equals(270);
      check(standard.fareFor(240)).equals(510);
      // A clock that ran backwards never takes the fare under the minimum.
      check(standard.fareFor(-5)).equals(60);
    });
  });
}
