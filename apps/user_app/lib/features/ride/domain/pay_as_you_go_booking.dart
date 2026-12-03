import 'car.dart';
import 'pay_as_you_go_fare.dart';
import 'pickup_location.dart';

/// A fully specified "pay as you go" request, ready to be sent for
/// matchmaking: a driver for the customer's own car from [scheduledAt], with
/// no hours booked — the trip is charged for the minutes it takes.
///
/// The output of the booking-details step with its switch on "Pay as you
/// go": the confirmed [pickup], the start time, which saved [car] the driver
/// will drive, and the [tariff] the page showed for that car. The server
/// refuses the booking if that isn't its own rate.
class PayAsYouGoBooking {
  const PayAsYouGoBooking({
    required this.pickup,
    required this.scheduledAt,
    required this.car,
    required this.tariff,
  });

  final PickupLocation pickup;

  /// When the trip should start.
  final DateTime scheduledAt;

  /// The customer's saved car the driver is hired to drive.
  final Car car;

  /// The rate the customer was shown: the minimum fare, the minutes it
  /// covers, and the charge for each minute after.
  final PayAsYouGoTariff tariff;

  /// The `details` of a `payAsYouGo` booking request. Pickup, start and car
  /// go exactly as a Round Trip's do; money goes as whole paise.
  Map<String, dynamic> toJson() => {
    'pickup': pickup.toJson(),
    'scheduledAt': scheduledAt.toUtc().toIso8601String(),
    'car': car.toJson(),
    'minFarePaise': tariff.minFare * 100,
    'includedMinutes': tariff.includedMinutes,
    'perMinutePaise': tariff.perMinute * 100,
  };
}
