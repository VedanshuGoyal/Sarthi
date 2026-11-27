import 'package:checks/checks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:user_app/core/config/legal.dart';
import 'package:user_app/features/profile/view/widgets/policies_section.dart';
import 'package:user_app/l10n/l10n.dart';

Future<void> _pump(
  WidgetTester tester, {
  LinkOpener? openLink,
  String version = '',
  int buildNumber = 0,
}) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ListView(
          children: [
            PoliciesSection(
              openLink: openLink ?? (_) async => true,
              version: version,
              buildNumber: buildNumber,
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('lists the four policies and the business name', (tester) async {
    await _pump(tester);

    check(find.text('Policies').evaluate()).isNotEmpty();
    check(find.text('Terms of service').evaluate()).isNotEmpty();
    check(find.text('Privacy policy').evaluate()).isNotEmpty();
    check(find.text('Refunds and cancellation').evaluate()).isNotEmpty();
    check(find.text('Contact us').evaluate()).isNotEmpty();
    check(find.text('Mātali is run by MOJUD').evaluate()).isNotEmpty();
  });

  testWidgets('each row opens its matali.in page', (tester) async {
    final opened = <Uri>[];
    await _pump(
      tester,
      openLink: (url) async {
        opened.add(url);
        return true;
      },
    );

    for (final label in const [
      'Terms of service',
      'Privacy policy',
      'Refunds and cancellation',
      'Contact us',
    ]) {
      await tester.tap(find.text(label));
      await tester.pump();
    }

    check(opened.map((u) => u.toString()).toList()).deepEquals([
      'https://matali.in/terms',
      'https://matali.in/privacy',
      'https://matali.in/refunds',
      'https://matali.in/contact',
    ]);
  });

  testWidgets(
    'shows the version when the build has one, and hides it otherwise',
    (tester) async {
      await _pump(tester, version: '1.7.1', buildNumber: 11);
      check(find.text('Version 1.7.1 (11)').evaluate()).isNotEmpty();

      await _pump(tester);
      check(find.textContaining('Version').evaluate()).isEmpty();
    },
  );
}
