// Every screen of the driver app, drawn to a PNG — for looking at the design
// as a whole, and for before/after comparisons. Off unless SCREENSHOT_DIR is
// set:
//
//   SCREENSHOT_DIR=/path/to/shots flutter test test/screenshots
//
// Text is drawn in the app's own bundled typeface (Anek, from
// `sarthi_shared`); nothing else needs to be supplied.
// SCREENSHOT_LOCALES=en,hi captures every screen in both languages, not
// only the ones marked [enHi] below.
//
// Adding a screen: one `screenshot('name', (s) async { … })` — set up the
// fake backend on `s`, `s.launch()`, then tap or `s.open(...)` to the state
// wanted. How it works, and what it can't show: `support/screenshot_harness.dart`.

import 'package:driver_app/features/documents/domain/driver_kyc.dart';
import 'package:driver_app/features/documents/view/aadhar_step.dart';
import 'package:driver_app/features/documents/view/bank_details_step.dart';
import 'package:driver_app/features/documents/view/document_view_screen.dart';
import 'package:driver_app/features/documents/view/driving_license_step.dart';
import 'package:driver_app/features/documents/view/permissions_step.dart';
import 'package:driver_app/features/documents/view/photo_and_name_step.dart';
import 'package:driver_app/features/documents/view/vehicle_type_step.dart';
import 'package:driver_app/features/rides/domain/ride.dart';
import 'package:driver_app/features/rides/view/ride_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';
import 'support/screenshot_harness.dart';

