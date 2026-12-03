// Screenshots of every screen of the customer app, for design review.
//
// Off unless SCREENSHOT_DIR is set — the ordinary `flutter test` run
// registers no test here and writes nothing. To run it:
//
//   SCREENSHOT_DIR=/tmp/shots/user_app \
//   \
//   flutter test test/screenshots/screenshots_test.dart
//
// Each `shot` writes SCREENSHOT_DIR/<name>.png: a 412 × 915 phone at 2.625
// (SCREENSHOT_DPR=2 for smaller files), in the app's real theme, English
// unless `locale: 'hi'`. A screen longer than the phone also gets
// <name>__2.png, … one viewport further down each. Layout errors don't fail
// a shot; they are listed in SCREENSHOT_DIR/_issues.txt.
//
// Text is drawn in the app's own bundled typeface (Anek, from
// `sarthi_shared`); nothing else needs to be supplied.
//
// Not drawn: Google Maps is a platform view, and with no maps key in a test
// build the app shows its own "map unavailable" states instead.
//
// To add a screen: one `shot('<name>', () => <the screen>)` below. Build the
// screen with a `previews.dart` builder or a fixture from
// support/fixtures.dart; pass `pushed: true` for a screen reached by
// navigation (it gets its back arrow), and `act:` to tap something first.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sarthi_shared/sarthi_shared.dart';
import 'package:user_app/l10n/l10n.dart';
import 'package:user_app/features/auth/view_model/registration_view_model.dart';
import 'package:user_app/features/language/view/language_switch.dart';
import 'package:user_app/features/ride/domain/car.dart';
import 'package:user_app/features/ride/domain/hire_booking.dart';
import 'package:user_app/features/ride/previews.dart';
import 'package:user_app/features/ride/ride_providers.dart';
import 'package:user_app/features/ride/view/map_pickup_screen.dart';
import 'package:user_app/features/update/data/app_config_repository.dart';
import 'package:user_app/features/update/update_providers.dart';
import 'package:user_app/features/update/view_model/update_gate_view_model.dart';

import '../support/fake_location_repository.dart';
import 'support/fixtures.dart';
import 'support/harness.dart';

/// Opens the shell's Activity tab, then its Completed list when [completed].
Future<void> _activity(WidgetTester tester, {bool completed = false}) async {
  await tapOn(tester, find.byIcon(Icons.receipt_long_outlined));
  if (completed) await tapOn(tester, find.byType(Tab).last);
}

Future<void> _account(WidgetTester tester) =>
    tapOn(tester, find.byIcon(Icons.person_outline_rounded));

