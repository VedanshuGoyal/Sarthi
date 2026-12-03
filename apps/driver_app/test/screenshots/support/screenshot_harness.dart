// The screenshot harness: pumps the real app on a phone-sized surface with
// real fonts and writes what it draws to PNG files.
//
// It is off unless SCREENSHOT_DIR is set (see `screenshots_test.dart` for the
// command), so an ordinary `flutter test` neither captures nor writes
// anything.
//
// What a capture is:
//  * the app exactly as `lib/main.dart` builds it — [SarthiDriverApp], with
//    its theme, localisation and update gate — over fake repositories;
//  * 412 × 915 logical pixels at 2.625 device pixels each, with a 32 px
//    status-bar inset;
//  * text in the app's bundled typeface (Anek Latin and Anek Devanagari, from
//    `sarthi_shared`), loaded from the app's own font manifest;
//  * plus two things the harness draws itself, which are not the app: the
//    status bar's clock and icons, and a grey block where the keyboard
//    would be ([Shot.showKeyboard]).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:driver_app/core/location_providers.dart';
import 'package:driver_app/core/services/push_service.dart';
import 'package:driver_app/features/account/account_providers.dart';
import 'package:driver_app/features/auth/data/driver_auth_repository.dart';
import 'package:driver_app/features/auth/data/driver_session_storage.dart';
import 'package:driver_app/features/auth/domain/driver_auth_session.dart';
import 'package:driver_app/features/auth/driver_auth_controller.dart';
import 'package:driver_app/features/auth/driver_auth_providers.dart';
import 'package:driver_app/features/documents/data/document_file_store.dart';
import 'package:driver_app/features/documents/data/driver_kyc_repository.dart';
import 'package:driver_app/features/documents/data/permission_grants.dart';
import 'package:driver_app/features/documents/document_providers.dart';
import 'package:driver_app/features/documents/domain/document_kind.dart';
import 'package:driver_app/features/documents/domain/driver_kyc.dart';
import 'package:driver_app/features/documents/view_model/document_registration_view_model.dart';
import 'package:driver_app/features/language/data/language_repository.dart';
import 'package:driver_app/features/language/domain/app_language.dart';
import 'package:driver_app/features/language/language_providers.dart';
import 'package:driver_app/features/notifications/notification_providers.dart';
import 'package:driver_app/features/rides/rides_providers.dart';
import 'package:driver_app/features/update/update_providers.dart';
import 'package:driver_app/l10n/l10n.dart';
import 'package:driver_app/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../documents/kyc_fakes.dart';
import '../../rides/fakes.dart';
import 'fixtures.dart';

/// Where the PNGs go. Unset: the harness is off.
final String? screenshotDir = Platform.environment['SCREENSHOT_DIR'];

/// English and Hindi, for the screens captured in both.
const List<String> enHi = ['en', 'hi'];

/// The phone the screens are drawn on.
const Size _screen = Size(412, 915);
const double _pixelRatio = 2.625;
const double _statusBar = 32;
const double _keyboard = 300;

/// Loads the fonts and prepares the output directory. Call once, first
/// thing in `main`, when [screenshotDir] is set.
void setUpScreenshots() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Directory(screenshotDir!).createSync(recursive: true);
    await _Fonts.load();
  });
  tearDownAll(_Report.write);
}

/// Registers the capture of one screen: [arrange] brings the app to the
/// state wanted, and what is on screen when it returns is written to
/// `<name>.png` — and, for `'hi'` in [locales], `<name>_hi.png`.
///
/// SCREENSHOT_LOCALES (e.g. `en,hi`) overrides [locales] for every screen.
void screenshot(
  String name,
  Future<void> Function(Shot s) arrange, {
  List<String> locales = const ['en'],
}) {
  final all = Platform.environment['SCREENSHOT_LOCALES'];
  for (final code in all == null ? locales : all.split(',')) {
    testWidgets('$name [$code]', (tester) async {
      final shot = Shot._(tester, name, Locale(code.trim()));
      shot._prepareDevice();
      // As a release build draws it: real shadows (tests draw them as
      // solid blocks), and no "debug" ribbon.
      debugDisableShadows = false;
      WidgetsApp.debugAllowBannerOverride = false;
      try {
        await arrange(shot);
        if (!shot._captured) await shot.capture();
      } finally {
        debugDisableShadows = true;
        WidgetsApp.debugAllowBannerOverride = true;
      }
    });
  }
}

