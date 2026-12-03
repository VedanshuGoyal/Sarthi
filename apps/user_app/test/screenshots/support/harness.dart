// The screenshot harness: pumps a screen on a phone-sized surface inside
// the app's real MaterialApp (theme, localizations, L10nBinding, UpdateGate
// — as lib/main.dart builds it), draws it with real fonts and writes a PNG.
//
// See screenshots_test.dart for how to run it and how to add a screen.

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sarthi_shared/sarthi_shared.dart';
import 'package:user_app/core/services/push_service.dart';
import 'package:user_app/features/auth/auth_controller.dart';
import 'package:user_app/features/auth/data/session_storage.dart';
import 'package:user_app/features/auth/domain/auth_session.dart';
import 'package:user_app/features/language/data/language_repository.dart';
import 'package:user_app/features/language/domain/app_language.dart';
import 'package:user_app/features/language/language_providers.dart';
import 'package:user_app/features/notifications/notification_providers.dart';
import 'package:user_app/features/ride/view/widgets/vast_quiet/vast_quiet_theme.dart'
    show RideSurfaces;
import 'package:user_app/features/update/data/app_config_repository.dart';
import 'package:user_app/features/update/update_providers.dart';
import 'package:user_app/features/update/view/update_gate.dart';
import 'package:user_app/features/update/view_model/update_gate_view_model.dart';
import 'package:user_app/l10n/l10n.dart';

import 'fonts.dart';

/// Where the PNGs go. Unset — the ordinary `flutter test` run — and the
/// harness registers no test at all.
final String? screenshotDir = _env('SCREENSHOT_DIR');

/// The phone every screen is drawn on: 412 × 915 logical pixels at 2.625,
/// a 1080 × 2400 panel. SCREENSHOT_DPR overrides the ratio (2.0 halves the
/// file sizes).
const Size shotSize = Size(412, 915);
final double shotPixelRatio =
    double.tryParse(_env('SCREENSHOT_DPR') ?? '') ?? 2.625;

/// The status bar and the gesture bar an edge-to-edge Android window is
/// inset by, in logical pixels. Nothing is drawn in them here; they are
/// there so `SafeArea`s lay out as on a phone.
const double _statusBar = 24;
const double _gestureBar = 24;

/// How many viewports of a long screen are captured (`name`, `name__2`…).
const int _maxPages = 4;

String? _env(String name) {
  final value = Platform.environment[name];
  return value == null || value.isEmpty ? null : value;
}

/// Registers [body]'s [shot]s — or nothing, when SCREENSHOT_DIR is unset.
void screenshots(void Function() body) {
  final dir = screenshotDir;
  if (dir == null) return;

  setUpAll(() async {
    await loadScreenshotFonts();
    Directory(dir).createSync(recursive: true);
    final issues = File('$dir/_issues.txt');
    if (issues.existsSync()) issues.deleteSync();
  });
  tearDown(L10n.reset);

  body();
}

/// One screenshot: pumps [screen] and writes `SCREENSHOT_DIR/<name>.png`.
///
///  * [locale] — `'en'` or `'hi'`.
///  * [screen] — the screen, or a `ProviderScope` around it (what the
///    `previews.dart` builders and the fixtures return). The scope's
///    overrides are moved up to the app's own scope, on top of
///    [_quietOverrides]: left nested, they would be hidden from the view
///    models that depend on them.
///  * [pushed] — show [screen] as a route pushed over an empty home, so its
///    app bar has the back arrow it has in the app. Off for root screens.
///  * [act] — taps and typing after the first settle (open a sheet, pick a
///    tab); the capture is taken once it has settled again.
///  * [pages] — a screen longer than the phone is captured one viewport at
///    a time, up to this many (`<name>__2.png`, …). 1 captures the top only.
///
/// A layout or build error (an overflow, say) does not fail the shot: it is
/// what the screen looks like. It is drawn as Flutter draws it and listed
/// in `SCREENSHOT_DIR/_issues.txt`.
void shot(
  String name,
  Widget Function() screen, {
  String locale = 'en',
  bool pushed = false,
  Future<void> Function(WidgetTester tester)? act,
  int pages = _maxPages,
}) {
  testWidgets(name, (tester) async {
    tester.view
      ..physicalSize = shotSize * shotPixelRatio
      ..devicePixelRatio = shotPixelRatio
      ..padding = FakeViewPadding(
        top: _statusBar * shotPixelRatio,
        bottom: _gestureBar * shotPixelRatio,
      )
      ..viewPadding = FakeViewPadding(
        top: _statusBar * shotPixelRatio,
        bottom: _gestureBar * shotPixelRatio,
      );
    addTearDown(tester.view.reset);

    final issues = <String>[];
    final reportError = FlutterError.onError;
    FlutterError.onError = (details) =>
        issues.add(details.exceptionAsString().trim().split('\n').first);
    // Tests draw shadows as solid outlines unless told otherwise.
    debugDisableShadows = false;
    try {
      var home = screen();
      var overrides = const <Override>[];
      if (home is ProviderScope) {
        overrides = home.overrides;
        home = home.child;
      }
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        _App(
          language: locale == 'hi' ? AppLanguage.hindi : AppLanguage.english,
          overrides: overrides,
          navigatorKey: navigator,
          home: pushed ? const Scaffold() : home,
        ),
      );
      await settle(tester);
      if (pushed) {
        final route = home;
        navigator.currentState!.push(
          MaterialPageRoute<void>(builder: (_) => route),
        );
        await settle(tester);
      }
      if (act != null) {
        await act(tester);
        await settle(tester);
      }

      await _capture(tester, name);
      for (var page = 2; page <= pages; page++) {
        final position = _scrollable(tester)?.position;
        if (position == null || position.pixels >= position.maxScrollExtent) {
          break;
        }
        position.jumpTo(
          math.min(
            position.pixels + position.viewportDimension * 0.85,
            position.maxScrollExtent,
          ),
        );
        await settle(tester);
        await _capture(tester, '${name}__$page');
      }

      // Take the app down here, so view models stop their polling timers.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    } finally {
      debugDisableShadows = true;
      FlutterError.onError = reportError;
    }

    if (issues.isNotEmpty) {
      final lines = {for (final issue in issues) '$name: $issue'}.join('\n');
      File(
        '${screenshotDir!}/_issues.txt',
      ).writeAsStringSync('$lines\n', mode: FileMode.append);
    }
  });
}

