import 'dart:async';

import 'package:driver_app/core/services/location_service.dart';
import 'package:driver_app/features/rides/data/rides_repository.dart';
import 'package:driver_app/features/rides/domain/payout.dart';
import 'package:driver_app/features/rides/domain/ride.dart';

/// A ride as the backend sends it, with overridable fields.
Map<String, dynamic> rideJson({
  String id = 'r1',
  String tripType = 'roundTrip',
  String status = 'requested',
  String scheduledAt = '2026-10-26T09:00:00+05:30',
  int farePaise = 34000,
  bool withCustomer = false,
  double? customerRating,
  int customerRatingCount = 0,
  String? cancelledAt,
  String? cancelledBy,
  String? cancelReason,
  Map<String, dynamic>? myRating,
  bool approximate = false,
  String? noShowAt,
  String? paymentStatus,
  int? sharePaise,
  int? cancellationFeePaise,
  int? bookedFarePaise,
  String? startedAt,
}) => {
  'id': id,
  'tripType': tripType,
  'status': status,
  if (approximate) 'approximate': true,
  'scheduledAt': scheduledAt,
  'endsAt': '2026-10-26T12:00:00+05:30',
  'farePaise': farePaise,
  'fareEstimated': false,
  'pickup': {
    'address': approximate ? 'Saket, New Delhi' : 'Connaught Place, New Delhi',
    'lat': 28.63,
    'lng': 77.21,
  },
  'hours': 3,
  'car': {
    'registration': approximate ? '' : 'DL01AB1234',
    'carType': 'sedan',
    'transmission': 'automatic',
  },
  if (withCustomer)
    'customer': {
      'name': 'Asha Kumari',
      'phoneE164': '+919800000000',
      if (customerRating != null) 'rating': customerRating,
      'ratingCount': customerRatingCount,
    },
  'distanceM': 700.0,
  if (cancelledAt != null) 'cancelledAt': cancelledAt,
  if (cancelledBy != null) 'cancelledBy': cancelledBy,
  if (cancelReason != null) 'cancelReason': cancelReason,
  if (noShowAt != null) 'noShowAt': noShowAt,
  if (myRating != null) 'myRating': myRating,
  if (paymentStatus != null) 'paymentStatus': paymentStatus,
  if (sharePaise != null) 'sharePaise': sharePaise,
  if (cancellationFeePaise != null)
    'cancellationFeePaise': cancellationFeePaise,
  if (bookedFarePaise != null) 'bookedFarePaise': bookedFarePaise,
  if (startedAt != null) 'startedAt': startedAt,
};

Ride ride({
  String id = 'r1',
  String status = 'requested',
  String scheduledAt = '2026-10-26T09:00:00+05:30',
  String? cancelledAt,
  String? cancelledBy,
  String? cancelReason,
  Map<String, dynamic>? myRating,
  bool approximate = false,
  String? noShowAt,
  int farePaise = 34000,
  String? paymentStatus,
  int? sharePaise,
  int? cancellationFeePaise,
  int? bookedFarePaise,
  String? startedAt,
}) => Ride.tryParse(
  rideJson(
    id: id,
    status: status,
    approximate: approximate,
    noShowAt: noShowAt,
    farePaise: farePaise,
    paymentStatus: paymentStatus,
    sharePaise: sharePaise,
    cancellationFeePaise: cancellationFeePaise,
    bookedFarePaise: bookedFarePaise,
    startedAt: startedAt,
    scheduledAt: scheduledAt,
    cancelledAt: cancelledAt,
    cancelledBy: cancelledBy,
    cancelReason: cancelReason,
    myRating: myRating,
  ),
)!;

/// A pay-as-you-go ride as the backend sends it
/// (`docs/features/pay-as-you-go.md`): no `hours` or `bookedFarePaise`, an
/// `endsAt` two hours after the start — planning only, never shown — and a
/// `meter`. Until the trip is completed the meter is just the rate and the
/// fare its minimum; pass the [minutes] the trip took for a completed one,
/// whose meter parts add up to the fare.
Map<String, dynamic> payAsYouGoJson({
  String id = 'p1',
  String status = 'requested',
  bool approximate = false,
  bool withCustomer = false,
  int perMinutePaise = 200,
  int? minutes,
  int nightPaise = 0,
  String? startedAt,
  String? paymentStatus,
}) {
  const minFarePaise = 6000;
  const includedMinutes = 15;
  final extra = minutes == null || minutes < includedMinutes
      ? 0
      : minutes - includedMinutes;
  final timePaise = perMinutePaise * extra;
  final base = rideJson(
    id: id,
    tripType: 'payAsYouGo',
    status: status,
    approximate: approximate,
    withCustomer: withCustomer,
    farePaise: minutes == null
        ? minFarePaise
        : minFarePaise + timePaise + nightPaise,
    startedAt: startedAt,
    paymentStatus: paymentStatus,
  )..remove('hours');
  return {
    ...base,
    'endsAt': '2026-10-26T11:00:00+05:30',
    'fareEstimated': minutes == null,
    'meter': {
      'minFarePaise': minFarePaise,
      'includedMinutes': includedMinutes,
      'perMinutePaise': perMinutePaise,
      if (minutes != null) ...{
        'minutes': minutes,
        'timePaise': timePaise,
        'nightPaise': nightPaise,
      },
    },
  };
}

