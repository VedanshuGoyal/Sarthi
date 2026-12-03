import 'package:flutter/material.dart';
import 'package:sarthi_shared/sarthi_shared.dart';

import '../../../../l10n/l10n.dart';
import '../../domain/my_booking.dart';
import 'ride_format.dart';

/// Asks whether to end [booking]'s trip now; resolves true when the
/// customer confirms, false when they keep going.
Future<bool> showEndTripDialog(BuildContext context, MyBooking booking) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) => EndTripDialog(booking: booking),
  );
  return confirmed ?? false;
}

/// "End trip now?": what ending now costs — by the hour for the time used,
/// each started hour counted as a full one, and past the booked time (after
/// [overtimeGrace]) the extra hours too — and a choice between ending and
/// keeping going. A pay-as-you-go trip books no hours, so it says its rate
/// instead (the minimum, then each minute after) and nothing about overtime.
/// Pops with true on confirm; the caller ends the trip.
class EndTripDialog extends StatelessWidget {
  const EndTripDialog({super.key, required this.booking});

  final MyBooking booking;

  @override
  Widget build(BuildContext context) {
    final t = SkylineTokens.of(context);
    final l10n = context.l10n;
    final meter = booking.meter;
    return AlertDialog(
      title: Text(l10n.endTripTitle),
      content: booking.isPayAsYouGo
          // Charged by the minute at the rate it was booked at.
          ? (meter == null
                ? null
                : Text(
                    l10n.endTripPayAsYouGo(
                      RideFormat.rupees(meter.minFarePaise),
                      meter.includedMinutes,
                      RideFormat.rupees(meter.perMinutePaise),
                    ),
                    style: t.body(color: t.ink),
                  ))
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.endTripByTheHour, style: t.body(color: t.ink)),
                const SizedBox(height: Skyline.s8),
                Text(
                  l10n.endTripOvertime(overtimeGrace.inMinutes),
                  style: t.body(),
                ),
              ],
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.endTripKeepGoing),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.endTripNow),
        ),
      ],
    );
  }
}
