// A pay-as-you-go ride on its Activity card and its own screen: the rate
// before the trip, the minutes and the amount so far while it's on, the fare
// lines that add up once it's done, and what "End trip now" says it costs.

import 'package:checks/checks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sarthi_shared/sarthi_shared.dart';
import 'package:user_app/features/ride/domain/my_booking.dart';
import 'package:user_app/features/ride/ride_providers.dart';
import 'package:user_app/features/ride/view/ride_details_screen.dart';
import 'package:user_app/features/ride/view/widgets/end_trip_dialog.dart';
import 'package:user_app/features/ride/view/widgets/my_ride_card.dart';
import 'package:user_app/features/ride/view/widgets/receipt_card.dart';
import 'package:user_app/features/ride/view/widgets/ride_format.dart';
import 'package:user_app/features/ride/view_model/my_bookings_view_model.dart';
import 'package:user_app/features/ride/view_model/ride_details_view_model.dart';
import 'package:user_app/l10n/l10n.dart';

import '../support/fake_booking_server.dart';

Widget _app(Widget home, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: SkylineTheme.light(),
        home: home,
      ),
    );

/// Pumps the details screen of `b1` over [server], with the list loaded as
/// Activity would have it.
Future<void> _pumpRide(
  WidgetTester tester,
  FakeBookingServer server, {
  bool settle = true,
}) async {
  // A tall surface, so the whole screen is laid out at once.
  tester.view.physicalSize = const Size(1200, 3600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  // A fresh scope: the ride's view model is cached by id.
  await tester.pumpWidget(const SizedBox());
  final repo = server.repository();
  final bookings = MyBookingsViewModel(repository: repo);
  await tester.runAsync(bookings.load);
  await tester.pumpWidget(
    _app(
      const RideDetailsScreen(bookingId: 'b1'),
      overrides: [
        bookingRepositoryProvider.overrideWithValue(repo),
        myBookingsViewModelProvider.overrideWith((ref) => bookings),
      ],
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Pumps the Activity card of [booking], reading a running meter at [now].
Future<void> _pumpCard(
  WidgetTester tester,
  MyBooking booking, {
  DateTime? now,
}) async {
  // A fresh tree, whatever was pumped before.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    _app(
      Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(Skyline.s20),
          children: [MyRideCard(booking: booking, now: now)],
        ),
      ),
    ),
  );
}

bool _shows(String text) => find.text(text).evaluate().isNotEmpty;

bool _showsAny(String part) => find.textContaining(part).evaluate().isNotEmpty;

/// The rupees beside [label] in the first [within] on screen: the amount at
/// the end of the label's row.
int _rupeesBeside(WidgetTester tester, Type within, String label) {
  final row = find
      .ancestor(
        of: find.descendant(
          of: find.byType(within),
          matching: find.text(label),
        ),
        matching: find.byType(Row),
      )
      .first;
  final texts = tester
      .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
      .map((t) => t.data!)
      .toList();
  check(because: 'the row of "$label"', texts.first).equals(label);
  return int.parse(texts.last.replaceAll('₹', ''));
}

/// A trip that started [ago], still on.
Map<String, dynamic> _onTrip(Duration ago, {int perMinutePaise = 200}) =>
    payAsYouGoJson(
      status: 'in_progress',
      startedAt: DateTime.now().toUtc().subtract(ago).toIso8601String(),
      perMinutePaise: perMinutePaise,
    );

/// 47 minutes, daytime: ₹60 + 32 × ₹2 = ₹124.
Map<String, dynamic> _done({
  String paymentStatus = 'due',
  int minutes = 47,
  int perMinutePaise = 200,
  int nightPaise = 0,
}) => payAsYouGoJson(
  status: 'completed',
  startedAt: '2030-10-26T05:02:00Z',
  completedAt: '2030-10-26T05:49:50Z',
  minutes: minutes,
  perMinutePaise: perMinutePaise,
  nightPaise: nightPaise,
  paymentStatus: paymentStatus,
  payment: paymentStatus == 'paid' ? {'mode': 'UPI_INTENT'} : null,
);

const _endNote =
    'You pay ₹60 for the first 15 minutes, then ₹2 for each minute after.';

