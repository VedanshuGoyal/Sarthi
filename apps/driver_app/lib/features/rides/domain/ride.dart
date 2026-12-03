/// Where a ride sits in its life, as the backend reports it.
///
/// A ride the driver hasn't taken is [requested]; once accepted it moves
/// strictly forward — [accepted] → [arrived] → [inProgress] → [completed].
/// Its words for the driver: `RideStatus.labelIn` in `view/ride_labels.dart`.
enum RideStatus {
  requested('requested'),
  accepted('accepted'),
  arrived('arrived'),
  inProgress('in_progress'),
  completed('completed'),
  cancelled('cancelled'),

  /// A status this app version doesn't know — a newer server's. Such a ride
  /// sits in no tab and offers no actions (the app can't tell what's
  /// allowed next); [Ride.rawStatus] keeps what the server sent.
  unknown('');

  const RideStatus(this.wireName);

  /// The value the backend sends.
  final String wireName;

  /// Parses the backend's status. One this build doesn't know is [unknown]
  /// — never a guess like [requested], which would offer to accept a ride
  /// that may already be over.
  static RideStatus fromWire(Object? value) {
    for (final status in values) {
      if (status != unknown && status.wireName == value) return status;
    }
    return unknown;
  }

  /// The ride is the driver's and still ahead of them or underway.
  bool get isActive =>
      this == accepted || this == arrived || this == inProgress;
}

/// The ways a customer books a driver.
enum TripKind {
  roundTrip('roundTrip'),
  oneWay('oneWay'),
  multiStop('multiStop'),

  /// No hours booked: the customer pays for the minutes the trip takes, at
  /// the ride's [Ride.meter] rate.
  payAsYouGo('payAsYouGo'),

  /// A trip type this app version doesn't know — a newer server's. Shown as
  /// a plain booking for its time span rather than as a round trip, whose
  /// hours it may not have.
  other('');

  const TripKind(this.wireName);

  final String wireName;

  static TripKind fromWire(Object? value) {
    for (final kind in values) {
      if (kind != other && kind.wireName == value) return kind;
    }
    return other;
  }
}

/// One address on a ride.
class RidePlace {
  const RidePlace({
    required this.address,
    required this.lat,
    required this.lng,
  });

  final String address;
  final double lat;
  final double lng;

  /// The first comma-separated part — "Connaught Place" out of
  /// "Connaught Place, New Delhi, Delhi 110001, India" — for compact rows.
  String get shortName {
    final first = address.split(',').first.trim();
    return first.isEmpty ? address : first;
  }

  factory RidePlace.fromJson(Map<String, dynamic> json) => RidePlace(
    address: json['address'] as String? ?? '',
    lat: (json['lat'] as num?)?.toDouble() ?? 0,
    lng: (json['lng'] as num?)?.toDouble() ?? 0,
  );
}

/// An errand on a multi-stop ride.
class RideStop {
  const RideStop({required this.place, this.task = '', this.departBy});

  final RidePlace place;
  final String task;

  /// When the driver should leave this stop.
  final DateTime? departBy;

  factory RideStop.fromJson(Map<String, dynamic> json) => RideStop(
    place: RidePlace.fromJson(json['place'] as Map<String, dynamic>? ?? {}),
    task: json['task'] as String? ?? '',
    departBy: _time(json['departBy']),
  );
}

/// The customer's own car, which the driver drives.
class RideCar {
  const RideCar({
    required this.registration,
    required this.carType,
    required this.transmission,
  });

  final String registration;

  /// hatchback | sedan | suv | luxury.
  final String carType;

  /// manual | automatic.
  final String transmission;

  factory RideCar.fromJson(Map<String, dynamic> json) => RideCar(
    registration: json['registration'] as String? ?? '',
    carType: json['carType'] as String? ?? '',
    transmission: json['transmission'] as String? ?? '',
  );
}

/// Who the driver is driving for. Only sent once the ride is theirs.
class RideCustomer {
  const RideCustomer({
    required this.name,
    required this.phoneE164,
    this.rating,
    this.ratingCount = 0,
  });

