import 'package:checks/checks.dart';
import 'package:driver_app/features/rides/domain/ride.dart';
import 'package:driver_app/features/rides/view/ride_format.dart';
import 'package:driver_app/l10n/l10n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

// docs/features/pay-as-you-go.md: span "Pay as you go"; fare
// "From ₹60 · ₹2/min after 15 min", final fare once completed.
void main() {
  tearDown(L10n.reset);

  group('RideFormat — pay as you go', () {
    test('its span is "Pay as you go", not the two hours its end time is '
        'planned at', () {
      for (final r in [
        payAsYouGo(),
        payAsYouGo(status: 'in_progress'),
        payAsYouGo(status: 'completed', minutes: 47),
      ]) {
        check(RideFormat.span(r)).equals('Pay as you go');
      }
    });

    test('its fare is the rate until the trip is completed', () {
      for (final status in const [
        'requested',
        'accepted',
        'arrived',
        'in_progress',
        'cancelled',
      ]) {
        check(
          RideFormat.fare(payAsYouGo(status: status)),
        ).equals('From ₹60 · ₹2/min after 15 min');
      }
    });

    test("the rate's numbers come from the ride's meter", () {
      // A luxury car.
      check(
        RideFormat.fare(payAsYouGo(perMinutePaise: 300)),
      ).equals('From ₹60 · ₹3/min after 15 min');

      // A rate this build has never seen, paise included.
      final other = Ride.tryParse(
        payAsYouGoJson()
          ..['farePaise'] = 8000
          ..['meter'] = {
            'minFarePaise': 8000,
            'includedMinutes': 20,
            'perMinutePaise': 250,
          },
      )!;
      check(RideFormat.fare(other)).equals('From ₹80 · ₹2.50/min after 20 min');
      check(
        RideFormat.meterRate(other.meter!),
      ).equals('From ₹80 · ₹2.50/min after 20 min');
    });

    test('once completed, its fare is the final fare', () {
      check(
        RideFormat.fare(payAsYouGo(status: 'completed', minutes: 47)),
      ).equals('₹124');
      check(
        RideFormat.fare(
          payAsYouGo(status: 'completed', minutes: 60, perMinutePaise: 300),
        ),
      ).equals('₹195');
    });

    test('without a readable meter, its fare is the plain amount', () {
      final bare = Ride.tryParse(payAsYouGoJson()..remove('meter'))!;
      check(RideFormat.fare(bare)).equals('₹60');
      check(RideFormat.booked(bare)).equals('Pay as you go');
    });

    test('other trips keep their fare and span', () {
      check(RideFormat.fare(ride())).equals('₹340');
      check(RideFormat.span(ride())).equals('3 h hire');
      check(RideFormat.booked(ride())).equals('3 h hire');
    });

    test('under its start time: the rate, then the time the trip took', () {
      check(
        RideFormat.booked(payAsYouGo()),
      ).equals('From ₹60 · ₹2/min after 15 min');
      check(
        RideFormat.booked(payAsYouGo(status: 'in_progress')),
      ).equals('From ₹60 · ₹2/min after 15 min');
      check(
        RideFormat.booked(payAsYouGo(status: 'completed', minutes: 47)),
      ).equals('47 min');
      check(
        RideFormat.booked(payAsYouGo(status: 'completed', minutes: 135)),
      ).equals('2 h 15 min');
    });

    test('a completed trip\'s fare reads line by line, and only the lines '
        'that were charged', () {
      List<(String, String)> lines({
        required int minutes,
        int nightPaise = 0,
        int perMinutePaise = 200,
      }) => RideFormat.meterLines(
        payAsYouGo(
          status: 'completed',
          minutes: minutes,
          nightPaise: nightPaise,
          perMinutePaise: perMinutePaise,
        ).meter!,
      );

      check(lines(minutes: 47)).deepEquals([
        ('First 15 min', '₹60'),
        ('Extra time (32 min × ₹2)', '₹64'),
      ]);
      check(lines(minutes: 47, nightPaise: 5000)).deepEquals([
        ('First 15 min', '₹60'),
        ('Extra time (32 min × ₹2)', '₹64'),
        ('Night charge', '₹50'),
      ]);
      check(lines(minutes: 60, perMinutePaise: 300)).deepEquals([
        ('First 15 min', '₹60'),
        ('Extra time (45 min × ₹3)', '₹135'),
      ]);
      // Over within the first 15 minutes: just the minimum.
      check(lines(minutes: 9)).deepEquals([('First 15 min', '₹60')]);
      // Still running: nothing to list yet.
      check(RideFormat.meterLines(payAsYouGo().meter!)).isEmpty();
    });

    test('reads in Hindi too', () {
      L10n.bind(lookupAppLocalizations(const Locale('hi')));

      check(RideFormat.span(payAsYouGo())).equals('जितना समय, उतना किराया');
      check(
        RideFormat.fare(payAsYouGo()),
      ).equals('₹60 से शुरू · 15 मिनट के बाद ₹2/मिनट');
      check(
        RideFormat.meterLines(
          payAsYouGo(status: 'completed', minutes: 47, nightPaise: 5000).meter!,
        ),
      ).deepEquals([
        ('पहले 15 मिनट', '₹60'),
        ('बाद का समय (32 मिनट × ₹2)', '₹64'),
        ('रात का चार्ज', '₹50'),
      ]);
    });

    test('has its own icon, not the unknown trip\'s', () {
      final icon = tripKindIcon(TripKind.payAsYouGo);
      for (final kind in TripKind.values) {
        if (kind != TripKind.payAsYouGo) {
          check(tripKindIcon(kind)).not((it) => it.equals(icon));
        }
      }
    });
  });

  group('RideFormat.paiseExact', () {
    test('whole rupees read like any amount; paise are kept, not rounded', () {
      check(RideFormat.paiseExact(200)).equals('₹2');
      check(RideFormat.paiseExact(6000)).equals('₹60');
      check(RideFormat.paiseExact(12345600)).equals('₹1,23,456');
      check(RideFormat.paiseExact(250)).equals('₹2.50');
      check(RideFormat.paiseExact(205)).equals('₹2.05');
      check(RideFormat.paiseExact(0)).equals('₹0');
    });
  });
}