void main() {
  group('before the trip', () {
    testWidgets('the ride screen says "Pay as you go" and its rate, with no '
        'hours and no end time', (tester) async {
      await _pumpRide(tester, FakeBookingServer([payAsYouGoJson(otp: '4821')]));

      // The app bar and the Trip row.
      check(find.text('Pay as you go').evaluate().length).equals(2);
      check(_shows('From ₹60 · ₹2/min after 15 min')).isTrue();
      // The ₹60 it's stored at isn't shown as an estimate of the fare.
      check(_shows('≈ ₹60')).isFalse();
      // No booked hours, no duration from the two hours held for it.
      check(_shows('Booked for')).isFalse();
      check(_shows('Est. duration')).isFalse();
      check(_showsAny('2 h')).isFalse();
      check(_shows('Ravi is your driver')).isTrue();
      check(_shows('Cancel ride')).isTrue();
    });

    testWidgets("the rate is the booking's own, not the app's", (tester) async {
      // Booked at another rate: ₹75 for 20 minutes, then ₹3 a minute.
      final json = payAsYouGoJson(
        minFarePaise: 7500,
        includedMinutes: 20,
        perMinutePaise: 300,
      );
      await _pumpRide(tester, FakeBookingServer([json]));
      check(_shows('From ₹75 · ₹3/min after 20 min')).isTrue();
      check(_showsAny('₹60')).isFalse();

      await _pumpCard(tester, MyBooking.tryParse(json)!);
      check(_shows('Pay as you go')).isTrue();
      check(_shows('From ₹75 · ₹3/min after 20 min')).isTrue();
    });

    testWidgets('a request still finding a driver shows the rate on its '
        'card', (tester) async {
      await _pumpCard(
        tester,
        MyBooking.tryParse(
          payAsYouGoJson(status: 'requested', withDriver: false),
        )!,
      );
      check(_shows('Pay as you go')).isTrue();
      check(_shows('From ₹60 · ₹2/min after 15 min')).isTrue();
      check(_showsAny('so far')).isFalse();
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('in progress', () {
    testWidgets('the ride screen shows the minutes and the amount so far, '
        'as approximate', (tester) async {
      // 47 min 20 s on the road: ₹60 + 32 × ₹2.
      await _pumpRide(
        tester,
        FakeBookingServer([_onTrip(const Duration(minutes: 47, seconds: 20))]),
      );
      check(_shows('On your trip')).isTrue();
      check(
        _shows(
          '47 min so far, about ₹124. Any night charge is added when the '
          'trip ends.',
        ),
      ).isTrue();
      // The rate stays in the trip details.
      check(_shows('From ₹60 · ₹2/min after 15 min')).isTrue();
      check(_shows('Booked for')).isFalse();
      check(_shows('Est. duration')).isFalse();
      check(_shows('End trip now')).isTrue();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a luxury car runs at its own rate, and the first 15 '
        'minutes cost the minimum', (tester) async {
      await _pumpRide(
        tester,
        FakeBookingServer([
          _onTrip(
            const Duration(minutes: 60, seconds: 20),
            perMinutePaise: 300,
          ),
        ]),
      );
      // ₹60 + 45 × ₹3.
      check(_showsAny('60 min so far, about ₹195.')).isTrue();
      await tester.pumpWidget(const SizedBox());

      await _pumpRide(
        tester,
        FakeBookingServer([_onTrip(const Duration(minutes: 9, seconds: 20))]),
      );
      check(_showsAny('9 min so far, about ₹60.')).isTrue();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('however long it runs, it is never "past its booked time"', (
      tester,
    ) async {
      await _pumpRide(
        tester,
        FakeBookingServer([_onTrip(const Duration(hours: 5, seconds: 20))]),
      );
      check(_showsAny('past your booked time')).isFalse();
      // ₹60 + 285 × ₹2.
      check(_showsAny('300 min so far, about ₹630.')).isTrue();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the Activity card shows them too', (tester) async {
      final started = DateTime.utc(2030, 10, 26, 5, 2);
      final booking = MyBooking.tryParse(
        payAsYouGoJson(
          status: 'in_progress',
          startedAt: started.toIso8601String(),
        ),
      )!;
      await _pumpCard(
        tester,
        booking,
        now: started.add(const Duration(minutes: 47, seconds: 50)),
      );
      check(_shows('Pay as you go')).isTrue();
      check(_shows('47 min so far · about ₹124')).isTrue();
      check(_shows('From ₹60 · ₹2/min after 15 min')).isFalse();

      // A minute on, the card reads a minute more.
      await _pumpCard(
        tester,
        booking,
        now: started.add(const Duration(minutes: 48, seconds: 50)),
      );
      check(_shows('48 min so far · about ₹126')).isTrue();
    });

    test('the view model reads the meter at its clock', () {
      final started = DateTime.utc(2030, 10, 26, 5, 2);
      var now = started.add(const Duration(minutes: 47, seconds: 50));
      final server = FakeBookingServer([
        payAsYouGoJson(
          status: 'in_progress',
          startedAt: started.toIso8601String(),
        ),
      ]);
      final repo = server.repository();
      final vm = RideDetailsViewModel(
        repository: repo,
        bookings: MyBookingsViewModel(
          repository: repo,
          initialBookings: [MyBooking.tryParse(server.bookings.single)!],
        ),
        bookingId: 'b1',
        now: () => now,
      );
      addTearDown(vm.dispose);

      check(vm.meterMinutesSoFar).equals(47);
      check(vm.meterSoFarPaise).equals(12400);
      check(vm.isPastBookedTime).isFalse();
      now = started.add(const Duration(hours: 1));
      check(vm.meterMinutesSoFar).equals(60);
      check(vm.meterSoFarPaise).equals(15000);

      // A trip by the hour has no meter to read.
      final hourly = FakeBookingServer([
        bookingJson(
          status: 'in_progress',
          startedAt: started.toIso8601String(),
        ),
      ]);
      final hourlyRepo = hourly.repository();
      final other = RideDetailsViewModel(
        repository: hourlyRepo,
        bookings: MyBookingsViewModel(
          repository: hourlyRepo,
          initialBookings: [MyBooking.tryParse(hourly.bookings.single)!],
        ),
        bookingId: 'b1',
        now: () => now,
      );
      addTearDown(other.dispose);
      check(other.meterMinutesSoFar).isNull();
      check(other.meterSoFarPaise).isNull();
    });
  });

  group('completed', () {
    testWidgets('due: the fare lines add up to what Pay asks for', (
      tester,
    ) async {
      await _pumpRide(tester, FakeBookingServer([_done()]), settle: false);

      check(_shows('Trip completed')).isTrue();
      check(_shows('Pay ₹124 by UPI')).isTrue();
      final fare = _rupeesBeside(tester, RideDetailsScreen, 'Fare');
      final first = _rupeesBeside(tester, RideDetailsScreen, 'First 15 min');
      final extra = _rupeesBeside(
        tester,
        RideDetailsScreen,
        'Extra time (32 min × ₹2)',
      );
      check(fare).equals(124);
      check(first).equals(60);
      check(extra).equals(64);
      check(first + extra).equals(fare);
      // Daytime: no night line.
      check(_shows('Night charge')).isFalse();

      // Charged by the minute: never "ended early" or "ran over".
      check(_shows('Trip ended early')).isFalse();
      check(_shows('Ended early')).isFalse();
      check(_showsAny('for the time used')).isFalse();
      check(_showsAny('Ran past the booked time')).isFalse();
      check(_shows('Booked fare')).isFalse();
      check(_shows('Booked for')).isFalse();
      check(_shows('Est. duration')).isFalse();
      check(_showsAny('so far')).isFalse();
    });

    testWidgets('paid: the receipt lists the lines, with the night charge '
        'when there is one, and they add up to the fare', (tester) async {
      // A luxury car for an hour into the night: ₹60 + 45 × ₹3 + ₹74.
      await _pumpRide(
        tester,
        FakeBookingServer([
          _done(
            paymentStatus: 'paid',
            minutes: 60,
            perMinutePaise: 300,
            nightPaise: 7400,
          ),
        ]),
      );
      await tester.ensureVisible(find.text('Receipt'));
      await tester.pump();

      final fare = _rupeesBeside(tester, ReceiptCard, 'Fare');
      final first = _rupeesBeside(tester, ReceiptCard, 'First 15 min');
      final extra = _rupeesBeside(
        tester,
        ReceiptCard,
        'Extra time (45 min × ₹3)',
      );
      final night = _rupeesBeside(tester, ReceiptCard, 'Night charge');
      check(fare).equals(269);
      check(first).equals(60);
      check(extra).equals(135);
      check(night).equals(74);
      check(first + extra + night).equals(fare);

      for (final wrong in const [
        'Fare for the time used',
        'Booked fare',
        'Base fare',
        'Night surcharge',
      ]) {
        check(because: wrong, _shows(wrong)).isFalse();
      }
      check(_shows('Paid via')).isTrue();
      // Listed once: on the receipt, not again in the trip details.
      check(find.text('First 15 min').evaluate().length).equals(1);
    });

    testWidgets('a daytime receipt has no night line, and a trip inside the '
        'first 15 minutes only the minimum', (tester) async {
      await _pumpRide(
        tester,
        FakeBookingServer([_done(paymentStatus: 'paid')]),
      );
      check(_rupeesBeside(tester, ReceiptCard, 'Fare')).equals(124);
      check(_rupeesBeside(tester, ReceiptCard, 'First 15 min')).equals(60);
      check(
        _rupeesBeside(tester, ReceiptCard, 'Extra time (32 min × ₹2)'),
      ).equals(64);
      check(_shows('Night charge')).isFalse();

      await _pumpRide(
        tester,
        FakeBookingServer([_done(paymentStatus: 'paid', minutes: 9)]),
      );
      check(_rupeesBeside(tester, ReceiptCard, 'Fare')).equals(60);
      check(_rupeesBeside(tester, ReceiptCard, 'First 15 min')).equals(60);
      check(_showsAny('Extra time')).isFalse();
      check(_shows('Night charge')).isFalse();
    });

    testWidgets("lines that don't add up to the fare aren't shown", (
      tester,
    ) async {
      final json = _done(paymentStatus: 'paid')..['farePaise'] = 13000;
      await _pumpRide(tester, FakeBookingServer([json]));
      check(_rupeesBeside(tester, ReceiptCard, 'Fare')).equals(130);
      check(_shows('First 15 min')).isFalse();
      check(_showsAny('Extra time')).isFalse();
    });

    testWidgets('its Activity card shows the fare, with no ended-early or '
        'ran-over wording', (tester) async {
      final done = MyBooking.tryParse(_done())!;
      await _pumpCard(tester, done);
      check(_shows('Pay as you go')).isTrue();
      check(_shows('Driven by Ravi Kumar')).isTrue();
      check(_shows('₹124')).isTrue();
      check(_shows('Pay ₹124 by UPI')).isTrue();
      check(_showsAny('Ended early')).isFalse();
      check(_showsAny('Ran past')).isFalse();
      check(_showsAny('so far')).isFalse();
      check(_showsAny('/min')).isFalse();

      check(RideFormat.fare(done)).equals('₹124');
      check(RideFormat.endedEarly(done)).isNull();
      check(RideFormat.ranOver(done)).isNull();
    });
  });

  group('end-trip dialog', () {
    Future<void> pumpDialog(WidgetTester tester, MyBooking booking) =>
        tester.pumpWidget(
          _app(
            Scaffold(
              body: Center(child: EndTripDialog(booking: booking)),
            ),
          ),
        );

    testWidgets('says the rate, with no overtime line', (tester) async {
      await pumpDialog(
        tester,
        MyBooking.tryParse(_onTrip(const Duration(minutes: 20)))!,
      );
      check(_shows('End trip now?')).isTrue();
      check(_shows(_endNote)).isTrue();
      check(_showsAny('by the hour')).isFalse();
      check(_showsAny('started hour')).isFalse();
      check(_showsAny('past your booked time')).isFalse();
      check(_showsAny('grace')).isFalse();
      check(_shows('Keep going')).isTrue();

      // A luxury car's dialog names its own rate.
      await pumpDialog(
        tester,
        MyBooking.tryParse(
          _onTrip(const Duration(minutes: 20), perMinutePaise: 300),
        )!,
      );
      check(
        _shows(
          'You pay ₹60 for the first 15 minutes, then ₹3 for each minute '
          'after.',
        ),
      ).isTrue();
    });

    testWidgets('a trip by the hour keeps its own wording', (tester) async {
      await pumpDialog(
        tester,
        MyBooking.tryParse(bookingJson(status: 'in_progress'))!,
      );
      check(_showsAny('by the hour for the time used')).isTrue();
      check(_showsAny('15-minute grace')).isTrue();
      check(_showsAny('for each minute after')).isFalse();
    });

    testWidgets('from the ride screen: keeping going sends nothing, ending '
        'charges by the minute', (tester) async {
      final server = FakeBookingServer([
        _onTrip(const Duration(minutes: 47, seconds: 20)),
      ]);
      await _pumpRide(tester, server);
      await tester.ensureVisible(find.text('End trip now'));
      await tester.pump();
      await tester.tap(find.text('End trip now'));
      await tester.pumpAndSettle();
      check(_shows(_endNote)).isTrue();
      check(_showsAny('grace')).isFalse();

      await tester.tap(find.text('Keep going'));
      await tester.pumpAndSettle();
      check(_shows('End trip now?')).isFalse();
      check(server.requests.where((r) => r.method == 'POST')).isEmpty();

      await tester.tap(find.text('End trip now'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'End trip now'));
      await tester.pumpAndSettle();

      final post = server.requests.firstWhere((r) => r.method == 'POST');
      check(post.url.path).equals('/me/bookings/b1/end');
      check(_shows('Your trip has ended.')).isTrue();
      check(_shows('Trip completed')).isTrue();
      check(_shows('Trip ended early')).isFalse();
      check(_showsAny('for the time used')).isFalse();
      check(_shows('Pay ₹124 by UPI')).isTrue();
      check(_shows('Extra time (32 min × ₹2)')).isTrue();
      check(_shows('End trip now')).isFalse();
    });
  });
}