  final String name;
  final String phoneE164;

  /// The customer's average rating from other drivers, or null when
  /// [ratingCount] is 0 — the backend omits it rather than sending a 0.
  final double? rating;
  final int ratingCount;

  factory RideCustomer.fromJson(Map<String, dynamic> json) => RideCustomer(
    name: json['name'] as String? ?? '',
    phoneE164: json['phoneE164'] as String? ?? '',
    rating: (json['rating'] as num?)?.toDouble(),
    ratingCount: (json['ratingCount'] as num?)?.toInt() ?? 0,
  );
}

/// A 1–5 star rating with an optional note, given by one side of a ride to
/// the other.
class RideRating {
  const RideRating({required this.stars, this.note});

  final int stars;
  final String? note;

  /// Parses `myRating`, or null when absent or unreadable.
  static RideRating? tryParse(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final stars = json['stars'];
    if (stars is! num) return null;
    final note = json['note'];
    return RideRating(stars: stars.toInt(), note: note is String ? note : null);
  }
}

/// A pay-as-you-go trip's rate and, once the trip is completed, the time it
/// took and what that came to. Amounts are in paise.
class RideMeter {
  const RideMeter({
    required this.minFarePaise,
    required this.includedMinutes,
    required this.perMinutePaise,
    this.minutes,
    this.timePaise,
    this.nightPaise,
  });

  /// The least the trip costs. It covers the first [includedMinutes].
  final int minFarePaise;
  final int includedMinutes;

  /// What each minute after the first [includedMinutes] costs.
  final int perMinutePaise;

  /// Every minute the trip took, from its start to its end. Null until the
  /// trip is completed.
  final int? minutes;

  /// The charge for the minutes past [includedMinutes]. Null until the trip
  /// is completed.
  final int? timePaise;

  /// The night charge — 0 for a daytime trip. Null until the trip is
  /// completed.
  final int? nightPaise;

  /// The minutes charged at [perMinutePaise]: those past [includedMinutes].
  /// Null until the trip is completed.
  int? get extraMinutes => switch (minutes) {
    final used? => used > includedMinutes ? used - includedMinutes : 0,
    null => null,
  };

  /// Parses `meter`, or null when absent or unreadable — the ride then
  /// shows its plain fare.
  static RideMeter? tryParse(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    int? whole(String key) => switch (json[key]) {
      final num n => n.toInt(),
      _ => null,
    };
    final minFare = whole('minFarePaise');
    final included = whole('includedMinutes');
    final perMinute = whole('perMinutePaise');
    if (minFare == null || included == null || perMinute == null) return null;
    return RideMeter(
      minFarePaise: minFare,
      includedMinutes: included,
      perMinutePaise: perMinute,
      minutes: whole('minutes'),
      timePaise: whole('timePaise'),
      nightPaise: whole('nightPaise'),
    );
  }
}

/// Where the money for a completed ride — or a cancelled one with a
/// [Ride.cancellationFeePaise] — stands.
enum RidePaymentStatus {
  /// Nothing to pay: not completed yet, or cancelled free.
  none(''),

  /// Completed (or cancelled with a fee); the customer hasn't paid yet.
  due('due'),

  /// The customer paid Mātali; the driver's share comes in the next payout.
  paid('paid'),

  /// The driver's share has gone to their bank.
  paidOut('paid_out');

  const RidePaymentStatus(this.wireName);

  final String wireName;

  static RidePaymentStatus fromWire(Object? value) => values.firstWhere(
    (s) => s != none && s.wireName == value,
    orElse: () => none,
  );
}

/// A ride as the driver app shows it — an open request, or one of the
/// driver's own rides.
class Ride {
  const Ride({
    required this.id,
    required this.kind,
    required this.status,
    required this.scheduledAt,
    required this.endsAt,
    required this.farePaise,
    required this.pickup,
    this.rawStatus,
    this.approximate = false,
    this.fareEstimated = false,
    this.destination,
    this.stops = const [],
    this.hours,
    this.estimatedMinutes,
    this.car,
    this.customer,
    this.distanceM,
    this.acceptedAt,
    this.arrivedAt,
    this.startedAt,
    this.completedAt,
    this.cancelledAt,
    this.cancelledBy,
    this.cancelReason,
    this.noShowAt,
    this.myRating,
    this.paymentStatus = RidePaymentStatus.none,
    this.paidAt,
    this.sharePaise,
    this.cancellationFeePaise,
    this.bookedFarePaise,
    this.meter,
  });

