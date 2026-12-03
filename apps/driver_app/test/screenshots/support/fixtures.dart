// Made-up but plausible data for the screenshot harness: one driver, their
// KYC record at each stage, and rides in every state.
//
// Rides are built on `rideJson` / `payAsYouGoJson` from `test/rides/fakes.dart`
// (the JSON the backend sends), with the fields those leave fixed overridden.
// Times hang off the real clock, because the app's "Today", "in 40 min" and
// tracking window read `DateTime.now()` directly: the words on a capture
// follow the time of day it was taken at, the layout doesn't.

import 'package:driver_app/features/auth/domain/driver.dart';
import 'package:driver_app/features/documents/data/permission_grants.dart';
import 'package:driver_app/features/documents/domain/document_kind.dart';
import 'package:driver_app/features/documents/domain/document_step.dart';
import 'package:driver_app/features/documents/domain/driver_kyc.dart';
import 'package:driver_app/features/documents/domain/gender.dart';
import 'package:driver_app/features/documents/domain/vehicle_type.dart';
import 'package:driver_app/features/rides/domain/payout.dart';
import 'package:driver_app/features/rides/domain/ride.dart';

import '../../rides/fakes.dart';

const Driver ravi = Driver(
  id: 'd1',
  phoneE164: '+919800000001',
  name: 'Ravi Kumar',
);

// --- KYC -------------------------------------------------------------------

/// Ravi's KYC record with the first [stepsDone] steps finished, in the
/// order the Document View unlocks them ([DocumentStep.values]).
///
/// [bankVerified] false leaves the last step's account saved but unchecked.
DriverKyc kycRecord({
  int stepsDone = 6,
  KycStatus status = KycStatus.incomplete,
  String? reviewNote,
  DateTime? submittedAt,
  bool bankVerified = true,
}) {
  bool done(DocumentStep step) => stepsDone > step.index;
  final verifiedAt = DateTime.utc(2026, 10, 27);
  return DriverKyc(
    status: status,
    reviewNote: reviewNote,
    submittedAt: submittedAt,
    transmission: done(DocumentStep.vehicleType) ? VehicleType.both : null,
    fullName: done(DocumentStep.photoAndName) ? 'Ravi Kumar' : '',
    dateOfBirth: done(DocumentStep.photoAndName) ? DateTime(1995, 3, 2) : null,
    gender: done(DocumentStep.photoAndName) ? Gender.male : null,
    uploadedKinds: done(DocumentStep.photoAndName)
        ? const {DocumentKind.selfie}
        : const {},
    aadhaarLast4: done(DocumentStep.aadhar) ? '9012' : null,
    aadhaarVerifiedAt: done(DocumentStep.aadhar) ? verifiedAt : null,
    drivingLicenseNumber: done(DocumentStep.drivingLicense)
        ? 'DL0120190012345'
        : null,
    licenseVerifiedAt: done(DocumentStep.drivingLicense) ? verifiedAt : null,
    licenseName: done(DocumentStep.drivingLicense) ? 'RAVI KUMAR' : null,
    licenseValidUntil: done(DocumentStep.drivingLicense)
        ? DateTime(2039, 3, 1)
        : null,
    licenseClasses: done(DocumentStep.drivingLicense)
        ? const ['LMV', 'MCWG']
        : const [],
    bankAccount: done(DocumentStep.bankDetails)
        ? BankAccountSummary(
            accountHolderName: 'Ravi Kumar',
            accountNumberLast4: '2345',
            ifscCode: 'HDFC0001234',
            verifiedAt: bankVerified ? verifiedAt : null,
            verifiedName: bankVerified ? 'RAVI KUMAR' : null,
          )
        : null,
  );
}

/// The OS grants that go with [kycRecord]`(stepsDone: …)`.
PermissionGrants grantsFor(int stepsDone) {
  final granted = stepsDone > DocumentStep.permissions.index;
  return (overlay: granted, backgroundLocation: granted, battery: granted);
}

// --- Times -----------------------------------------------------------------

String _iso(DateTime t) => t.toUtc().toIso8601String();

