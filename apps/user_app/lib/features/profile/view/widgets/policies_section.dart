import 'package:flutter/material.dart';

import 'package:sarthi_shared/sarthi_shared.dart';
import '../../../../core/config/app_build.dart';
import '../../../../core/config/legal.dart';
import '../../../../l10n/l10n.dart';

/// The Account tab's policies: Terms, Privacy, Refunds and cancellation and
/// Contact us, each opening its matali.in page, then who runs Mātali (MOJUD,
/// the business PhonePe knows) and this build's version.
///
/// Renders only; a tap goes through [openLink], which tests replace.
class PoliciesSection extends StatelessWidget {
  const PoliciesSection({
    super.key,
    this.openLink = openLegalLink,
    this.version = AppBuild.version,
    this.buildNumber = AppBuild.number,
  });

  /// How a policy page is opened.
  final LinkOpener openLink;

  /// The version name; the version line hides when it's empty (debug runs).
  final String version;

  /// The build number shown beside [version].
  final int buildNumber;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = SkylineTokens.of(context);
    final l10n = context.l10n;
    final chevron = Icon(Icons.chevron_right_rounded, color: t.inkMuted);
    final rows = [
      (Icons.description_outlined, l10n.policiesTerms, Legal.termsUrl),
      (Icons.privacy_tip_outlined, l10n.policiesPrivacy, Legal.privacyUrl),
      (Icons.currency_rupee_rounded, l10n.policiesRefunds, Legal.refundsUrl),
      (Icons.mail_outline_rounded, l10n.policiesContact, Legal.contactUrl),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SkylineCard(
          padding: const EdgeInsets.all(Skyline.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  l10n.policiesTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              for (final (icon, label, url) in rows)
                SkylineRow(
                  icon: icon,
                  title: label,
                  trailing: chevron,
                  onTap: () => openLink(url),
                ),
            ],
          ),
        ),
        const SizedBox(height: Skyline.s12),
        Text(
          l10n.policiesRunBy,
          textAlign: TextAlign.center,
          style: t.label(size: 12),
        ),
        if (version.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            l10n.policiesVersion(version, buildNumber),
            textAlign: TextAlign.center,
            style: t.label(size: 12),
          ),
        ],
      ],
    );
  }
}