  final String id;
  final TripKind kind;
  final RideStatus status;

  /// The status exactly as the server sent it. Kept for a
  /// [RideStatus.unknown] one, so the driver still sees what a newer server
  /// calls it (`Ride.statusLabelIn` in `view/ride_labels.dart`).
  final String? rawStatus;

  /// An open request as drivers see it before accepting: each place is its
  /// locality (e.g. "Saket, New Delhi") with coordinates rounded to about a
  /// kilometre, stops carry no errand and the car no number plate. The
  /// exact addresses, plate and customer come with the accepted ride.
  final bool approximate;

  /// When the driver should be at the pickup.
  final DateTime scheduledAt;

  /// When the driver should be free again. On a pay-as-you-go trip it's
  /// planning only — it keeps the driver's next ride clear — and is never
  /// shown: see [bookedEnd].
  final DateTime endsAt;

  /// The fare in paise. [fareEstimated] when the server derived it from the
  /// trip's length rather than the customer being quoted it. On a
  /// pay-as-you-go trip it's only the minimum until the trip is completed
  /// ([fareIsMinimum]).
  final int farePaise;
  final bool fareEstimated;

  final RidePlace pickup;

  /// Where a one-way trip ends.
  final RidePlace? destination;

  /// A multi-stop trip's errands, in order.
  final List<RideStop> stops;

  /// Hours hired, on a round trip.
  final int? hours;

  /// Predicted drive time, on a one-way trip.
  final int? estimatedMinutes;

  final RideCar? car;
  final RideCustomer? customer;

  /// Straight-line distance from the driver to the pickup, on requests.
  final double? distanceM;

  final DateTime? acceptedAt;
  final DateTime? arrivedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;

  /// When the customer cancelled this ride, if they did.
  final DateTime? cancelledAt;

  /// Who cancelled: `"customer"`, or `"no_show"` when the driver closed
  /// the ride because the customer never came to the pickup.
  final String? cancelledBy;

  /// The reason the customer picked (or typed), or what the server wrote
  /// for a no-show, if any.
  final String? cancelReason;

  /// While the driver waits at the pickup: when they may close the ride as
  /// a no-show ([RideAction.noShow]). The backend sets it 15 minutes after
  /// the later of their arrival and the booked start.
  final DateTime? noShowAt;

  /// Whether, at [now], the driver may close this ride as a no-show.
  bool canCloseAsNoShowAt(DateTime now) =>
      status == RideStatus.arrived &&
      noShowAt != null &&
      !now.isBefore(noShowAt!);

  /// What this driver gave the customer, once they've rated them.
  final RideRating? myRating;

  /// Whether the customer has paid for the completed ride (or the
  /// cancellation fee), and when.
  final RidePaymentStatus paymentStatus;
  final DateTime? paidAt;

  /// The driver's part of a paid ride: the payment less Mātali's commission.
  final int? sharePaise;

  /// On a ride the customer cancelled after the driver reached the pickup:
  /// the fee they're charged, which the driver gets like a fare (less
  /// Mātali's commission). The backend omits it when there's none.
  final int? cancellationFeePaise;

  /// On a completed ride whose charge isn't the booked fare: the fare as
  /// booked. [farePaise] is then what the customer is charged for the time
  /// used — no more when they ended the trip early ([endedEarly]), more when
  /// it ran past the booked time ([ranOverTime]).
  final int? bookedFarePaise;

  /// On a pay-as-you-go trip ([TripKind.payAsYouGo]): its rate and, once
  /// completed, the minutes it took and their charge. The backend sends it
  /// on no other kind.
  final RideMeter? meter;

  /// The customer booked no hours and pays for the minutes the trip takes.
  /// Such a trip has no booked time to end early or run past.
  bool get isPayAsYouGo => kind == TripKind.payAsYouGo;