/// [minutes] from now, on a five-minute mark like a real booking.
DateTime fromNow(int minutes) {
  final t = DateTime.now().add(Duration(minutes: minutes));
  return DateTime(t.year, t.month, t.day, t.hour, t.minute - t.minute % 5);
}

/// [hour]:[minute] on the day [days] from today (negative: before).
DateTime onDay(int days, int hour, [int minute = 0]) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + days, hour, minute);
}

// --- Rides -----------------------------------------------------------------

Map<String, dynamic> _place(String address, double lat, double lng) => {
  'address': address,
  'lat': lat,
  'lng': lng,
};

/// Parses [json]. Only an open request carries how far away its pickup is.
Ride _ride(Map<String, dynamic> json, {double? distanceM}) {
  if (json['status'] == 'requested' && distanceM != null) {
    json['distanceM'] = distanceM;
  } else {
    json.remove('distanceM');
  }
  return Ride.tryParse(json)!;
}

const _hauzKhas =
    '14, Hauz Khas Village, Deer Park, Hauz Khas, New Delhi, Delhi 110016';

/// A round trip by the hour: [hours] from [at], back at the pickup.
Ride hourly({
  required String id,
  required String status,
  required DateTime at,
  int hours = 3,
  int farePaise = 52000,
  bool approximate = false,
  Map<String, dynamic> extra = const {},
}) => _ride({
  ...rideJson(
    id: id,
    status: status,
    scheduledAt: _iso(at),
    farePaise: farePaise,
    approximate: approximate,
    withCustomer: !approximate,
    customerRating: 4.8,
    customerRatingCount: 23,
  ),
  'hours': hours,
  'endsAt': _iso(at.add(Duration(hours: hours))),
  'pickup': approximate
      ? _place('Hauz Khas, New Delhi', 28.55, 77.2)
      : _place(_hauzKhas, 28.5535, 77.1943),
  ...extra,
}, distanceM: 2400);

/// A one-way drive from Vasant Kunj to the airport.
Ride oneWay({
  required String id,
  required String status,
  required DateTime at,
  bool approximate = false,
  Map<String, dynamic> extra = const {},
}) => _ride({
  ...rideJson(
    id: id,
    tripType: 'oneWay',
    status: status,
    scheduledAt: _iso(at),
    farePaise: 31000,
    approximate: approximate,
    withCustomer: !approximate,
  ),
  'endsAt': _iso(at.add(const Duration(minutes: 45))),
  'estimatedMinutes': 35,
  'pickup': approximate
      ? _place('Vasant Kunj, New Delhi', 28.52, 77.16)
      : _place('B-7, Pocket 9, Vasant Kunj, New Delhi 110070', 28.5245, 77.158),
  'destination': approximate
      ? _place('Aerocity, New Delhi', 28.55, 77.12)
      : _place(
          'Terminal 3, Indira Gandhi International Airport, New Delhi',
          28.5562,
          77.1,
        ),
  'car': {
    'registration': approximate ? '' : 'DL3CAY4821',
    'carType': 'suv',
    'transmission': 'manual',
  },
  ...extra,
}, distanceM: 5100);

/// A multi-stop errand run with three stops.
Ride multiStop({
  required String id,
  required String status,
  required DateTime at,
  Map<String, dynamic> extra = const {},
}) => _ride({
  ...rideJson(
    id: id,
    tripType: 'multiStop',
    status: status,
    scheduledAt: _iso(at),
    farePaise: 64000,
    withCustomer: true,
    customerRating: 4.6,
    customerRatingCount: 8,
  ),
  'endsAt': _iso(at.add(const Duration(hours: 3, minutes: 30))),
  'pickup': _place(
    'C-22, Greater Kailash I, New Delhi, Delhi 110048',
    28.548,
    77.234,
  ),
  'stops': [
    for (final (i, (address, task)) in const [
      ('Select Citywalk, Saket District Centre, New Delhi', 'Collect parcel'),
      ('Khan Market, Rabindra Nagar, New Delhi', 'Wait while shopping'),
      ('C-22, Greater Kailash I, New Delhi, Delhi 110048', 'Drop home'),
    ].indexed)
      {
        'place': _place(address, 28.55, 77.22),
        'task': task,
        'departBy': _iso(at.add(Duration(minutes: 60 * (i + 1)))),
      },
  ],
  'car': {
    'registration': 'DL8CAF0934',
    'carType': 'hatchback',
    'transmission': 'manual',
  },
  ...extra,
});

