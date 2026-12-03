import 'dart:math' show max;

import 'car_type.dart';

/// The rate card of a "pay as you go" hire: no hours are booked, the
/// customer pays for the minutes the trip takes.
///
/// A pure domain type (no Flutter imports). Amounts are whole rupees — this
/// tier's tariff, not floating money. A flat [minFare] covers the first
/// [includedMinutes]; every whole minute after that adds [perMinute]. The
/// late-night charge is not part of it: only the server works that out, once
/// the trip has ended.
class PayAsYouGoTariff {
  const PayAsYouGoTariff({
    required this.minFare,
    required this.includedMinutes,
    required this.perMinute,
  });

  /// The least a trip costs; covers the first [includedMinutes].
  final int minFare;

  /// How many minutes from the trip's start [minFare] pays for.
  final int includedMinutes;

  /// Added for each whole minute past [includedMinutes].
  final int perMinute;

  /// The fare, in rupees, of a trip that took [minutes] whole minutes,
  /// before any night charge. Never under [minFare], so callers needn't
  /// guard the lower bound.
  int fareFor(int minutes) =>
      minFare + perMinute * max(minutes - includedMinutes, 0);

  /// Standard cars — hatchback, sedan, SUV all share this rate.
  static const standard = PayAsYouGoTariff(
    minFare: 60,
    includedMinutes: 15,
    perMinute: 2,
  );

  /// Premium/executive cars cost more per minute; the minimum is the same.
  static const luxury = PayAsYouGoTariff(
    minFare: 60,
    includedMinutes: 15,
    perMinute: 3,
  );

  /// The tariff that applies to [carType]. Only luxury differs; every other
  /// class is priced at the [standard] rate.
  static PayAsYouGoTariff forCarType(CarType carType) =>
      carType == CarType.luxury ? luxury : standard;
}