  /// The rate of a pay-as-you-go trip whose fare is still open: until it's
  /// completed, [farePaise] is only the least it will cost. Null once
  /// completed, and on every other kind.
  RideMeter? get openMeter =>
      isPayAsYouGo && status != RideStatus.completed ? meter : null;

  /// [farePaise] is the least the trip will cost, not what it costs: see
  /// [openMeter].
  bool get fareIsMinimum => openMeter != null;

  /// The [meter] of a completed pay-as-you-go trip, with the minutes it took
  /// and what they came to. Null until then, and on every other kind.
  RideMeter? get finalMeter => switch (meter) {
    final m?
        when isPayAsYouGo &&
            status == RideStatus.completed &&
            m.minutes != null =>
      m,
    _ => null,
  };

  /// When the booked time is up: [endsAt] — or null on a pay-as-you-go
  /// trip, which runs until the driver or the customer ends it.
  DateTime? get bookedEnd => isPayAsYouGo ? null : endsAt;

  /// The customer cancelled at the pickup and owes the driver a fee.
  bool get hasCancellationFee =>
      status == RideStatus.cancelled && (cancellationFeePaise ?? 0) > 0;

  /// The customer ended the trip before its booked time was up: charged for
  /// the time used, never more than booked. Never a pay-as-you-go trip.
  bool get endedEarly => switch (bookedFarePaise) {
    final booked? =>
      !isPayAsYouGo && status == RideStatus.completed && farePaise <= booked,
    null => false,
  };

  /// The trip ran past its booked time and the grace ([overtimeGrace]): the
  /// customer is charged the hourly tariff for the hours used, more than
  /// booked. Never a pay-as-you-go trip.
  bool get ranOverTime => switch (bookedFarePaise) {
    final booked? =>
      !isPayAsYouGo && status == RideStatus.completed && farePaise > booked,
    null => false,
  };

  /// How long past its booked hours a trip may run before the extra time is
  /// charged.
  static const overtimeGrace = Duration(minutes: 15);

  /// The whole hours the customer booked: [hours] on a round trip, otherwise
  /// the booked span ([duration]) rounded up — at least 1. Null on a
  /// pay-as-you-go trip, which books none.
  int? get bookedHours {
    if (isPayAsYouGo) return null;
    final hired = hours;
    if (kind == TripKind.roundTrip && hired != null && hired > 0) return hired;
    const perHour = Duration.microsecondsPerHour;
    final rounded = (duration.inMicroseconds + perHour - 1) ~/ perHour;
    return rounded < 1 ? 1 : rounded;
  }

  /// When a trip underway starts being charged for extra time: its start
  /// plus [bookedHours] plus [overtimeGrace]. Null until it has started —
  /// and always on a pay-as-you-go trip, which has no extra time: every
  /// minute is charged alike.
  DateTime? get overtimeFrom => switch (bookedHours) {
    final booked? => startedAt?.add(Duration(hours: booked) + overtimeGrace),
    null => null,
  };

  /// Whether, at [now], the trip is underway and past its booked time and
  /// the grace — the extra time is charged to the customer by the hour.
  bool isPastBookedTimeAt(DateTime now) {
    final from = overtimeFrom;
    return status == RideStatus.inProgress && from != null && now.isAfter(from);
  }

  /// The fare in whole rupees, for display.
  int get fareRupees => (farePaise / 100).round();

  /// How long the driver is booked for — on a pay-as-you-go trip, only how
  /// long their diary is kept clear ([endsAt]).
  Duration get duration => endsAt.difference(scheduledAt);

  /// Whether, at [now], this ride is inside the live-tracking window: the
  /// driver still holds it ([RideStatus.isActive]) and it's at most 60
  /// minutes before the scheduled pickup.
  bool isTrackableAt(DateTime now) =>
      status.isActive &&
      !now.isBefore(scheduledAt.subtract(const Duration(minutes: 60)));