/// [payAsYouGoJson], parsed.
Ride payAsYouGo({
  String id = 'p1',
  String status = 'requested',
  bool approximate = false,
  bool withCustomer = false,
  int perMinutePaise = 200,
  int? minutes,
  int nightPaise = 0,
  String? startedAt,
  String? paymentStatus,
}) => Ride.tryParse(
  payAsYouGoJson(
    id: id,
    status: status,
    approximate: approximate,
    withCustomer: withCustomer,
    perMinutePaise: perMinutePaise,
    minutes: minutes,
    nightPaise: nightPaise,
    startedAt: startedAt,
    paymentStatus: paymentStatus,
  ),
)!;

/// An in-memory [RidesRepository] that records calls and plays back canned
/// answers.
class FakeRidesRepository implements RidesRepository {
  List<Ride> openRides = [];
  List<Ride> mine = [];
  Earnings summary = const Earnings();
  List<Payout> payoutList = [];

  /// When set, [payouts] throws it.
  RidesException? payoutsFailure;

  /// How many times each read was asked for.
  int requestsCalls = 0;
  int myRidesCalls = 0;
  int earningsCalls = 0;

  /// When set, [act] throws this for the given action.
  Map<RideAction, RidesException> failures = {};

  /// When set, [act] answers with this ride for the given action — e.g. a
  /// completion whose fare the server changed.
  Map<RideAction, Ride> replies = {};

  final List<(String, RideAction)> acted = [];

  /// The code sent with the last start.
  String? lastOtp;

  /// The stars/note sent with the last rating.
  (int, String?)? lastRating;
  final List<bool> duty = [];

  /// Every `(lat, lng, heading)` sent to [shareLocation].
  final List<(double, double, double?)> sharedLocations = [];

  /// When true, [shareLocation] throws instead of recording.
  bool failShareLocation = false;

  @override
  Future<List<Ride>> requests({double? lat, double? lng}) async {
    requestsCalls++;
    return openRides;
  }

  @override
  Future<List<Ride>> myRides() async {
    myRidesCalls++;
    return mine;
  }

  @override
  Future<Ride?> act(
    String id,
    RideAction action, {
    String? otp,
    int? stars,
    String? note,
  }) async {
    acted.add((id, action));
    if (action == RideAction.start) lastOtp = otp;
    if (action == RideAction.rate) lastRating = (stars ?? 0, note);
    final failure = failures[action];
    if (failure != null) throw failure;
    final reply = replies[action];
    if (reply != null) return reply;
    final status = switch (action) {
      RideAction.accept => 'accepted',
      RideAction.arrive => 'arrived',
      RideAction.start => 'in_progress',
      RideAction.complete => 'completed',
      RideAction.rate => 'completed',
      RideAction.noShow => 'cancelled',
      _ => null,
    };
    if (status == null) return null;
    return Ride.tryParse(
      rideJson(
        id: id,
        status: status,
        withCustomer: true,
        cancelledBy: action == RideAction.noShow ? 'no_show' : null,
        myRating: action == RideAction.rate
            ? {'stars': stars ?? 0, if (note != null) 'note': note}
            : null,
      ),
    );
  }

  @override
  Future<Earnings> earnings() async {
    earningsCalls++;
    return summary;
  }

  @override
  Future<List<Payout>> payouts() async {
    final failure = payoutsFailure;
    if (failure != null) throw failure;
    return payoutList;
  }

  @override
  Future<void> setDuty({required bool online, double? lat, double? lng}) async {
    duty.add(online);
  }

  @override
  Future<void> shareLocation({
    required double lat,
    required double lng,
    double? heading,
  }) async {
    if (failShareLocation) throw const RidesException('boom');
    sharedLocations.add((lat, lng, heading));
  }
}

/// A [LocationService] that answers with a fixed position, and whose
/// position stream is driven by the test via [emit].
class FakeLocationService implements LocationService {
  FakeLocationService([this.position = (lat: 28.63, lng: 77.21)]);

  final DevicePosition? position;
  final _controller = StreamController<DeviceFix>.broadcast();

  @override
  Future<DevicePosition?> currentPosition({
    Duration timeout = const Duration(seconds: 8),
  }) async => position;

  @override
  Future<LocationPermissionResult> requestPermission() async =>
      LocationPermissionResult.granted;

  @override
  Stream<DeviceFix> positionStream() => _controller.stream;

  /// Pushes a fix to anything listening to [positionStream].
  void emit(DeviceFix fix) => _controller.add(fix);
}
