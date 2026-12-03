import 'package:flutter/material.dart';

import '../../../../l10n/l10n.dart';

/// The fare readout of a "pay as you go" booking, where the hourly
/// `FareSummary` sits otherwise: the switch's option and the per-minute rate
/// on the left, "From ₹60" on the right.
///
/// State-free per the reusable-widget guideline: it renders the rate it is
/// handed, in whole rupees; the parent owns the pricing.
class PayAsYouGoSummary extends StatelessWidget {
  const PayAsYouGoSummary({
    super.key,
    required this.minFare,
    required this.includedMinutes,
    required this.perMinute,
  });

  /// The least the trip costs, in whole rupees.
  final int minFare;

  /// How many minutes [minFare] covers.
  final int includedMinutes;

  /// The charge for each minute after those, in whole rupees.
  final int perMinute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;

    // A long amount (Hindi runs long) wraps rather than pushing the rate off
    // a narrow phone.
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.hireModePayAsYouGo,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  l10n.payAsYouGoPerMinuteAfter('₹$perMinute', includedMinutes),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.6),
            child: Text(
              l10n.payAsYouGoFrom('₹$minFare'),
              textAlign: TextAlign.end,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
