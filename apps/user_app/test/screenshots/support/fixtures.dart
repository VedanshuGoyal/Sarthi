// Sample data for the screenshots: one customer, their cars, their rides
// in every state, and the provider overrides that put them on screen with
// no network. Built on the fakes the widget tests use
// (test/support/fake_booking_server.dart, fake_location_repository.dart,
// fake_backend.dart).
//
// Ride times are relative to now, as the app reads the real clock for
// "Today", "Tomorrow" and how long a trip has run.

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:user_app/features/auth/auth_providers.dart';
import 'package:user_app/features/auth/data/auth_repository.dart';
import 'package:user_app/features/auth/domain/auth_user.dart';
import 'package:user_app/features/auth/view/registration_screen.dart';
import 'package:user_app/features/auth/view_model/registration_view_model.dart';
import 'package:user_app/features/home/view/user_home_shell.dart';
import 'package:user_app/features/ride/data/cars_repository.dart';
import 'package:user_app/features/ride/domain/car.dart';
import 'package:user_app/features/ride/domain/car_type.dart';
import 'package:user_app/features/ride/domain/geo_point.dart';
import 'package:user_app/features/ride/domain/hire_booking.dart';
import 'package:user_app/features/ride/domain/my_booking.dart';
import 'package:user_app/features/ride/domain/pickup_location.dart';
import 'package:user_app/features/ride/domain/transmission.dart';
import 'package:user_app/features/ride/help_safety_providers.dart';
import 'package:user_app/features/ride/ride_providers.dart';
import 'package:user_app/features/ride/view/booking_details_screen.dart';
import 'package:user_app/features/ride/view/multi_stop_planner_screen.dart';
import 'package:user_app/features/ride/view/one_way_details_screen.dart';
import 'package:user_app/features/ride/view/one_way_review_screen.dart';
import 'package:user_app/features/ride/view/ride_details_screen.dart';
import 'package:user_app/features/ride/view_model/booking_details_view_model.dart';
import 'package:user_app/features/ride/view_model/multi_stop_planner_view_model.dart';
import 'package:user_app/features/ride/view_model/my_bookings_view_model.dart';
import 'package:user_app/features/ride/view_model/one_way_details_view_model.dart';
import 'package:user_app/features/ride/view_model/one_way_review_view_model.dart';
import 'package:user_app/features/ride/view_model/saved_cars_view_model.dart';
import 'package:user_app/features/ride/view_model/trip_start_view_model.dart';

import '../../support/fake_backend.dart';
import '../../support/fake_booking_server.dart';
import '../../support/fake_location_repository.dart';

final sampleUser = AuthUser(
  id: 'u1',
  phoneE164: '+919876543210',
  name: 'Asha Sharma',
  email: 'asha.sharma@example.com',
  dateOfBirth: DateTime(1992, 3, 14),
);

const sampleCars = [
  Car(
    id: 'c1',
    registration: 'DL01AB1234',
    type: CarType.sedan,
    transmission: Transmission.manual,
  ),
  Car(
    id: 'c2',
    registration: 'DL05MN0007',
    type: CarType.suv,
    transmission: Transmission.automatic,
  ),
];

const samplePickup = PickupLocation(
  address: 'Connaught Place, New Delhi',
  point: GeoPoint(latitude: 28.6315, longitude: 77.2167),
  placeId: 'p1',
);

/// [hour]:[minute] on the day [days] from today (negative: before today).
DateTime day(int days, {int hour = 9, int minute = 30}) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + days, hour, minute);
}

/// [time] before now.
DateTime ago(Duration time) => DateTime.now().subtract(time);

String _wire(DateTime time) => time.toUtc().toIso8601String();

