import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mcp_toolkit/mcp_toolkit.dart';
import 'package:sarthi_shared/sarthi_shared.dart';

import 'core/config/api_config.dart';
import 'core/services/crash_reporting.dart';
import 'core/location_providers.dart';
import 'features/auth/driver_auth_controller.dart';
import 'features/auth/domain/driver.dart';
import 'features/documents/document_providers.dart';
import 'features/documents/view/document_view_screen.dart';
import 'features/home/view/driver_home_shell.dart';
import 'features/home/view/start_driving_screen.dart';
import 'features/language/language_providers.dart';
import 'features/update/view/update_gate.dart';
import 'l10n/l10n.dart';

/// Entry point for the Sarthi driver app.
///
/// The app is bootstrapped through [MCPToolkitBinding] so the flutter-mcp-toolkit
/// server can inspect and drive it during development. This binding is a no-op in
/// release builds. [ProviderScope] is the Riverpod root for app-wide state. The
/// driver app shares the customer app's light-only Skyline look — same
/// [SkylineTheme] from `sarthi_shared` — so both feel like one product.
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
      runApp(const ProviderScope(child: SarthiDriverApp()));
    },
    // Uncaught async errors land in the binding's guarded zone, not in
    // PlatformDispatcher.onError: report them, and keep the MCP error log.
    onZoneError: (error, stack) {
      crashReporting.recordZoneError(error, stack);
      MCPToolkitBinding.instance.handleZoneError(error, stack);
    },
  );
}

class SarthiDriverApp extends ConsumerWidget {
  const SarthiDriverApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The opening screen stays up until the saved session is read — and, for
    // a signed-in driver, until the backend's KYC status is back — so the
    // first thing shown after it is the right screen, not a spinner.
    final session = ref.watch(driverAuthControllerProvider);
    final restoring =
        session.valueOrNull != null &&
        ref.watch(
          documentRegistrationViewModelProvider.select((vm) => vm.isRestoring),
        );
    final ready = !session.isLoading && !restoring;
    return MaterialApp(
      onGenerateTitle: (context) => context.l10n.appTitle,
      theme: SkylineTheme.light(),
      // English or Hindi: the driver's pick, else the phone's language.
      locale: ref.watch(languageViewModelProvider.select((vm) => vm.locale)),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // Above the navigator, so a build the backend no longer serves is
      // stopped whichever screen is open.
      builder: (context, child) => L10nBinding(
        child: UpdateGate(
          child: MataliLaunch(ready: ready, saathi: true, child: child!),
        ),
      ),
      home: const _AppRoot(),
    );
  }
}

/// Routes between onboarding and the driver home based on the persistent
/// session in [driverAuthControllerProvider]. On launch that provider hydrates
/// from secure storage (hence the brief loading state), so a returning driver
/// with a saved token lands straight on Home without re-registering.
class _AppRoot extends ConsumerWidget {
  const _AppRoot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Fired as soon as the app starts, before auth/onboarding renders. It
    // runs alongside session hydration below rather than gating it — a
    // driver who denies the OS prompt still reaches onboarding/Home and is
    // asked again (or pointed to Settings) once they try to go online.
    ref.watch(locationPermissionProvider);

    final session = ref.watch(driverAuthControllerProvider);
    return session.when(
      // Under the launch screen, which is the same navy.
      loading: () => const ColoredBox(color: MataliBrand.navy),
      // A storage read failure just means "not logged in" — start onboarding.
      error: (_, _) => const StartDrivingScreen(),
      data: (session) => session == null
          ? const StartDrivingScreen()
          : _SignedInRoot(driver: session.driver),
    );
  }
}

/// Once signed in, a driver must clear the Document View's six KYC steps
/// before reaching Home — mirrors real driver apps gating "Go Online" behind
/// verification.
///
/// The gate reads the backend's KYC status, not local progress, so it survives
/// a reinstall and can't be bypassed from the device. It opens only at
/// [KycStatus.verified] — the backend's checks passed, or a reviewer cleared
/// the driver — which is also the only status the server sends rides to.
/// Until the backend answers, the status it last gave stands in, so a
/// verified driver who launches the app offline still reaches their rides.
class _SignedInRoot extends ConsumerWidget {
  const _SignedInRoot({required this.driver});

  final Driver driver;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (restoring, verified) = ref.watch(
      documentRegistrationViewModelProvider.select(
        (vm) => (vm.isRestoring, vm.isVerified),
      ),
    );
    if (restoring) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return verified
        ? DriverHomeShell(driver: driver)
        : const DocumentViewScreen();
  }
}
