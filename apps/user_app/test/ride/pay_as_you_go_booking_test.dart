import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:user_app/features/ride/domain/car.dart';
import 'package:user_app/features/ride/domain/car_type.dart';
import 'package:user_app/features/ride/domain/geo_point.dart';
import 'package:user_app/features/ride/domain/pay_as_you_go_booking.dart';
import 'package:user_app/features/ride/domain/pay_as_you_go_fare.dart';
import 'package:user_app/features/ride/domain/pickup_location.dart';
import 'package:user_app/features/ride/domain/round_trip_booking.dart';
import 'package:user_app/features/ride/domain/transmission.dart';

const _pickup = PickupLocation(
  address: '12 MG Road',
  point: GeoPoint(latitude: 12.97, longitude: 77.59),
);

const _sedan = Car(
  id: 'c1',
  registration: 'KA01AB1234',
  type: CarType.sedan,
  transmission: Transmission.manual,
);

/// [details] as it goes over the wire.
Map<String, dynamic> _wire(Map<String, dynamic> details) =>
    jsonDecode(jsonEncode(details)) as Map<String, dynamic>;

void main() {
  group('PayAsYouGoBooking.toJson', () {
    final start = DateTime.utc(2026, 12, 3, 5);

    test('is the payAsYouGo request: pickup, start, car and the rate in '
        'paise — no hours, no fare', () {
      final json = _wire(
        PayAsYouGoBooking(
          pickup: _pickup,
          scheduledAt: start,
          car: _sedan,
          tariff: PayAsYouGoTariff.standard,
        ).toJson(),
      );

      check(json).deepEquals({
        'pickup': {
          'address': '12 MG Road',
          'point': {'latitude': 12.97, 'longitude': 77.59},
        },
        'scheduledAt': '2026-12-03T05:00:00.000Z',
        // The saved car's id rides along, as on a Round Trip.
        'car': {
          'id': 'c1',
          'registration': 'KA01AB1234',
          'carType': 'sedan',
          'transmission': 'manual',
        },
        'minFarePaise': 6000,
        'includedMinutes': 15,
        'perMinutePaise': 200,
      });
      check(json.keys).not((keys) => keys.contains('hours'));
      check(json.keys).not((keys) => keys.contains('fare'));
      // Money goes as whole paise, never as a fraction.
      check(json['minFarePaise']).isA<int>();
      check(json['perMinutePaise']).isA<int>();
    });

    test('encodes pickup, start and car exactly as a Round Trip does', () {
      // A local wall time: it goes as the instant, in UTC.
      final local = DateTime(2026, 12, 3, 10, 30);
      final payAsYouGo = _wire(
        PayAsYouGoBooking(
          pickup: _pickup,
          scheduledAt: local,
          car: _sedan,
          tariff: PayAsYouGoTariff.standard,
        ).toJson(),
      );
      final roundTrip = _wire(
        RoundTripBooking(
          pickup: _pickup,
          hours: 2,
          scheduledAt: local,
          car: _sedan,
          fare: 240,
        ).toJson(),
      );
      for (final key in const ['pickup', 'scheduledAt', 'car']) {
        check(because: key, payAsYouGo[key]).isNotNull();
        check(
          because: key,
          jsonEncode(payAsYouGo[key]),
        ).equals(jsonEncode(roundTrip[key]));
      }
      check(payAsYouGo['scheduledAt'] as String).endsWith('Z');
    });

    test('a luxury car goes with its ₹3-a-minute rate', () {
      final json = _wire(
        PayAsYouGoBooking(
          pickup: _pickup,
          scheduledAt: start,
          car: const Car(
            id: 'c2',
            registration: 'KA53LX9000',
            type: CarType.luxury,
            transmission: Transmission.automatic,
          ),
          tariff: PayAsYouGoTariff.luxury,
        ).toJson(),
      );
      check(json['minFarePaise']).equals(6000);
      check(json['includedMinutes']).equals(15);
      check(json['perMinutePaise']).equals(300);
    });
  });
}