  /// The last place on the route — the destination, the final stop, or (on a
  /// round trip) back at the pickup.
  RidePlace get finalPlace =>
      destination ?? (stops.isNotEmpty ? stops.last.place : pickup);

  /// A copy carrying a newer server state, keeping the customer if the
  /// update didn't include one.
  Ride mergedWith(Ride update) => update.customer == null && customer != null
      ? update._withCustomer(customer!)
      : update;

  Ride _withCustomer(RideCustomer c) => Ride(
    id: id,
    kind: kind,
    status: status,
    rawStatus: rawStatus,
    approximate: approximate,
    scheduledAt: scheduledAt,
    endsAt: endsAt,
    farePaise: farePaise,
    fareEstimated: fareEstimated,
    pickup: pickup,
    destination: destination,
    stops: stops,
    hours: hours,
    estimatedMinutes: estimatedMinutes,
    car: car,
    customer: c,
    distanceM: distanceM,
    acceptedAt: acceptedAt,
    arrivedAt: arrivedAt,
    startedAt: startedAt,
    completedAt: completedAt,
    cancelledAt: cancelledAt,
    cancelledBy: cancelledBy,
    cancelReason: cancelReason,
    noShowAt: noShowAt,
    myRating: myRating,
    paymentStatus: paymentStatus,
    paidAt: paidAt,
    sharePaise: sharePaise,
    cancellationFeePaise: cancellationFeePaise,
    bookedFarePaise: bookedFarePaise,
    meter: meter,
  );

  /// Parses the backend's ride, or returns null for one this app version
  /// can't read — a skipped row beats a crashed list.
  static Ride? tryParse(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final id = json['id'];
    final scheduledAt = _time(json['scheduledAt']);
    final pickup = json['pickup'];
    if (id is! String ||
        scheduledAt == null ||
        pickup is! Map<String, dynamic>) {
      return null;
    }
    final dest = json['destination'];
    final car = json['car'];
    final customer = json['customer'];
    final status = json['status'];
    return Ride(
      id: id,
      kind: TripKind.fromWire(json['tripType']),
      status: RideStatus.fromWire(status),
      rawStatus: status is String ? status : null,
      approximate: json['approximate'] == true,
      scheduledAt: scheduledAt,
      endsAt:
          _time(json['endsAt']) ?? scheduledAt.add(const Duration(hours: 1)),
      farePaise: (json['farePaise'] as num?)?.toInt() ?? 0,
      fareEstimated: json['fareEstimated'] as bool? ?? false,
      pickup: RidePlace.fromJson(pickup),
      destination: dest is Map<String, dynamic>
          ? RidePlace.fromJson(dest)
          : null,
      stops: [
        for (final s in json['stops'] as List<dynamic>? ?? const [])
          if (s is Map<String, dynamic>) RideStop.fromJson(s),
      ],
      hours: (json['hours'] as num?)?.toInt(),
      estimatedMinutes: (json['estimatedMinutes'] as num?)?.toInt(),
      car: car is Map<String, dynamic> ? RideCar.fromJson(car) : null,
      customer: customer is Map<String, dynamic>
          ? RideCustomer.fromJson(customer)
          : null,
      distanceM: (json['distanceM'] as num?)?.toDouble(),
      acceptedAt: _time(json['acceptedAt']),
      arrivedAt: _time(json['arrivedAt']),
      startedAt: _time(json['startedAt']),
      completedAt: _time(json['completedAt']),
      cancelledAt: _time(json['cancelledAt']),
      cancelledBy: json['cancelledBy'] as String?,
      cancelReason: json['cancelReason'] as String?,
      noShowAt: _time(json['noShowAt']),
      myRating: RideRating.tryParse(json['myRating']),
      paymentStatus: RidePaymentStatus.fromWire(json['paymentStatus']),
      paidAt: _time(json['paidAt']),
      sharePaise: (json['sharePaise'] as num?)?.toInt(),
      cancellationFeePaise: (json['cancellationFeePaise'] as num?)?.toInt(),
      bookedFarePaise: (json['bookedFarePaise'] as num?)?.toInt(),
      meter: RideMeter.tryParse(json['meter']),
    );
  }
}