/// A pay-as-you-go trip; pass [minutes] for a completed one.
Ride metered({
  required String id,
  required String status,
  required DateTime at,
  bool approximate = false,
  int? minutes,
  int nightPaise = 0,
  String? paymentStatus,
  Map<String, dynamic> extra = const {},
}) => _ride({
  ...payAsYouGoJson(
    id: id,
    status: status,
    approximate: approximate,
    withCustomer: !approximate,
    minutes: minutes,
    nightPaise: nightPaise,
    paymentStatus: paymentStatus,
  ),
  'scheduledAt': _iso(at),
  'endsAt': _iso(at.add(const Duration(hours: 2))),
  'pickup': approximate
      ? _place('Lajpat Nagar, New Delhi', 28.57, 77.24)
      : _place(
          '3rd Floor, 41 Ring Road, Lajpat Nagar IV, New Delhi 110024',
          28.5677,
          77.2433,
        ),
  ...extra,
}, distanceM: 700);

/// The open requests a driver on duty sees: one of each common kind.
List<Ride> openOffers() => [
  metered(
    id: 'offer-payg',
    status: 'requested',
    at: fromNow(90),
    approximate: true,
  ),
  hourly(
    id: 'offer-hourly',
    status: 'requested',
    at: onDay(1, 9),
    hours: 4,
    farePaise: 68000,
    approximate: true,
  ),
  oneWay(
    id: 'offer-oneway',
    status: 'requested',
    at: onDay(1, 6, 30),
    approximate: true,
  ),
];

/// Ravi's next ride: accepted, starting soon enough to be tracked.
Ride acceptedSoon() => hourly(
  id: 'ride-accepted',
  status: 'accepted',
  at: fromNow(40),
  extra: {'acceptedAt': _iso(onDay(-1, 20, 15))},
);

Ride acceptedMultiStop() => multiStop(
  id: 'ride-multistop',
  status: 'accepted',
  at: onDay(1, 11),
  extra: {'acceptedAt': _iso(onDay(-1, 21, 5))},
);

/// At the pickup, waiting for the customer; the no-show opens in 10 minutes.
Ride arrived() {
  final at = fromNow(-5);
  return hourly(
    id: 'ride-arrived',
    status: 'arrived',
    at: at,
    extra: {
      'acceptedAt': _iso(onDay(-1, 20, 15)),
      'arrivedAt': _iso(at.subtract(const Duration(minutes: 4))),
      'noShowAt': _iso(at.add(const Duration(minutes: 15))),
    },
  );
}

/// An hourly trip underway, started 50 minutes ago.
Ride inProgressHourly() {
  final at = fromNow(-55);
  return hourly(
    id: 'ride-hourly',
    status: 'in_progress',
    at: at,
    extra: {
      'acceptedAt': _iso(onDay(-1, 20, 15)),
      'arrivedAt': _iso(at.subtract(const Duration(minutes: 6))),
      'startedAt': _iso(at.add(const Duration(minutes: 3))),
    },
  );
}

/// A pay-as-you-go trip underway, started 20 minutes ago.
Ride inProgressMetered() {
  final at = fromNow(-25);
  return metered(
    id: 'ride-payg',
    status: 'in_progress',
    at: at,
    extra: {
      'acceptedAt': _iso(at.subtract(const Duration(minutes: 40))),
      'arrivedAt': _iso(at.subtract(const Duration(minutes: 3))),
      'startedAt': _iso(at.add(const Duration(minutes: 2))),
    },
  );
}

/// Yesterday's hourly trip, paid, not yet rated by the driver.
Ride completedPaid({String id = 'ride-done'}) {
  final at = onDay(-1, 10);
  return hourly(
    id: id,
    status: 'completed',
    at: at,
    extra: {
      'acceptedAt': _iso(onDay(-2, 19, 40)),
      'arrivedAt': _iso(at.subtract(const Duration(minutes: 5))),
      'startedAt': _iso(at.add(const Duration(minutes: 2))),
      'completedAt': _iso(at.add(const Duration(hours: 3, minutes: 4))),
      'paymentStatus': 'paid',
      'paidAt': _iso(at.add(const Duration(hours: 3, minutes: 9))),
      'sharePaise': 44200,
    },
  );
}