void main() {
  screenshots(() {
    // --- Launch and sign-in -------------------------------------------------
    shot(
      '01-launch',
      () => const MataliLaunch(ready: false, child: SizedBox.shrink()),
    );
    for (final locale in const ['en', 'hi']) {
      shot(
        '01-intro',
        locale: locale,
        () => Builder(
          builder: (context) => MataliIntro(
            headline: context.l10n.authBrandTagline,
            body: context.l10n.authBrandBody,
            actionLabel: context.l10n.introGetStarted,
            trailing: const LanguageMenuButton(),
            onAction: () {},
          ),
        ),
      );
    }
    shot('02-auth-phone', () => registration(RegistrationStep.phone));
    shot(
      '03-auth-language-menu',
      () => registration(RegistrationStep.phone),
      act: (tester) => tapOn(tester, find.byType(LanguageMenuButton)),
    );
    shot('04-auth-otp', () => registration(RegistrationStep.otp));
    shot('05-auth-profile', () => registration(RegistrationStep.profile));
    shot(
      '05-auth-profile-dob-typed',
      () => registration(RegistrationStep.profile),
      act: (tester) async {
        await tester.enterText(find.byType(TextField).last, '12012000');
        await tester.pump();
      },
    );
    shot(
      '06-auth-profile-dob-picker',
      () => registration(RegistrationStep.profile),
      act: (tester) =>
          tapOn(tester, find.byIcon(Icons.calendar_today_outlined)),
    );
    shot(
      '07-auth-profile-errors',
      () => registration(RegistrationStep.profile),
      act: (tester) => tapOn(tester, find.byType(FilledButton)),
    );

    // --- The signed-in shell ------------------------------------------------
    shot('10-home', () => shell(rides: sampleRides()));
    shot('11-activity-empty', shell, act: _activity);
    shot(
      '12-activity-upcoming',
      () => shell(rides: sampleRides()),
      act: _activity,
    );
    shot(
      '13-activity-completed',
      () => shell(rides: sampleRides()),
      act: (tester) => _activity(tester, completed: true),
    );
    shot('14-account', () => shell(rides: sampleRides()), act: _account);
    // A ride that has just ended: the app asks for a rating over Home.
    shot('15-rate-ride-sheet', () => shell(rides: [justFinishedRide()]));

    // --- Round trip: by the hour / pay as you go ----------------------------
    shot('20-booking-hourly', bookingEmptyPreview, pushed: true);
    shot('21-booking-hourly-ready', booking, pushed: true);
    shot('22-booking-pay-as-you-go', bookingPayAsYouGoPreview, pushed: true);
    shot(
      '23-booking-pay-as-you-go-ready',
      () => booking(mode: HireMode.payAsYouGo),
      pushed: true,
    );
    shot(
      '24-booking-time-slots',
      booking,
      pushed: true,
      act: (tester) => tapOn(tester, find.byIcon(Icons.schedule_outlined)),
      pages: 1,
    );
    shot(
      '25-booking-date-picker',
      booking,
      pushed: true,
      act: (tester) =>
          tapOn(tester, find.byIcon(Icons.calendar_today_outlined)),
      pages: 1,
    );
    shot(
      '26-booking-car-menu',
      bookingEmptyPreview,
      pushed: true,
      act: (tester) => tapOn(tester, find.byType(DropdownButton<Car>)),
      pages: 1,
    );
    shot(
      '27-booking-add-car',
      bookingNoCarsPreview,
      pushed: true,
      act: (tester) => tapOn(tester, find.byIcon(Icons.add).last),
    );
    shot(
      '28-booking-earlier-ride-unpaid',
      bookingWithDuesPreview,
      pushed: true,
    );

    // --- Choosing a place ----------------------------------------------------
    shot('30-pickup-recents', pickupRecentsPreview, pushed: true);
    shot('31-pickup-results', pickupResultsPreview, pushed: true);
    shot(
      '32-pickup-on-map',
      () => ProviderScope(
        overrides: [
          locationRepositoryProvider.overrideWithValue(
            FakeLocationRepository(),
          ),
        ],
        child: const MapPickupScreen(),
      ),
      pushed: true,
    );

    // --- One-way -------------------------------------------------------------
    shot('35-one-way-route', routeLocatedPreview, pushed: true);
    shot('36-one-way-details', oneWayDetails, pushed: true);
    shot('37-one-way-review', oneWayReview, pushed: true);

    // --- Multi-stop ----------------------------------------------------------
    shot('40-multi-stop-empty', planner, pushed: true);
    shot('41-multi-stop-ready', () => planner(planned: true), pushed: true);
    shot(
      '42-multi-stop-time-conflict',
      () => planner(conflict: true),
      pushed: true,
    );

    // --- One ride, state by state -------------------------------------------
    shot(
      '50-ride-finding-driver',
      () => rideDetails(ride(status: 'requested', at: day(1))),
      pushed: true,
    );
    shot(
      '51-ride-driver-assigned',
      () => rideDetails(ride(status: 'accepted', at: day(1))),
      pushed: true,
    );
    shot(
      '52-ride-arrived',
      () => rideDetails(
        ride(
          status: 'arrived',
          at: ago(const Duration(minutes: -4)),
          cancellationFeePaise: 5000,
        ),
      ),
      pushed: true,
    );
    shot(
      '53-ride-in-progress',
      () => rideDetails(
        ride(status: 'in_progress', at: ago(const Duration(minutes: 50))),
      ),
      pushed: true,
    );
    shot(
      '54-ride-in-progress-pay-as-you-go',
      () => rideDetails(
        ride(
          status: 'in_progress',
          tripType: 'payAsYouGo',
          at: ago(const Duration(minutes: 50)),
        ),
      ),
      pushed: true,
    );
    shot(
      '55-ride-completed-pay',
      () => rideDetails(
        ride(
          status: 'completed',
          at: ago(const Duration(hours: 5)),
          paymentStatus: 'due',
        ),
      ),
      pushed: true,
    );
    shot(
      '56-ride-completed-receipt',
      () => rideDetails(
        ride(
          status: 'completed',
          at: day(-4, hour: 10, minute: 0),
          paid: true,
          myRating: {'stars': 5, 'note': 'Careful driver, on time.'},
        ),
      ),
      pushed: true,
    );
    shot(
      '57-ride-cancelled',
      () => rideDetails(
        ride(
          status: 'cancelled',
          tripType: 'oneWay',
          at: day(-2),
          farePaise: 45000,
          cancelReason: 'Plans changed',
        ),
      ),
      pushed: true,
    );
    shot(
      '58-ride-cancelled-fee-due',
      () => rideDetails(
        ride(
          status: 'cancelled',
          at: day(-1),
          cancelReason: 'Plans changed',
          cancellationFeePaise: 5000,
          paymentStatus: 'due',
        ),
      ),
      pushed: true,
    );
    shot(
      '59-ride-expired',
      () => rideDetails(ride(status: 'expired', at: day(-1))),
      pushed: true,
    );
    shot(
      '60-ride-cancel-sheet',
      () => rideDetails(ride(status: 'accepted', at: day(1))),
      pushed: true,
      act: (tester) => tapOn(tester, find.byIcon(Icons.close_rounded).last),
    );
    shot(
      '61-ride-cancel-sheet-fee',
      () => rideDetails(
        ride(
          status: 'arrived',
          at: ago(const Duration(minutes: -4)),
          cancellationFeePaise: 5000,
        ),
      ),
      pushed: true,
      act: (tester) => tapOn(tester, find.byIcon(Icons.close_rounded).last),
    );
    shot(
      '62-ride-end-trip-dialog',
      () => rideDetails(
        ride(status: 'in_progress', at: ago(const Duration(minutes: 50))),
      ),
      pushed: true,
      act: (tester) => tapOn(tester, find.byIcon(Icons.stop_circle_outlined)),
      pages: 1,
    );

    // --- The update wall -----------------------------------------------------
    // The gate above the navigator swaps the whole app for the wall.
    shot(
      '70-update-required',
      () => ProviderScope(
        overrides: [
          updateGateProvider.overrideWith(
            (ref) => UpdateGateViewModel(
              repository: AppConfigRepository(
                client: MockClient((_) async => http.Response('', 404)),
                baseUrl: 'http://api',
              ),
            )..require('https://matali.in/'),
          ),
        ],
        child: const Scaffold(),
      ),
    );

    // --- Hindi ---------------------------------------------------------------
    shot(
      '02-auth-phone.hi',
      () => registration(RegistrationStep.phone),
      locale: 'hi',
    );
    shot(
      '05-auth-profile.hi',
      () => registration(RegistrationStep.profile),
      locale: 'hi',
    );
    shot('10-home.hi', () => shell(rides: sampleRides()), locale: 'hi');
    shot(
      '12-activity-upcoming.hi',
      () => shell(rides: sampleRides()),
      locale: 'hi',
      act: _activity,
    );
    shot(
      '14-account.hi',
      () => shell(rides: sampleRides()),
      locale: 'hi',
      act: _account,
    );
    shot('21-booking-hourly-ready.hi', booking, locale: 'hi', pushed: true);
    shot(
      '51-ride-driver-assigned.hi',
      () => rideDetails(ride(status: 'accepted', at: day(1))),
      locale: 'hi',
      pushed: true,
    );
    shot(
      '55-ride-completed-pay.hi',
      () => rideDetails(
        ride(
          status: 'completed',
          at: ago(const Duration(hours: 5)),
          paymentStatus: 'due',
        ),
      ),
      locale: 'hi',
      pushed: true,
    );
  });
}
