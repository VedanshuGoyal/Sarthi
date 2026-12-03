import 'package:flutter/material.dart';
import 'package:sarthi_shared/sarthi_shared.dart';

import '../../../../l10n/l10n.dart';
import '../../domain/my_booking.dart';
import '../../ride_labels.dart';
import 'ride_format.dart';

/// The receipt of a paid ride: the fare (with its base and night parts when
/// the server sent them), how it was paid, the reference to quote if it's
/// ever disputed, and when. A ride cancelled at the pickup reads as its
/// cancellation fee, and a trip charged for the time actually used (ended
/// early, or run past its booked time) as that charge beside the booked
/// fare. A pay-as-you-go trip lists what its minutes came to under the
/// fare: the first minutes, the extra time, and the night charge if any.
///
/// A payment that also paid the customer's other bookings (what they owed
/// on earlier rides) says so under the heading — "Paid ₹690 together with
/// 1 other ride." — and lists those bookings after this one's fare, then
/// the total paid.
///
/// Renders [booking] only; rows the server didn't send are left out, so a
/// receipt from an older server is just the fare and the time.
class ReceiptCard extends StatelessWidget {
  const ReceiptCard({super.key, required this.booking});

  final MyBooking booking;

  @override
  Widget build(BuildContext context) {
    final t = SkylineTokens.of(context);
    final l10n = context.l10n;
    final b = booking;
    final payment = b.payment;
    // The parts only explain the fare they add up to — not a cancellation
    // fee, nor the booked fare of a trip charged for the time used.
    final breakdown = switch (b.fareBreakdown) {
      final parts?
          when !b.hasCancellationFee &&
              parts.basePaise + parts.nightPaise == b.farePaise =>
        parts,
      _ => null,
    };
    final paidAt = payment?.paidAt ?? b.paidAt;
    final together = RideFormat.paidTogether(b);
    final mono = t.body(size: 12.5).copyWith(fontFamily: 'monospace');
    // (label, value, style); null style is the regular value style.
    final rows = <(String, String, TextStyle?)>[
      if (b.hasCancellationFee)
        (
          l10n.rideCancellationFee,
          RideFormat.rupees(b.cancellationFeePaise),
          t.title(16),
        )
      else ...[
        (
          b.chargedByTime ? l10n.receiptFareForTimeUsed : l10n.rideFare,
          '₹${b.fareRupees}',
          t.title(16),
        ),
        if (b.bookedFarePaise case final booked? when b.chargedByTime)
          (l10n.rideBookedFare, RideFormat.rupees(booked), null),
      ],
      if (breakdown != null) ...[
        (l10n.receiptBaseFare, '₹${breakdown.baseRupees}', null),
        if (breakdown.nightPaise > 0)
          (l10n.receiptNightSurcharge, '₹${breakdown.nightRupees}', null),
      ],
      // A pay-as-you-go trip's fare, line by line.
      for (final (label, amount) in RideFormat.meterLines(b))
        (label, amount, null),
      if (together != null && payment != null) ...[
        for (final line in b.paidTogetherWith)
          (line.labelIn(l10n), RideFormat.rupees(line.amountPaise), null),
        (
          l10n.receiptTotalPaid,
          RideFormat.rupees(payment.paidPaise),
          t.title(16),
        ),
      ],
      (
        l10n.receiptPaidVia,
        payment?.modeLabelIn(l10n) ?? l10n.paymentModeUpi,
        null,
      ),
      if (payment?.reference case final reference?)
        (l10n.receiptReference, reference, mono),
      if (payment?.merchantOrderId case final order?)
        (l10n.receiptOrder, order, mono),
      if (paidAt != null)
        (l10n.receiptPaidAt, RideFormat.when(context, paidAt), null),
    ];
    return SkylineSection(
      title: l10n.receiptTitle,
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.check_circle_rounded, color: t.success, size: 20),
              const SizedBox(width: Skyline.s8),
              Expanded(
                child: Text(
                  l10n.receiptPaidThanks,
                  style: t.title(14, color: t.success),
                ),
              ),
            ],
          ),
          if (together != null) ...[
            const SizedBox(height: Skyline.s4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(together, style: t.body(size: 13)),
            ),
          ],
          for (final (label, value, style) in rows) ...[
            const SizedBox(height: Skyline.s8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(label, style: t.body(size: 13.5))),
                const SizedBox(width: Skyline.s12),
                Flexible(
                  flex: 2,
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: style ?? t.title(13.5),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