/// A finished pay-as-you-go trip with a night charge, awaiting payment.
Ride completedMetered() {
  final at = onDay(-2, 22, 30);
  return metered(
    id: 'ride-done-payg',
    status: 'completed',
    at: at,
    minutes: 47,
    nightPaise: 5000,
    paymentStatus: 'due',
    extra: {
      'acceptedAt': _iso(at.subtract(const Duration(hours: 1))),
      'arrivedAt': _iso(at.subtract(const Duration(minutes: 4))),
      'startedAt': _iso(at.add(const Duration(minutes: 1))),
      'completedAt': _iso(at.add(const Duration(minutes: 48))),
    },
  );
}

/// A trip the customer ended early: charged for the time used.
Ride completedEndedEarly() {
  final at = onDay(-3, 15);
  return hourly(
    id: 'ride-done-early',
    status: 'completed',
    at: at,
    hours: 4,
    farePaise: 34000,
    extra: {
      'bookedFarePaise': 68000,
      'acceptedAt': _iso(at.subtract(const Duration(hours: 5))),
      'arrivedAt': _iso(at.subtract(const Duration(minutes: 7))),
      'startedAt': _iso(at),
      'completedAt': _iso(at.add(const Duration(hours: 2))),
      'paymentStatus': 'paid_out',
      'sharePaise': 28900,
      'myRating': {'stars': 5},
    },
  );
}

/// The customer cancelled at the pickup and owes the ₹50 fee.
Ride cancelledAtPickup() {
  final at = onDay(-1, 17, 30);
  return oneWay(
    id: 'ride-cancelled',
    status: 'cancelled',
    at: at,
    extra: {
      'acceptedAt': _iso(at.subtract(const Duration(hours: 3))),
      'arrivedAt': _iso(at.subtract(const Duration(minutes: 5))),
      'cancelledAt': _iso(at.add(const Duration(minutes: 6))),
      'cancelledBy': 'customer',
      'cancelReason': 'Flight got rescheduled',
      'cancellationFeePaise': 5000,
      'paymentStatus': 'due',
    },
  );
}

/// The rides of a driver a few weeks in: one soon, one tomorrow, and a
/// history.
List<Ride> history() => [
  acceptedSoon(),
  acceptedMultiStop(),
  completedPaid(),
  completedMetered(),
  completedEndedEarly(),
  cancelledAtPickup(),
];

// --- Money -----------------------------------------------------------------

/// What Ravi has earned: fares as booked, with his share after commission.
Earnings earnings() => Earnings(
  today: const EarningsPeriod(farePaise: 124000, rides: 3, netPaise: 105400),
  week: const EarningsPeriod(farePaise: 846000, rides: 19, netPaise: 719100),
  month: const EarningsPeriod(farePaise: 3175000, rides: 72, netPaise: 2698750),
  total: const EarningsPeriod(
    farePaise: 18430000,
    rides: 412,
    netPaise: 15665500,
  ),
  rating: const EarningsRating(average: 4.8, count: 96),
  payments: DriverPayments(
    awaitingCustomerPaise: 68000,
    awaitingCustomerRides: 2,
    duePaise: 241400,
    dueRides: 6,
    paidOutPaise: 2465000,
    lastPayoutAt: onDay(-3, 18, 20),
  ),
);

/// The bank transfers behind [earnings]' "Paid to your bank".
List<Payout> payouts() => [
  Payout(
    id: 'po2',
    amountPaise: 612000,
    rides: 14,
    reference: 'HDFCN52026113012345678',
    createdAt: onDay(-3, 18, 20),
  ),
  Payout(
    id: 'po1',
    amountPaise: 548500,
    rides: 12,
    reference: 'HDFCN52026112398765432',
    createdAt: onDay(-10, 18, 5),
  ),
];
