import 'package:flutter/material.dart';
import 'package:sarthi_shared/sarthi_shared.dart';

import '../../../l10n/l10n.dart';
import '../../auth/view/registration_screen.dart';
import '../../language/view/language_switch.dart';

/// The driver app's landing screen — shown to every signed-out driver: the
/// intro film, the Mātali Saathi name, one line, and a single button that
/// pushes [RegistrationScreen] (phone → OTP → name).
class StartDrivingScreen extends StatelessWidget {
  const StartDrivingScreen({super.key});

  void _startDriving(BuildContext context) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const RegistrationScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return MataliIntro(
      saathi: true,
      headline: l10n.introHeadline,
      body: l10n.startTagline,
      actionLabel: l10n.startDriving,
      // English or Hindi before sign-up, whatever the phone is set to.
      trailing: const LanguageMenuButton(),
      onAction: () => _startDriving(context),
    );
  }
}