/// What the driver can do to a ride. Each maps to
/// `POST /driver/rides/{id}/{wireName}`.
enum RideAction {
  accept('accept'),
  decline('decline'),
  arrive('arrive'),
  start('start'),
  complete('complete'),
  release('release'),

  /// The customer never came to the pickup: closes the ride without the
  /// driver counting as the one who cancelled.
  noShow('no_show'),
  rate('rate');

  const RideAction(this.wireName);

  final String wireName;
}

/// Earnings over one window: the summed fares of rides completed in it, and
/// the driver's share of them.
class EarningsPeriod {
  const EarningsPeriod({this.farePaise = 0, this.rides = 0, this.netPaise});

  final int farePaise;
  final int rides;

  /// The driver's share of [farePaise]: what customers paid less Mātali's
  /// commission (for rides still unpaid, at today's rate). Null from older
  /// servers, which only send the gross.
  final int? netPaise;

  int get rupees => (farePaise / 100).round();

  /// [netPaise] in whole rupees, or null when the server didn't send it.
  int? get netRupees => switch (netPaise) {
    final net? => (net / 100).round(),
    null => null,
  };

  factory EarningsPeriod.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return const EarningsPeriod();
    return EarningsPeriod(
      farePaise: (json['farePaise'] as num?)?.toInt() ?? 0,
      rides: (json['rides'] as num?)?.toInt() ?? 0,
      netPaise: (json['netPaise'] as num?)?.toInt(),
    );
  }
}

/// The driver's own rating, as other drivers don't have one — customers
/// rate drivers, not the other way round.
class EarningsRating {
  const EarningsRating({required this.average, required this.count});

  final double average;
  final int count;

  /// Parses the earnings summary's `rating`, or null when the driver has
  /// no ratings yet (the backend omits the field entirely then).
  static EarningsRating? tryParse(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final average = json['average'];
    if (average is! num) return null;
    return EarningsRating(
      average: average.toDouble(),
      count: (json['count'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Where the driver's money stands: what customers still owe on their
/// completed rides, what Mātali owes them (paid by customers, less
/// commission, not yet transferred), and what has reached their bank.
class DriverPayments {
  const DriverPayments({
    this.awaitingCustomerPaise = 0,
    this.awaitingCustomerRides = 0,
    this.duePaise = 0,
    this.dueRides = 0,
    this.paidOutPaise = 0,
    this.lastPayoutAt,
  });

  final int awaitingCustomerPaise;
  final int awaitingCustomerRides;
  final int duePaise;
  final int dueRides;
  final int paidOutPaise;
  final DateTime? lastPayoutAt;

  factory DriverPayments.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return const DriverPayments();
    int n(String key) => (json[key] as num?)?.toInt() ?? 0;
    return DriverPayments(
      awaitingCustomerPaise: n('awaitingCustomerPaise'),
      awaitingCustomerRides: n('awaitingCustomerRides'),
      duePaise: n('duePaise'),
      dueRides: n('dueRides'),
      paidOutPaise: n('paidOutPaise'),
      lastPayoutAt: _time(json['lastPayoutAt']),
    );
  }
}

/// The earnings panel's summary, in IST calendar windows.
class Earnings {
  const Earnings({
    this.today = const EarningsPeriod(),
    this.week = const EarningsPeriod(),
    this.month = const EarningsPeriod(),
    this.total = const EarningsPeriod(),
    this.rating,
    this.payments = const DriverPayments(),
  });

  final EarningsPeriod today;
  final EarningsPeriod week;
  final EarningsPeriod month;
  final EarningsPeriod total;
  final EarningsRating? rating;
  final DriverPayments payments;

  factory Earnings.fromJson(Map<String, dynamic> json) => Earnings(
    today: EarningsPeriod.fromJson(json['today']),
    week: EarningsPeriod.fromJson(json['week']),
    month: EarningsPeriod.fromJson(json['month']),
    total: EarningsPeriod.fromJson(json['total']),
    rating: EarningsRating.tryParse(json['rating']),
    payments: DriverPayments.fromJson(json['payments']),
  );
}

DateTime? _time(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;
