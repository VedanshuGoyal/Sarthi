import 'package:flutter/material.dart';

import '../../../../l10n/l10n.dart';
import '../../domain/hire_booking.dart';

/// The two-way switch of the Round Trip page's "How long?" section: hire the
/// driver "By the hour" or "Pay as you go". The same chips as the hours
/// picker's quick picks; they wrap onto two lines where both don't fit.
///
/// State-free per the reusable-widget guideline: it renders [mode] and
/// reports a tap through [onChanged]; the parent (view model) owns the value.
class HireModeSwitch extends StatelessWidget {
  const HireModeSwitch({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  final HireMode mode;
  final ValueChanged<HireMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final options = [
      (HireMode.byTheHour, l10n.hireModeByTheHour),
      (HireMode.payAsYouGo, l10n.hireModePayAsYouGo),
    ];
    return Wrap(
      spacing: 8,
      children: [
        for (final (value, label) in options)
          ChoiceChip(
            label: Text(label),
            selected: mode == value,
            onSelected: (_) => onChanged(value),
            showCheckmark: false,
          ),
      ],
    );
  }
}
