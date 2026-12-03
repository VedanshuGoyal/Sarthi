import 'package:checks/checks.dart';
import 'package:driver_app/core/location_providers.dart';
import 'package:driver_app/features/auth/data/driver_session_storage.dart';
import 'package:driver_app/features/auth/domain/driver.dart';
import 'package:driver_app/features/auth/domain/driver_auth_session.dart';
import 'package:driver_app/features/auth/driver_auth_controller.dart';
import 'package:driver_app/features/rides/domain/ride.dart';
import 'package:driver_app/features/rides/rides_providers.dart';
import 'package:driver_app/features/rides/view/ride_detail_screen.dart';
import 'package:driver_app/features/rides/view/ride_format.dart';
import 'package:driver_app/features/rides/view/widgets/ride_widgets.dart';
import 'package:driver_app/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sarthi_shared/sarthi_shared.dart';

import 'fakes.dart';

const _driver = Driver(
  id: 'd1',
  phoneE164: '+919800000001',
  name: 'Ravi Kumar',
);

const _rate = 'From ₹60 · ₹2/min after 15 min';
const _pastNote =
    'Past the booked time — extra time is charged to the customer by '
    'the hour.';

// docs/features/pay-as-you-go.md: request card and detail show the label
// and rate, no "back at pickup".
void main() {
  late FakeRidesRepository repo;

  setUp(() {
    repo = FakeRidesRepository();
  });

  /// Nothing on screen gives [ride]'s planning-only end time (its start
  /// + 2 h) as a return time, a drop time or booked hours — the route is
  /// just the pickup.
  void checkNoEndTime(Ride ride) {
    check(
      ride.endsAt.difference(ride.scheduledAt),
    ).equals(const Duration(hours: 2));
    check(
      find.text('Pickup · ${RideFormat.time(ride.scheduledAt)}').evaluate(),
    ).isNotEmpty();
    check(find.textContaining('Back at pickup').evaluate()).isEmpty();
    check(find.textContaining('Drop ·').evaluate()).isEmpty();
    check(find.textContaining('until ~').evaluate()).isEmpty();
    check(
      find.textContaining(RideFormat.time(ride.endsAt)).evaluate(),
    ).isEmpty();
    check(find.textContaining('2 h').evaluate()).isEmpty();
  }

  /// No word of an early end or of extra time: there are no booked hours.
  void checkNoBookedTimeWording() {
    check(find.textContaining('ended the trip early').evaluate()).isEmpty();
    check(find.textContaining('past the booked time').evaluate()).isEmpty();
    check(find.text(_pastNote).evaluate()).isEmpty();
  }

  group('a pay-as-you-go ride card', () {
    /// A card as the requests feed and the Rides tabs show it, on a 360 dp
    /// wide phone.
    Future<void> pump(WidgetTester tester, Ride ride) async {
      tester.view.physicalSize = const Size(360 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: SkylineTheme.light(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(Skyline.s20),
              child: RideCard(ride: ride),
            ),
          ),
        ),
      );
    }

    testWidgets('a request shows the label and the rate, and no time back '
        'at the pickup', (tester) async {
      final request = payAsYouGo(approximate: true);
      await pump(tester, request);

      check(find.text('Pay as you go').evaluate()).isNotEmpty();
      check(find.text(_rate).evaluate()).isNotEmpty();
      // The amount is the least the trip costs, not an estimate of it.
      check(find.text('₹60').evaluate()).isNotEmpty();
      check(find.text('minimum').evaluate()).isNotEmpty();
      check(find.text('estimate').evaluate()).isEmpty();

      checkNoEndTime(request);
      check(tester.takeException()).isNull();
    });

    testWidgets("a luxury car's request shows its own rate", (tester) async {
      await pump(tester, payAsYouGo(approximate: true, perMinutePaise: 300));

      check(
        find.text('From ₹60 · ₹3/min after 15 min').evaluate(),
      ).isNotEmpty();
    });

    testWidgets('a trip underway still shows the rate', (tester) async {
      final onTrip = payAsYouGo(
        status: 'in_progress',
        startedAt: '2026-10-26T09:10:00+05:30',
      );
      await pump(tester, onTrip);

      check(find.text(_rate).evaluate()).isNotEmpty();
      check(find.text('minimum').evaluate()).isNotEmpty();
      checkNoEndTime(onTrip);
    });

    testWidgets('once completed it shows the final fare and the time the '
        'trip took', (tester) async {
      final done = payAsYouGo(
        status: 'completed',
        minutes: 47,
        paymentStatus: 'due',
      );
      await pump(tester, done);

      check(find.text('Pay as you go').evaluate()).isNotEmpty();
      check(find.text('₹124').evaluate()).isNotEmpty();
      check(find.text('47 min').evaluate()).isNotEmpty();
      check(find.text(_rate).evaluate()).isEmpty();
      check(find.text('minimum').evaluate()).isEmpty();
      check(find.text('estimate').evaluate()).isEmpty();
      checkNoEndTime(done);
      checkNoBookedTimeWording();
    });
  });

  testWidgets('in Hindi, on a 360 dp wide phone, a request card names the '
      'trip and its rate and fits', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    addTearDown(L10n.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: SkylineTheme.light(),
        locale: const Locale('hi'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => L10nBinding(child: child!),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(Skyline.s20),
            child: RideCard(ride: payAsYouGo(approximate: true)),
          ),
        ),
      ),
    );

    check(find.text('जितना समय, उतना किराया').evaluate()).isNotEmpty();
    check(
      find.text('₹60 से शुरू · 15 मिनट के बाद ₹2/मिनट').evaluate(),
    ).isNotEmpty();
    check(find.text('कम से कम').evaluate()).isNotEmpty();
    check(find.textContaining('वापस पिकअप पर').evaluate()).isEmpty();
    check(tester.takeException()).isNull();
  });

  group("a pay-as-you-go ride's screen", () {
    Future<void> pump(WidgetTester tester, Ride ride) async {
      // As in ride_detail_screen_test.dart: tall enough for the ListView to
      // build every card, wide enough for the step progress row.
      tester.view.physicalSize = const Size(1800, 4400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ridesRepositoryProvider.overrideWithValue(repo),
            locationServiceProvider.overrideWithValue(FakeLocationService()),
            driverSessionStorageProvider.overrideWithValue(_SessionStorage()),
          ],
          child: MaterialApp(
            theme: SkylineTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: RideDetailScreen(ride: ride),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a request shows the label and the rate, and no time back '
        'at the pickup', (tester) async {
      final request = payAsYouGo(id: 'r', approximate: true);
      repo.openRides = [request];

      await pump(tester, request);

      check(find.text('Pay as you go').evaluate()).isNotEmpty();
      check(find.text(_rate).evaluate()).isNotEmpty();
      check(find.text('₹60').evaluate()).isNotEmpty();
      check(find.text('minimum fare').evaluate()).isNotEmpty();
      check(find.text('estimated fare').evaluate()).isEmpty();
      check(find.text('trip fare').evaluate()).isEmpty();

      checkNoEndTime(request);
      check(find.text('Accept ride').evaluate()).isNotEmpty();
    });

    testWidgets('a trip underway shows the rate and, however long it runs, '
        'nothing of extra time', (tester) async {
      // Started weeks ago: far past any hours an hourly trip could book.
      final onTrip = payAsYouGo(
        id: 'r',
        status: 'in_progress',
        withCustomer: true,
        startedAt: '2026-10-26T09:10:00+05:30',
      );
      repo.mine = [onTrip];

      await pump(tester, onTrip);

      check(find.text(_rate).evaluate()).isNotEmpty();
      check(find.text('minimum fare').evaluate()).isNotEmpty();
      checkNoEndTime(onTrip);
      checkNoBookedTimeWording();
      check(find.text('Complete trip').evaluate()).isNotEmpty();
    });

    testWidgets('once completed it shows the final fare, the time used and '
        'how the fare adds up', (tester) async {
      final done = payAsYouGo(
        id: 'r',
        status: 'completed',
        minutes: 47,
        paymentStatus: 'due',
      );
      repo.mine = [done];

      await pump(tester, done);

      check(find.text('₹124').evaluate()).isNotEmpty();
      check(find.text('trip fare · awaiting payment').evaluate()).isNotEmpty();
      check(find.text('47 min').evaluate()).isNotEmpty();
      check(find.text('Fare for 47 min').evaluate()).isNotEmpty();
      check(find.text('First 15 min').evaluate()).isNotEmpty();
      check(find.text('₹60').evaluate()).isNotEmpty();
      check(find.text('Extra time (32 min × ₹2)').evaluate()).isNotEmpty();
      check(find.text('₹64').evaluate()).isNotEmpty();
      // A daytime trip: no night line.
      check(find.text('Night charge').evaluate()).isEmpty();

      check(find.text(_rate).evaluate()).isEmpty();
      check(find.text('minimum fare').evaluate()).isEmpty();
      // Not even as the time it was done by, with no completion time sent.
      checkNoEndTime(done);
      checkNoBookedTimeWording();
    });

    testWidgets('a completed night trip lists the night charge', (
      tester,
    ) async {
      final done = payAsYouGo(
        id: 'r',
        status: 'completed',
        minutes: 47,
        nightPaise: 5000,
      );
      repo.mine = [done];

      await pump(tester, done);

      check(find.text('₹174').evaluate()).isNotEmpty();
      check(find.text('Night charge').evaluate()).isNotEmpty();
      check(find.text('₹50').evaluate()).isNotEmpty();
    });

    testWidgets('completing it says the fare for the time used', (
      tester,
    ) async {
      final onTrip = payAsYouGo(
        id: 'r',
        status: 'in_progress',
        startedAt: DateTime.now()
            .subtract(const Duration(minutes: 47))
            .toUtc()
            .toIso8601String(),
      );
      repo
        ..mine = [onTrip]
        ..replies[RideAction.complete] = payAsYouGo(
          id: 'r',
          status: 'completed',
          minutes: 47,
          paymentStatus: 'due',
        );
      await pump(tester, onTrip);

      await tester.tap(find.text('Complete trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Complete'));
      await tester.pumpAndSettle();

      check(repo.acted.last).equals(('r', RideAction.complete));
      check(
        find
            .text(
              'Trip complete. The customer can now pay ₹124 by UPI in their '
              'app.',
            )
            .evaluate(),
      ).isNotEmpty();
      check(find.text('Fare for 47 min').evaluate()).isNotEmpty();
      checkNoBookedTimeWording();
    });
  });
}

class _SessionStorage implements DriverSessionStorage {
  @override
  Future<DriverAuthSession?> read() async =>
      const DriverAuthSession(token: 'tok', driver: _driver);

  @override
  Future<void> write(DriverAuthSession session) async {}

  @override
  Future<void> clear() async {}
}