/// One screen being captured: the fake backend behind the app, and the
/// gestures that bring it to the state wanted.
class Shot {
  Shot._(this.tester, this._name, this.locale);

  final WidgetTester tester;
  final String _name;

  /// The phone's language; the app follows it, as on a fresh install.
  final Locale locale;

  /// The app's strings in [locale], for finding widgets by their text.
  late final AppLocalizations l10n = lookupAppLocalizations(locale);

  /// The rides backend. Fill it before [launch].
  final FakeRidesRepository rides = FakeRidesRepository();

  /// Whether a driver is signed in; otherwise the app opens on the landing
  /// screen.
  bool signedIn = true;

  /// The saved session never comes back: the app stays on its first frame.
  bool sessionNeverLoads = false;

  /// What the backend holds for the driver's KYC. [KycStatus.verified]
  /// opens Home; anything else the Document View.
  DriverKyc kyc = kycRecord(status: KycStatus.verified);

  /// The backend can't be reached for the KYC record.
  bool kycUnreachable = false;

  /// The OS permissions granted on this phone.
  PermissionGrants grants = grantsFor(6);

  bool _captured = false;
  final ValueNotifier<bool> _keyboardUp = ValueNotifier(false);

  /// Sets [kyc] and [grants] to a driver with the first [stepsDone] KYC
  /// steps finished.
  void kycAt(
    int stepsDone, {
    KycStatus status = KycStatus.incomplete,
    String? reviewNote,
    DateTime? submittedAt,
    bool bankVerified = true,
  }) {
    kyc = kycRecord(
      stepsDone: stepsDone,
      status: status,
      reviewNote: reviewNote,
      submittedAt: submittedAt,
      bankVerified: bankVerified,
    );
    grants = grantsFor(stepsDone);
  }

  /// Starts the app, as a cold launch.
  Future<void> launch() async {
    await tester.pumpWidget(
      _Device(
        keyboardUp: _keyboardUp,
        child: ProviderScope(
          overrides: _overrides(),
          child: const SarthiDriverApp(),
        ),
      ),
    );
    await settle();
  }