/// One ride as the backend sends it ([bookingJson] / [payAsYouGoJson]),
/// with the parts each trip type really has and every timestamp placed
/// around [at], its booked start.
///
/// [tripType] is `roundTrip` ([hours] long), `oneWay`, `multiStop` or
/// `payAsYouGo` (which took [minutes] once completed). The driver, start
/// code and milestones follow from [status].
Map<String, dynamic> ride({
  required String status,
  required DateTime at,
  String id = 'b1',
  String tripType = 'roundTrip',
  int hours = 4,
  int farePaise = 64000,
  int? minutes,
  Duration took = const Duration(hours: 3, minutes: 52),
  String? paymentStatus,
  bool paid = false,
  Map<String, dynamic>? myRating,
  String? cancelReason,
  int? cancellationFeePaise,
  int? bookedFarePaise,
  int? carriedPaise,
}) {
  final withDriver = status != 'requested' && status != 'expired';
  final reached = const [
    'arrived',
    'in_progress',
    'completed',
  ].contains(status);
  final started = const ['in_progress', 'completed'].contains(status);
  final done = status == 'completed';
  final otp = const ['accepted', 'arrived'].contains(status) ? '4821' : null;
  final startedAt = at.add(const Duration(minutes: 3));
  final completedAt = startedAt.add(
    tripType == 'payAsYouGo' ? Duration(minutes: minutes ?? 47) : took,
  );
  final payment = paid
      ? {
          'mode': 'UPI_INTENT',
          'utr': '412345678901',
          'merchantOrderId': 'MOJUD_${id}_m3k9',
          'paidAt': _wire(completedAt.add(const Duration(minutes: 4))),
        }
      : null;
  final payStatus = paid ? 'paid' : paymentStatus;

  final Map<String, dynamic> json;
  if (tripType == 'payAsYouGo') {
    json = payAsYouGoJson(
      id: id,
      status: status,
      scheduledAt: _wire(at),
      withDriver: withDriver,
      otp: otp,
      paymentStatus: payStatus,
      payment: payment,
      carriedPaise: carriedPaise,
      minutes: done ? minutes ?? 47 : null,
    );
  } else {
    json = bookingJson(
      id: id,
      status: status,
      tripType: tripType,
      scheduledAt: _wire(at),
      withDriver: withDriver,
      otp: otp,
      myRating: myRating,
      cancelReason: cancelReason,
      paymentStatus: payStatus,
      payment: payment,
      fareBreakdown: paid ? {'basePaise': farePaise} : null,
      farePaise: farePaise,
      cancellationFeePaise: cancellationFeePaise,
      bookedFarePaise: bookedFarePaise,
      carriedPaise: carriedPaise,
      hours: tripType == 'roundTrip' ? hours : null,
    );
    switch (tripType) {
      case 'roundTrip':
        for (final key in const [
          'destination',
          'stops',
          'stopCount',
          'estimatedMinutes',
        ]) {
          json.remove(key);
        }
        json['endsAt'] = _wire(at.add(Duration(hours: hours)));
      case 'oneWay':
        json
          ..remove('stops')
          ..remove('stopCount')
          ..['destination'] = {
            'address': 'Indira Gandhi International Airport, Terminal 3',
            'lat': 28.5562,
            'lng': 77.1000,
          }
          ..['estimatedMinutes'] = 55
          ..['endsAt'] = _wire(at.add(const Duration(minutes: 55)));
      default:
        final stops = json['stops'] as List<dynamic>;
        for (final (i, stop) in stops.indexed) {
          (stop as Map<String, dynamic>)['departBy'] = _wire(
            at.add(Duration(hours: i + 1)),
          );
        }
        json
          ..remove('destination')
          ..['endsAt'] = _wire(at.add(const Duration(minutes: 150)));
    }
  }

  final createdAt = at.subtract(const Duration(hours: 26));
  json['createdAt'] = _wire(createdAt);
  if (withDriver) {
    json['acceptedAt'] = _wire(createdAt.add(const Duration(minutes: 25)));
  }
  if (reached) {
    json['arrivedAt'] = _wire(at.subtract(const Duration(minutes: 6)));
  }
  if (started) json['startedAt'] = _wire(startedAt);
  if (done) {
    json['completedAt'] = _wire(completedAt);
    json['fareEstimated'] = false;
  }
  if (status == 'cancelled') {
    json['cancelledAt'] = _wire(at.subtract(const Duration(hours: 3)));
  }
  return json;
}