/// Pumps until nothing is animating, or for four seconds of test time —
/// whichever comes first, so a screen with a spinner settles too. Then
/// gives real asynchronous work (image decoding) a moment and pumps again.
Future<void> settle(WidgetTester tester) async {
  Future<void> frames() async {
    await tester.pump();
    for (var i = 0; i < 40 && tester.binding.hasScheduledFrame; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  await frames();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  await frames();
}

/// Taps [finder] (scrolling it into view first) and settles.
Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.first);
  await tester.pump();
  await tester.tap(finder.first, warnIfMissed: false);
  await settle(tester);
}

/// The vertical scrollable of the topmost route that has somewhere to
/// scroll to, if any.
ScrollableState? _scrollable(WidgetTester tester) {
  ScrollableState? found;
  for (final state in tester.stateList<ScrollableState>(
    find.byType(Scrollable),
  )) {
    final position = state.position;
    if (position.axis == Axis.vertical &&
        position.hasContentDimensions &&
        position.maxScrollExtent > 8) {
      found = state;
    }
  }
  return found;
}

final _frame = GlobalKey();

Future<void> _capture(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_frame),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: shotPixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File(
      '${screenshotDir!}/$name.png',
    ).writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// The app as `MataliUserApp` in lib/main.dart builds it, around [home].
class _App extends StatelessWidget {
  const _App({
    required this.language,
    required this.overrides,
    required this.navigatorKey,
    required this.home,
  });

  final AppLanguage language;
  final List<Override> overrides;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget home;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [..._quietOverrides(language), ...overrides],
      child: RepaintBoundary(
        key: _frame,
        child: Consumer(
          builder: (context, ref, _) => MaterialApp(
            navigatorKey: navigatorKey,
            // A release build has no banner.
            debugShowCheckedModeBanner: false,
            onGenerateTitle: (context) => context.l10n.appTitle,
            theme: SkylineTheme.light(
              extensions: [RideSurfaces(wash: SkylineTokens.light.primarySoft)],
            ),
            themeMode: ThemeMode.light,
            locale: ref.watch(
              languageViewModelProvider.select((vm) => vm.locale),
            ),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) =>
                L10nBinding(child: UpdateGate(child: child!)),
            home: home,
          ),
        ),
      ),
    );
  }
}

/// What keeps every shot off the network and the phone's plugins: no
/// backend, no saved session, push off, the update gate open, and the saved
/// language set to [language].
List<Override> _quietOverrides(AppLanguage language) => [
  httpClientProvider.overrideWithValue(
    MockClient((_) async => http.Response('', 404)),
  ),
  sessionStorageProvider.overrideWithValue(const NoSession()),
  languageRepositoryProvider.overrideWithValue(_SavedLanguage(language)),
  pushServiceProvider.overrideWithValue(PushService.off()),
  updateGateProvider.overrideWith(
    (ref) => UpdateGateViewModel(
      repository: AppConfigRepository(
        client: MockClient((_) async => http.Response('', 404)),
        baseUrl: 'http://api',
      ),
    ),
  ),
];

/// A phone with nobody signed in.
class NoSession implements SessionStorage {
  const NoSession();

  @override
  Future<AuthSession?> read() async => null;
  @override
  Future<void> write(AuthSession session) async {}
  @override
  Future<void> clear() async {}
}

class _SavedLanguage implements LanguageRepository {
  _SavedLanguage(this._language);

  final AppLanguage _language;

  @override
  Future<AppLanguage> read() async => _language;
  @override
  Future<void> write(AppLanguage language) async {}
}
