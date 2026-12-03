// Real fonts for the screenshot harness.
//
// The test engine draws every glyph as a box until fonts are loaded by hand.
// Everything the app needs is bundled — the app typeface (Anek, from
// `sarthi_shared`) and the icon fonts — and listed in its own
// `FontManifest.json`, which `flutter test` builds but does not load.

import 'dart:convert';

import 'package:flutter/services.dart';

/// Loads every font the app bundles, under the family names its text styles
/// carry (`packages/sarthi_shared/Anek`, `MaterialIcons`, …).
///
/// Call it from `setUpAll`: font loading needs the real event loop, which a
/// `testWidgets` body does not run.
Future<void> loadScreenshotFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json'))
          as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(entry['family'] as String);
    for (final font in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}