  /// Pushes [screen] on the app's navigator, as the app does for a ride's
  /// details or a KYC step.
  Future<void> open(Widget screen) async {
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => screen)));
    await settle();
  }

  /// Reads a provider of the running app.
  T read<T>(ProviderListenable<T> provider) => ProviderScope.containerOf(
    tester.element(find.byType(SarthiDriverApp)),
  ).read(provider);

  /// Closes the update gate, as a backend that no longer serves this build
  /// does.
  Future<void> requireUpdate(String downloadUrl) async {
    read(updateGateProvider).require(downloadUrl);
    await settle();
  }

  Future<void> tap(Finder target) async {
    await tester.tap(target);
    await settle();
  }

  Future<void> type(Finder field, String text) async {
    await tester.enterText(field, text);
    await settle();
  }

  /// Drags the page up by [distance] logical pixels.
  Future<void> scroll(double distance) async {
    await tester.dragFrom(
      _screen.center(Offset.zero),
      // The first pixels of a drag are spent telling it from a tap.
      Offset(0, -(distance + kTouchSlop)),
    );
    await settle();
  }

  /// Raises the keyboard, which a focused field does on a phone.
  Future<void> showKeyboard() async {
    tester.view.viewInsets = const FakeViewPadding(
      bottom: _keyboard * _pixelRatio,
    );
    _keyboardUp.value = true;
    await settle();
  }

  /// Runs frames until nothing is animating — or for [limit], for a screen
  /// that never stops (a spinner).
  Future<void> settle({Duration limit = const Duration(seconds: 3)}) async {
    const frame = Duration(milliseconds: 50);
    await tester.pump();
    for (
      var elapsed = Duration.zero;
      tester.binding.hasScheduledFrame && elapsed < limit;
      elapsed += frame
    ) {
      await tester.pump(frame);
    }
  }

  /// Writes what is on screen to `<name>[_<locale>][_<part>].png`.
  Future<void> capture([String? part]) async {
    _captured = true;
    final file = [
      _name,
      if (locale.languageCode != 'en') locale.languageCode,
      ?part,
    ].join('_');

    final unloaded = _Fonts.unloadedIn(tester);
    if (unloaded.isNotEmpty) {
      fail(
        '$file: text is styled in fonts that are not loaded, so it would be '
        'drawn in the wrong typeface: ${unloaded.join(', ')}.',
      );
    }

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_Device.boundaryKey),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: _pixelRatio);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      File(
        '${screenshotDir!}/$file.png',
      ).writeAsBytesSync(bytes!.buffer.asUint8List());
    });

    // A layout that doesn't fit is something to see, not a reason to lose
    // the picture: note it and carry on. Anything else is a real failure.
    final error = tester.takeException();
    _Report.add(file, error);
    if (error != null && !'$error'.contains('overflowed')) {
      fail('$file: $error');
    }
  }

  void _prepareDevice() {
    tester.view.devicePixelRatio = _pixelRatio;
    tester.view.physicalSize = _screen * _pixelRatio;
    const inset = FakeViewPadding(top: _statusBar * _pixelRatio);
    tester.view.padding = inset;
    tester.view.viewPadding = inset;
    tester.platformDispatcher.localesTestValue = [
      Locale(locale.languageCode, 'IN'),
    ];
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    // The permissions step asks the OS itself.
    const permissions = MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      permissions,
      (call) async => grants.backgroundLocation ? 1 : 0,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(permissions, null));
  }

  List<Override> _overrides() {
    final session = signedIn
        ? const DriverAuthSession(token: 'token', driver: ravi)
        : null;
    return [
      httpClientProvider.overrideWithValue(MockClient(_backend)),
      driverSessionStorageProvider.overrideWithValue(
        _Sessions(session, pending: sessionNeverLoads),
      ),
      driverAuthRepositoryProvider.overrideWithValue(_Auth()),
      languageRepositoryProvider.overrideWithValue(_PhoneLanguage()),
      pushServiceProvider.overrideWithValue(PushService.off()),
      locationServiceProvider.overrideWithValue(FakeLocationService()),
      ridesRepositoryProvider.overrideWithValue(rides),
      kycStatusStoreProvider.overrideWithValue(
        MemoryKycStatusStore(ravi.id, kyc.status),
      ),
      kycCaptureStoreProvider.overrideWithValue(_NoCaptures()),
      // As the app wires it, less what needs a phone: files on disk, the
      // camera's lost photo, and the OS's own answer about permissions.
      documentRegistrationViewModelProvider.overrideWith(
        (ref) => DocumentRegistrationViewModel(
          repository: _Kyc(this),
          files: _NoCaptures(),
          statusStore: ref.watch(kycStatusStoreProvider),
          driverId: ref.watch(
            driverAuthControllerProvider.select(
              (s) => s.valueOrNull?.driver.id,
            ),
          ),
          permissionGrants: () async => grants,
        ),
      ),
    ];
  }

  /// The backend's public config, with a support number so a ride's Help
  /// row shows all three of its actions. Everything else is a 404: the
  /// repositories above answer for it.
  static Future<http.Response> _backend(http.Request request) async =>
      request.url.path == '/app/config'
      ? http.Response('{"supportPhone": "+910000000000"}', 200)
      : http.Response('{}', 404);
}

/// The phone around the app: the surface that is captured, with the status
/// bar and the keyboard the harness draws over it.
class _Device extends StatelessWidget {
  const _Device({required this.keyboardUp, required this.child});

  static const boundaryKey = ValueKey('screenshot');

