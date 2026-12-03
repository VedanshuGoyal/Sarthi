import 'pay_as_you_go_booking.dart';
import 'round_trip_booking.dart';

/// How a driver hired from the Round Trip page is charged.
enum HireMode {
  /// A set number of hours, booked and priced up front.
  byTheHour,

  /// No hours booked: a minimum fare, then by the minute.
  payAsYouGo,
}

/// What the Round Trip page hands back once the customer confirms: the
/// booking for whichever [HireMode] its switch was on.
///
/// Sealed, so the caller's `switch` must send each kind to its own request —
/// a new kind can't be dropped on the floor.
sealed class HireBooking {
  const HireBooking();

  /// The mode the booking was made in.
  HireMode get mode;
}

/// A driver hired by the hour: a Round Trip booking.
final class HourlyHire extends HireBooking {
  const HourlyHire(this.booking);

  final RoundTripBooking booking;

  @override
  HireMode get mode => HireMode.byTheHour;
}

/// A driver hired with no hours booked, charged by the minute.
final class PayAsYouGoHire extends HireBooking {
  const PayAsYouGoHire(this.booking);

  final PayAsYouGoBooking booking;

  @override
  HireMode get mode => HireMode.payAsYouGo;
}
