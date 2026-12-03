import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The one typeface both apps are set in: **Anek** — Anek Latin for English,
/// Anek Devanagari for Hindi — bundled in this package (`fonts/README.md`).
///
/// Every text style in the design system is built here, so no screen can drift
/// onto another family and nothing is fetched at run time.
abstract final class SarthiType {
  static const String family = 'Anek';

  /// Hindi falls through to the family's own Devanagari.
  static const List<String> fallback = ['AnekDevanagari'];

  static const String package = 'sarthi_shared';

  /// A text style in the app typeface. Takes [TextStyle]'s own argument names.
  static TextStyle style({
    double? fontSize,
    FontWeight? fontWeight,
    double? height,
    double? letterSpacing,
    Color? color,
    List<FontFeature>? fontFeatures,
  }) => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallback,
    package: package,
    fontSize: fontSize,
    fontWeight: fontWeight,
    height: height,
    letterSpacing: letterSpacing,
    color: color,
    fontFeatures: fontFeatures,
  );

  /// [base] (Material's light text theme by default) moved onto the app
  /// typeface.
  static TextTheme textTheme([TextTheme? base]) =>
      (base ?? ThemeData.light().textTheme).apply(
        fontFamily: family,
        fontFamilyFallback: fallback,
        package: package,
      );

  /// Lists the typeface's licence (SIL OFL 1.1) on the app's licences page.
  /// Call once from `main`.
  static void registerLicence() {
    LicenseRegistry.addLicense(() async* {
      final text = await rootBundle.loadString(
        'packages/$package/fonts/OFL.txt',
      );
      yield LicenseEntryWithLineBreaks(const ['Anek (typeface)'], text);
    });
  }
}