/// What the Activity tab holds for a customer who uses the app: two rides
/// ahead, and finished ones in each state (to pay, paid and rated, paid,
/// cancelled, never taken by a driver).
List<Map<String, dynamic>> sampleRides() => [
  ride(id: 'u1', status: 'accepted', at: day(1)),
  ride(
    id: 'u2',
    status: 'requested',
    tripType: 'oneWay',
    at: day(3, hour: 6, minute: 15),
    farePaise: 45000,
  ),
  ride(
    id: 'p1',
    status: 'completed',
    tripType: 'payAsYouGo',
    at: ago(const Duration(hours: 30)),
    paymentStatus: 'due',
  ),
  ride(
    id: 'p2',
    status: 'completed',
    at: day(-4, hour: 10, minute: 0),
    paid: true,
    myRating: {'stars': 5, 'note': 'Careful driver, on time.'},
  ),
  ride(
    id: 'p3',
    status: 'completed',
    tripType: 'multiStop',
    at: day(-9, hour: 15, minute: 45),
    paid: true,
  ),
  ride(
    id: 'p4',
    status: 'cancelled',
    tripType: 'oneWay',
    at: day(-12, hour: 7, minute: 0),
    cancelReason: 'Plans changed',
    farePaise: 45000,
  ),
  ride(id: 'p5', status: 'expired', at: day(-20, hour: 21, minute: 0)),
];

/// A ride that ended forty minutes ago and has no rating yet: opening the
/// app asks for one.
Map<String, dynamic> justFinishedRide() => ride(
  id: 'r1',
  status: 'completed',
  at: ago(const Duration(hours: 4, minutes: 35)),
  paymentStatus: 'due',
);

/// The rides list and its backend, holding [rides].
List<Override> _rides(List<Map<String, dynamic>> rides) {
  // The driver, 1.8 km from the pickup, as of eight seconds ago.
  final server = FakeBookingServer(rides)
    ..location = {
      'lat': 28.6450,
      'lng': 77.2260,
      'heading': 200.0,
      'updatedAt': _wire(ago(const Duration(seconds: 8))),
    };
  final repository = server.repository();
  return [
    bookingRepositoryProvider.overrideWithValue(repository),
    myBookingsViewModelProvider.overrideWith(
      (ref) => MyBookingsViewModel(
        repository: repository,
        initialBookings: [for (final ride in rides) MyBooking.tryParse(ride)!],
      ),
    ),
    supportPhoneProvider.overrideWith((ref) async => '+911140001234'),
  ];
}

/// The signed-in app — Home, Activity and Account — for [sampleUser] with
/// [rides], their saved cars and a pickup already found by GPS.
Widget shell({List<Map<String, dynamic>> rides = const []}) => ProviderScope(
  overrides: [
    ..._rides(rides),
    locationRepositoryProvider.overrideWithValue(FakeLocationRepository()),
    _savedCars(),
    tripStartViewModelProvider.overrideWith(
      (ref) => TripStartViewModel(
        repository: FakeLocationRepository(),
        initialStart: samplePickup,
      ),
    ),
  ],
  child: UserHomeShell(user: sampleUser),
);

/// The details screen of [ride], with [others] also in the customer's list.
Widget rideDetails(
  Map<String, dynamic> ride, {
  List<Map<String, dynamic>> others = const [],
}) => ProviderScope(
  overrides: _rides([ride, ...others]),
  child: RideDetailsScreen(bookingId: ride['id'] as String),
);

/// The sign-in flow at [step] — past the first one, for a number already
/// typed in.
Widget registration(RegistrationStep step) => ProviderScope(
  overrides: [
    registrationViewModelProvider.overrideWith(
      (ref) => RegistrationViewModel(
        repository: AuthRepository(client: fakeBackendClient()),
        initialStep: step,
        phoneNational: step == RegistrationStep.phone ? '' : '9876543210',
      ),
    ),
  ],
  child: const RegistrationScreen(),
);

