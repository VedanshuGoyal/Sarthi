import 'package:checks/checks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sarthi_shared/sarthi_shared.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool reduceMotion = false,
}) => tester.pumpWidget(
  MaterialApp(
    builder: (context, app) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: app!,
    ),
    home: child,
  ),
);

void main() {
  group('MataliMark', () {
    testWidgets('is 7 : 8 at any height', (tester) async {
      await _pump(tester, const Center(child: MataliMark(height: 96)));
      check(tester.getSize(find.byType(MataliMark))).equals(const Size(84, 96));
    });

    testWidgets('is named for screen readers', (tester) async {
      await _pump(tester, const Center(child: MataliMark(height: 40)));
      expect(find.bySemanticsLabel('Mātali'), findsOneWidget);
    });
  });

  group('MataliWordmark', () {
    testWidgets('is 69 : 16 at any height', (tester) async {
      await _pump(tester, const Center(child: MataliWordmark(height: 32)));
      check(
        tester.getSize(find.byType(MataliWordmark)),
      ).equals(const Size(138, 32));
    });

    testWidgets('the driver lockup is named Mātali Saathi', (tester) async {
      await _pump(
        tester,
        const Center(child: MataliWordmark(height: 32, saathi: true)),
      );
      expect(find.bySemanticsLabel('Mātali Saathi'), findsOneWidget);
    });
  });

  testWidgets('MataliLockup stacks the mark over the wordmark', (tester) async {
    await _pump(tester, const Center(child: MataliLockup(markHeight: 60)));
    final mark = tester.getRect(find.byType(MataliMark));
    final word = tester.getRect(find.byType(MataliWordmark));
    check(mark.bottom).isLessThan(word.top);
    check(mark.center.dx).isCloseTo(word.center.dx, 0.01);
    expect(find.bySemanticsLabel('Mātali'), findsOneWidget);
  });

  group('MataliLaunch', () {
    const app = Center(child: Text('the app'));

    testWidgets('opens on the mark and unfolds into the name', (tester) async {
      await _pump(tester, const MataliLaunch(ready: false, child: app));
      MataliUnfold unfold() => tester.widget(find.byType(MataliUnfold));

      check(unfold().progress).equals(0);
      check(unfold().markHeight).equals(MataliLaunch.markHeight);
      await tester.pump(const Duration(milliseconds: 1500));
      check(unfold().progress).equals(1);
    });

    testWidgets('stays up until the app is ready, however long', (
      tester,
    ) async {
      await _pump(tester, const MataliLaunch(ready: false, child: app));
      await tester.pump(const Duration(seconds: 10));
      expect(find.byType(MataliUnfold), findsOneWidget);

      await _pump(tester, const MataliLaunch(ready: true, child: app));
      await tester.pumpAndSettle();
      expect(find.byType(MataliUnfold), findsNothing);
      expect(find.text('the app'), findsOneWidget);
    });

    testWidgets('shows for its minimum even when ready at once', (
      tester,
    ) async {
      await _pump(tester, const MataliLaunch(ready: true, child: app));
      await tester.pump(const Duration(milliseconds: 1000));
      expect(find.byType(MataliUnfold), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.byType(MataliUnfold), findsNothing);
    });

    testWidgets('the app underneath takes no taps while covered', (
      tester,
    ) async {
      var taps = 0;
      await _pump(
        tester,
        MataliLaunch(
          ready: false,
          child: Center(
            child: TextButton(onPressed: () => taps++, child: const Text('go')),
          ),
        ),
      );
      await tester.tap(find.text('go'), warnIfMissed: false);
      check(taps).equals(0);
    });

    testWidgets('the driver app unfolds its own lockup', (tester) async {
      await _pump(
        tester,
        const MataliLaunch(ready: false, saathi: true, child: app),
      );
      check(
        tester.widget<MataliUnfold>(find.byType(MataliUnfold)).saathi,
      ).isTrue();
      expect(find.bySemanticsLabel('Mātali Saathi'), findsOneWidget);
    });

    testWidgets('with reduce motion the name is simply shown', (tester) async {
      await _pump(
        tester,
        const MataliLaunch(ready: false, child: app),
        reduceMotion: true,
      );
      check(
        tester.widget<MataliUnfold>(find.byType(MataliUnfold)).progress,
      ).equals(1);
    });
  });

  group('MataliIntro', () {
    Widget intro({VoidCallback? onAction, Widget? film}) => MataliIntro(
      headline: 'Your car, our driver.',
      body: 'Book a driver for your own car.',
      actionLabel: 'Get started',
      onAction: onAction ?? () {},
      trailing: const Icon(Icons.translate_rounded),
      film: film ?? const ColoredBox(color: MataliBrand.navy),
    );

    testWidgets('shows the name, the line and one button', (tester) async {
      await _pump(tester, intro());
      expect(find.text('Your car, our driver.'), findsOneWidget);
      expect(find.text('Book a driver for your own car.'), findsOneWidget);
      expect(find.byType(MataliWordmark), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.byIcon(Icons.translate_rounded), findsOneWidget);
    });

    testWidgets('the button calls back', (tester) async {
      var taps = 0;
      await _pump(tester, intro(onAction: () => taps++));
      await tester.tap(find.text('Get started'));
      check(taps).equals(1);
    });

    testWidgets('the button sits at the foot, under the words', (tester) async {
      await _pump(tester, intro());
      final button = tester.getRect(find.byType(FilledButton));
      final screen = tester.getSize(find.byType(MataliIntro));
      check(button.bottom).isGreaterThan(screen.height - 40);
      check(
        tester.getRect(find.text('Your car, our driver.')).bottom,
      ).isLessThan(button.top);
    });

    testWidgets('a long headline on a short screen does not overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        MataliIntro(
          headline: 'आपकी कार, हमारा ड्राइवर। ' * 3,
          body: 'जब भी ज़रूरत हो, अपनी कार के लिए ड्राइवर बुक करें। ' * 3,
          actionLabel: 'शुरू करें',
          onAction: () {},
          film: const ColoredBox(color: MataliBrand.navy),
        ),
      );
      check(tester.takeException()).isNull();
    });

    testWidgets('with no video player, the film is its poster', (tester) async {
      // The test engine has no player: the film must fall back, not throw.
      await _pump(
        tester,
        const MataliIntro(
          headline: 'h',
          body: 'b',
          actionLabel: 'a',
          onAction: _nothing,
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      check(tester.takeException()).isNull();
      expect(find.byType(MataliIntroFilm), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });
  });

  group('type', () {
    testWidgets('every theme text style is the bundled family', (tester) async {
      final theme = SkylineTheme.light();
      final text = theme.textTheme;
      for (final style in [
        text.displaySmall,
        text.headlineMedium,
        text.headlineSmall,
        text.titleLarge,
        text.titleMedium,
        text.titleSmall,
        text.bodyLarge,
        text.bodyMedium,
        text.bodySmall,
        text.labelLarge,
        text.labelMedium,
        text.labelSmall,
      ]) {
        check(style!.fontFamily).equals('packages/sarthi_shared/Anek');
        check(
          style.fontFamilyFallback!,
        ).contains('packages/sarthi_shared/AnekDevanagari');
      }
    });

    test('token helpers, old and new, are the bundled family', () {
      const skyline = SkylineTokens.light;
      const deep = DeepSignalTokens.light;
      for (final style in [
        skyline.heading(28),
        skyline.title(16),
        skyline.body(),
        skyline.label(),
        skyline.figure(24),
        deep.display(40),
        deep.title(16),
        deep.body(),
        deep.mono(),
      ]) {
        check(style.fontFamily).equals('packages/sarthi_shared/Anek');
      }
    });

    test('cards are flat and the primary action does not glow', () {
      check(SkylineTokens.light.cardShadow).isEmpty();
      check(SkylineTokens.light.primaryGlow).isEmpty();
    });
  });
}

void _nothing() {}
