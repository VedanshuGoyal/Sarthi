import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mcp_toolkit/mcp_toolkit.dart';
import 'package:sarthi_shared/sarthi_shared.dart';

import 'core/config/api_config.dart';
import 'core/services/crash_reporting.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/view/registration_screen.dart';
import 'features/home/view/user_home_shell.dart';
import 'features/language/language_providers.dart';
import 'features/language/view/language_switch.dart';
import 'features/ride/view/widgets/vast_quiet/vast_quiet_theme.dart'
    show RideSurfaces;
import 'features/update/view/update_gate.dart';
import 'l10n/l10n.dart';

/// Entry point for the Mātali customer app.
///
/// The app is bootstrapped through [MCPToolkitBinding] so the flutter-mcp-toolkit
/// server can inspect and drive it during development. This binding is a no-op in
/// release builds. [ProviderScope] is the Riverpod root for app-wide state.
///
/// [CrashReporting] sends uncaught errors to Firebase Crashlytics in release
/// builds only, and stays off when Firebase isn't configured.
Future<void> main() async {
  // A release build without a server address stops here, not at loopback.
  ApiConfig.ensureConfigured();
  SarthiType.registerLicence();
  final crashReporting = CrashReporting();
  await MCPToolkitBinding.instance.bootstrapFlutter(
    runApp: () async {
      // Before the first frame, so an error while building it is reported.
      await crashReporting.start();
      runApp(const ProviderScope(child: MataliUserApp()));
    },
    // Uncaught async errors land in the binding's guarded zone, not in
    // PlatformDispatcher.onError: report them, and keep the MCP error log.
    onZoneError: (error, stack) {
      crashReporting.recordZoneError(error, stack);
      MCPToolkitBinding.instance.handleZoneError(error, stack);
    },
  );
}

class MataliUserApp extends ConsumerWidget {
  const MataliUserApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The saved session is read on launch; the opening screen stays up until
    // it is, and until the name has been seen.
    final ready = ref.watch(
      authControllerProvider.select((session) => !session.isLoading),
    );
    // The Skyline design language (Deep Signal's blues, heavy type on flat
    // surfaces), light only — the app does not follow the OS dark setting or
    // offer a theme switch.
    return MaterialApp(
      onGenerateTitle: (context) => context.l10n.appTitle,
      theme: SkylineTheme.light(
        extensions: [RideSurfaces(wash: SkylineTokens.light.primarySoft)],
      ),
      themeMode: ThemeMode.light,
      // English or Hindi: the customer's pick, else the phone's language.
      locale: ref.watch(languageViewModelProvider.select((vm) => vm.locale)),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // Above the navigator, so a build the backend no longer serves is
      // stopped whichever screen is open.
      builder: (context, child) => L10nBinding(
        child: UpdateGate(
          child: MataliLaunch(ready: ready, child: child!),
        ),
      ),
      home: const _AppRoot(),
    );
  }
}

/// Routes between the signed-out intro and the home experience based on the
/// persistent session in [authControllerProvider]. On launch that provider
/// hydrates from secure storage — [MataliLaunch] covers that moment — so a
/// returning user with a saved token lands straight on Home without
/// re-authenticating.
class _AppRoot extends ConsumerWidget {
  const _AppRoot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authControllerProvider);
    return session.when(
      // Under the launch screen, which is the same navy.
      loading: () => const ColoredBox(color: MataliBrand.navy),
      // A storage read failure just means "not logged in" — start at the intro.
      error: (_, __) => const _Welcome(),
      data: (session) => session != null
          ? UserHomeShell(user: session.user)
          : const _Welcome(),
    );
  }
}

/// The signed-out intro: the film, the name, one line, and the way in.
class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return MataliIntro(
      headline: l10n.authBrandTagline,
      body: l10n.authBrandBody,
      actionLabel: l10n.introGetStarted,
      // English or Hindi before sign-in, whatever the phone is set to.
      trailing: const LanguageMenuButton(),
      onAction: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const RegistrationScreen()),
      ),
    );
  }
}