// --- The booking steps -------------------------------------------------------
// lib/features/ride/previews.dart has builders for these too, but the dates
// in them are fixed (July 2026) and now in the past, which the screens
// rightly refuse. These start tomorrow morning instead.

const sampleDestination = PickupLocation(
  address: 'Indira Gandhi International Airport, Terminal 3',
  point: GeoPoint(latitude: 28.5562, longitude: 77.1000),
  placeId: 'p2',
);

Override _savedCars() => savedCarsViewModelProvider.overrideWith(
  (ref) =>
      SavedCarsViewModel(repository: CarsRepository(), initialCars: sampleCars),
);

/// The Round Trip page, filled in and ready to confirm: [hours] by the
/// hour, or pay as you go with [mode].
Widget booking({HireMode mode = HireMode.byTheHour, int hours = 4}) =>
    ProviderScope(
      overrides: [
        ..._rides(const []),
        _savedCars(),
        tripStartViewModelProvider.overrideWith(
          (ref) => TripStartViewModel(
            repository: FakeLocationRepository(),
            initialStart: samplePickup,
          ),
        ),
        bookingDetailsViewModelProvider.overrideWith(
          (ref) => BookingDetailsViewModel(
            initialMode: mode,
            initialHours: hours,
            initialScheduledAt: day(1),
            initialCar: sampleCars.first,
          ),
        ),
      ],
      child: const BookingDetailsScreen(),
    );

/// The One-Way "when / which car" step, filled in.
Widget oneWayDetails() => ProviderScope(
  overrides: [
    _savedCars(),
    oneWayDetailsViewModelProvider.overrideWith(
      (ref, route) => OneWayDetailsViewModel(
        route: route,
        initialScheduledAt: day(1),
        initialCar: sampleCars.first,
      ),
    ),
  ],
  child: const OneWayDetailsScreen(
    start: samplePickup,
    destination: sampleDestination,
  ),
);

/// The One-Way review step, the drive time known.
Widget oneWayReview() => ProviderScope(
  overrides: [
    ..._rides(const []),
    oneWayReviewViewModelProvider.overrideWith(
      (ref, draft) => OneWayReviewViewModel(
        draft: draft,
        initialTravelTime: const Duration(minutes: 55),
      ),
    ),
  ],
  child: OneWayReviewScreen(
    draft: (
      start: samplePickup,
      destination: sampleDestination,
      scheduledAt: day(1),
      car: sampleCars.first,
    ),
  ),
);

/// The Multi-Stop planner starting tomorrow at 9:00: one empty stop, or
/// with [planned] two errands and a car, ready to confirm. [conflict] makes
/// the second stop leave before the first.
Widget planner({bool planned = false, bool conflict = false}) => ProviderScope(
  overrides: [
    ..._rides(const []),
    _savedCars(),
    multiStopPlannerViewModelProvider.overrideWith(
      (ref, start) => MultiStopPlannerViewModel(
        start: start,
        initialScheduledAt: day(1, hour: 9, minute: 0),
        initialCar: planned ? sampleCars.first : null,
        initialStops: planned || conflict
            ? [
                StopDraft(
                  id: 0,
                  location: const PickupLocation(
                    address: 'Apollo Pharmacy, Lajpat Nagar, New Delhi',
                    point: GeoPoint(latitude: 28.5677, longitude: 77.2433),
                    placeId: 's1',
                  ),
                  task: 'Collect the prescription refill for Sharma.',
                  departBy: day(1, hour: conflict ? 12 : 10, minute: 30),
                ),
                StopDraft(
                  id: 1,
                  location: const PickupLocation(
                    address:
                        'Passport Seva Kendra, Bhikaji Cama Place, New Delhi',
                    point: GeoPoint(latitude: 28.5679, longitude: 77.1859),
                    placeId: 's2',
                  ),
                  task: 'Drop the signed forms at counter 4.',
                  departBy: day(1, hour: conflict ? 10 : 12, minute: 15),
                ),
              ]
            : null,
      ),
    ),
  ],
  child: const MultiStopPlannerScreen(start: samplePickup),
);