  final ValueListenable<bool> keyboardUp;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xDD0B2239);
    return RepaintBoundary(
      key: boundaryKey,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          fit: StackFit.expand,
          children: [
            child,
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: _statusBar,
              child: IgnorePointer(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 22),
                  child: Row(
                    children: [
                      Text(
                        '9:41',
                        style: TextStyle(
                          fontFamily: 'Roboto',
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: ink,
                        ),
                      ),
                      Spacer(),
                      Icon(Icons.signal_cellular_alt, size: 16, color: ink),
                      SizedBox(width: 4),
                      Icon(Icons.wifi, size: 16, color: ink),
                      SizedBox(width: 4),
                      Icon(Icons.battery_full, size: 16, color: ink),
                    ],
                  ),
                ),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: keyboardUp,
              builder: (context, up, _) => up
                  ? const Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: _keyboard,
                      child: ColoredBox(
                        color: Color(0xFFD3D8DE),
                        child: Center(
                          child: Text(
                            'keyboard',
                            style: TextStyle(
                              fontFamily: 'Roboto',
                              fontSize: 14,
                              color: Color(0xFF6B7682),
                            ),
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Real fonts for the test engine, which otherwise draws every glyph as a
/// box.
///
/// Everything the app needs is bundled — the app typeface (Anek, from
/// `sarthi_shared`) and the icon fonts — and listed in its own
/// `FontManifest.json`, which `flutter test` builds but does not load.
abstract final class _Fonts {
  /// Every family registered, by the name text is styled with.
  static final Set<String> loaded = {};

  static Future<void> load() async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json'))
            as List<dynamic>;
    for (final entry in manifest.cast<Map<String, dynamic>>()) {
      final family = entry['family'] as String;
      final loader = FontLoader(family);
      for (final font
          in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
      loaded.add(family);
    }

    // Roboto, for the harness's own status bar: Material's default family,
    // which the test engine doesn't have. From the Flutter SDK's cache.
    final sdk = Platform.environment['FLUTTER_ROOT'];
    final roboto = FontLoader('Roboto');
    for (final name in const ['Roboto-Regular.ttf', 'Roboto-Medium.ttf']) {
      final file = File('$sdk/bin/cache/artifacts/material_fonts/$name');
      if (!file.existsSync()) fail('Font file not found: ${file.path}');
      roboto.addFont(
        Future.value(ByteData.sublistView(file.readAsBytesSync())),
      );
    }
    await roboto.load();
    loaded.add('Roboto');
  }

  /// The font families text on screen is styled in that aren't loaded.
  static Set<String> unloadedIn(WidgetTester tester) {
    final missing = <String>{};
    void check(InlineSpan? text) {
      if (text == null) return;
      if (text.style?.fontFamily == null) missing.add('(no font family)');
      text.visitChildren((span) {
        final family = span.style?.fontFamily;
        if (family != null && !loaded.contains(family)) missing.add(family);
        return true;
      });
    }

    for (final object in tester.allRenderObjects) {
      if (object is RenderParagraph) check(object.text);
      if (object is RenderEditable) check(object.text);
    }
    return missing;
  }
}

/// What was captured, and any layout that didn't fit, as `_report.txt`
/// beside the PNGs.
abstract final class _Report {
  static final List<String> _lines = [];

  static void add(String file, Object? error) {
    final problem = error == null
        ? ''
        : '  LAYOUT: ${'$error'.split('\n').first}';
    _lines.add('$file.png$problem');
  }

  static void write() {
    File(
      '${screenshotDir!}/_report.txt',
    ).writeAsStringSync('${_lines.join('\n')}\n');
  }
}

// --- Fakes the widget tests keep private to their own files -----------------

class _Sessions implements DriverSessionStorage {
  _Sessions(this._session, {required this.pending});

  final DriverAuthSession? _session;
  final bool pending;

  @override
  Future<DriverAuthSession?> read() =>
      pending ? Completer<DriverAuthSession?>().future : Future.value(_session);

  @override
  Future<void> write(DriverAuthSession session) async {}

  @override
  Future<void> clear() async {}
}

/// Sends a code to any number, and finds no account for it — so the flow
/// goes on to the name step.
class _Auth implements DriverAuthRepository {
  @override
  Future<void> requestOtp(String phoneE164) async {}

  @override
  Future<DriverOtpResult> verifyOtp({
    required String phoneE164,
    required String code,
  }) async =>
      const DriverOtpResult(registered: false, registrationTicket: 'ticket');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Kyc implements DriverKycRepository {
  _Kyc(this._shot);

  final Shot _shot;

  @override
  Future<DriverKyc> load() async => _shot.kycUnreachable
      ? throw KycException(L10n.current.errorNoConnection)
      : _shot.kyc;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// No captures on the device, and no disk I/O, which never finishes under
/// the widget tester's fake clock.
class _NoCaptures extends DocumentFileStore {
  @override
  Future<String?> pathFor(DocumentKind kind) async => null;

  @override
  Future<void> discard(DocumentKind kind) async {}

  @override
  Future<void> discardAll() async {}
}

/// No language picked in the app: it follows the phone's.
class _PhoneLanguage implements LanguageRepository {
  @override
  Future<AppLanguage> read() async => AppLanguage.system;

  @override
  Future<void> write(AppLanguage language) async {}
}