void main() {
  if (screenshotDir == null) {
    test(
      'screenshots',
      () {},
      skip: 'set SCREENSHOT_DIR to capture them',
    );
    return;
  }
  setUpScreenshots();

  // --- Launch and sign-up --------------------------------------------------

  screenshot('01_launch_loading', (s) async {
    s.sessionNeverLoads = true;
    await s.launch();
  });

  screenshot('02_landing', locales: enHi, (s) async {
    s.signedIn = false;
    await s.launch();
  });

  screenshot('03_landing_language_menu', (s) async {
    s.signedIn = false;
    await s.launch();
    await s.tap(find.byIcon(Icons.translate_rounded));
  });

  screenshot('04_signup_phone', (s) async {
    await s.signUp(upTo: _SignUp.phone);
    await s.capture();
    // As a driver meets it: the field takes focus, so the keyboard is up.
    await s.type(find.byType(TextField), '9876543210');
    await s.showKeyboard();
    await s.capture('keyboard');
  });

  screenshot('05_signup_otp', (s) => s.signUp(upTo: _SignUp.otp));

  screenshot('06_signup_name', (s) => s.signUp(upTo: _SignUp.name));

  // --- KYC: the checklist, in each state ------------------------------------

  screenshot('10_kyc_checklist_nothing_done', (s) async {
    s.kycAt(0);
    await s.launch();
  });

  screenshot('11_kyc_checklist_partly_done', locales: enHi, (s) async {
    s.kycAt(3);
    await s.launch();
  });

  screenshot('12_kyc_checklist_ready_to_submit', (s) async {
    s.kycAt(6);
    await s.launch();
    await s.capture();
    await s.scroll(400);
    await s.capture('2');
  });

  screenshot('13_kyc_checklist_under_review', (s) async {
    s.kycAt(
      6,
      status: KycStatus.submitted,
      reviewNote:
          'The name on your licence is spelt differently from your Aadhaar. '
          'A reviewer is checking it.',
      submittedAt: onDay(-1, 18, 10),
    );
    await s.launch();
  });

  screenshot('14_kyc_checklist_rejected', (s) async {
    s.kycAt(
      6,
      status: KycStatus.rejected,
      reviewNote:
          "The bank account isn't in your name. Add an account that is "
          'yours and submit again.',
      bankVerified: false,
    );
    await s.launch();
  });

  screenshot('15_kyc_checklist_verified', (s) async {
    await s.launch();
    await s.open(const DocumentViewScreen());
  });

  screenshot('16_kyc_load_failed', (s) async {
    s.kycAt(0);
    s.kycUnreachable = true;
    await s.launch();
  });

  // --- KYC: each step --------------------------------------------------------

  screenshot('20_kyc_vehicle_type', (s) async {
    s.kycAt(0);
    await s.launch();
    await s.open(const VehicleTypeStep());
    await s.tap(find.text(s.l10n.transmissionAutomatic));
  });

  screenshot('21_kyc_photo_name_empty', (s) async {
    s.kycAt(1);
    await s.launch();
    await s.open(const PhotoAndNameStep());
  });

  screenshot('22_kyc_photo_name_filled', locales: enHi, (s) async {
    s.kycAt(2);
    await s.launch();
    await s.open(const PhotoAndNameStep());
  });

  screenshot('23_kyc_photo_name_dob_picker', (s) async {
    s.kycAt(1);
    await s.launch();
    await s.open(const PhotoAndNameStep());
    await s.tap(find.byIcon(Icons.cake_outlined));
  });

  screenshot('24_kyc_aadhaar_empty', (s) async {
    s.kycAt(2);
    await s.launch();
    await s.open(const AadharStep());
  });

  screenshot('25_kyc_aadhaar_verified', (s) async {
    s.kycAt(3);
    await s.launch();
    await s.open(const AadharStep());
  });

  screenshot('26_kyc_licence_empty', (s) async {
    s.kycAt(3);
    await s.launch();
    await s.open(const DrivingLicenseStep());
  });

  screenshot('27_kyc_licence_verified', (s) async {
    s.kycAt(4);
    await s.launch();
    await s.open(const DrivingLicenseStep());
  });

  screenshot('28_kyc_permissions', (s) async {
    s.kycAt(4);
    await s.launch();
    await s.open(const PermissionsStep());
  });

  screenshot('29_kyc_bank_empty', (s) async {
    s.kycAt(5);
    await s.launch();
    await s.open(const BankDetailsStep());
  });

  screenshot('30_kyc_bank_verified', (s) async {
    s.kycAt(6);
    await s.launch();
    await s.open(const BankDetailsStep());
  });

  // --- Home: the four tabs ---------------------------------------------------

  screenshot('40_home_off_duty', (s) async {
    s.withHistory();
    await s.launch();
  });

  screenshot('41_home_on_duty_no_requests', (s) async {
    s.rides.summary = earnings();
    await s.launch();
    await s.goOnDuty();
  });

  screenshot('42_home_on_duty_requests', locales: enHi, (s) async {
    s.rides
      ..summary = earnings()
      ..openRides = openOffers();
    await s.launch();
    await s.goOnDuty();
    await s.capture();
    await s.scroll(560);
    await s.capture('2');
  });

  screenshot('43_home_on_duty_next_ride', (s) async {
    s.withHistory();
    s.rides.openRides = openOffers();
    await s.launch();
    await s.goOnDuty();
  });

  screenshot('44_rides_empty', (s) async {
    await s.launch();
    await s.tap(find.byIcon(Icons.receipt_long_outlined));
  });

  screenshot('45_rides_upcoming', locales: enHi, (s) async {
    s.withHistory();
    await s.launch();
    await s.tap(find.byIcon(Icons.receipt_long_outlined));
  });

  screenshot('46_rides_completed', (s) async {
    s.withHistory();
    await s.launch();
    await s.tap(find.byIcon(Icons.receipt_long_outlined));
    await s.tap(find.byType(Tab).at(2));
  });

  screenshot('47_rides_cancelled', (s) async {
    s.withHistory();
    await s.launch();
    await s.tap(find.byIcon(Icons.receipt_long_outlined));
    await s.tap(find.byType(Tab).at(3));
  });

  screenshot('48_earnings', locales: enHi, (s) async {
    s.withHistory();
    await s.launch();
    await s.tap(find.byIcon(Icons.account_balance_wallet_outlined));
    await s.capture();
    await s.scroll(520);
    await s.capture('2');
    await s.scroll(520);
    await s.capture('3');
  });

  screenshot('49_earnings_new_driver', (s) async {
    await s.launch();
    await s.tap(find.byIcon(Icons.account_balance_wallet_outlined));
  });

  screenshot('50_account', locales: enHi, (s) async {
    await s.launch();
    await s.tap(find.byIcon(Icons.person_outline_rounded));
    await s.capture();
    await s.scroll(560);
    await s.capture('2');
  });

  // --- A ride, in each state -------------------------------------------------

  screenshot('60_ride_request', (s) async {
    final request = openOffers()[1];
    s.rides.openRides = [request];
    await s.launch();
    await s.goOnDuty();
    await s.open(RideDetailScreen(ride: request));
  });

  screenshot('61_ride_accepted', locales: enHi, (s) async {
    await s.openRide(acceptedSoon());
    await s.capture();
    await s.scroll(520);
    await s.capture('2');
  });

  screenshot('62_ride_accepted_multi_stop', (s) async {
    await s.openRide(acceptedMultiStop());
  });

  screenshot('63_ride_arrived', (s) async {
    await s.openRide(arrived());
  });

  screenshot('64_ride_arrived_start_code', (s) async {
    await s.openRide(arrived());
    await s.tap(find.text(s.l10n.rideDetailActionStart));
    await s.type(find.byType(TextField), '4821');
    await s.showKeyboard();
  });

  screenshot('65_ride_in_progress_hourly', (s) async {
    await s.openRide(inProgressHourly());
  });

  screenshot('66_ride_in_progress_pay_as_you_go', locales: enHi, (s) async {
    await s.openRide(inProgressMetered());
  });

  screenshot('67_ride_completed', (s) async {
    await s.openRide(completedPaid());
    await s.capture();
    await s.scroll(600);
    await s.capture('2');
  });

  screenshot('68_ride_completed_pay_as_you_go', (s) async {
    await s.openRide(completedMetered());
  });

  screenshot('69_ride_cancelled', (s) async {
    await s.openRide(cancelledAtPickup());
  });

  // --- The rest --------------------------------------------------------------

  screenshot('80_update_required', (s) async {
    await s.launch();
    await s.requireUpdate('https://matali.in');
  });
}

enum _SignUp { phone, otp, name }

extension on Shot {
  /// The landing screen's button, then the sign-up flow as far as [upTo].
  Future<void> signUp({required _SignUp upTo}) async {
    signedIn = false;
    await launch();
    await tap(find.byType(FilledButton));
    if (upTo == _SignUp.phone) return;
    await type(find.byType(TextField), '9876543210');
    await tap(find.byType(FilledButton));
    if (upTo == _SignUp.otp) return;
    await type(find.byType(TextField), '123456');
    await tap(find.byType(FilledButton));
  }

  /// A driver a few weeks in: rides ahead, a history, and money earned.
  void withHistory() {
    rides
      ..mine = history()
      ..summary = earnings()
      ..payoutList = payouts();
  }

  Future<void> goOnDuty() => tap(find.byType(Switch));

  /// Home, holding [ride], with its screen opened.
  Future<void> openRide(Ride ride) async {
    rides
      ..mine = [ride]
      ..summary = earnings();
    await launch();
    await open(RideDetailScreen(ride: ride));
  }
}
