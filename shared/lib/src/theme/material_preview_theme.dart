import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';

/// Light/dark Material themes for `@Preview(theme: ...)`.
///
/// Flutter 3.47+ turned [PreviewThemeData] into an interface with a single
/// [PreviewThemeData.apply], dropping the `materialLight` / `materialDark`
/// constructor. This brings that pair back. The previewer's brightness toggle
/// sets the platform brightness, so the theme is picked from [MediaQuery].
/// As before, a mode with no theme falls back to the previewer's default.
final class MaterialPreviewTheme extends PreviewThemeData {
  const MaterialPreviewTheme({this.light, this.dark});

  /// Applied when the preview is in light mode.
  final ThemeData? light;

  /// Applied when the preview is in dark mode.
  final ThemeData? dark;

  @override
  Widget apply(BuildContext context, Widget child) {
    final isDark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final data = isDark ? dark : light;
    return data == null ? child : Theme(data: data, child: child);
  }
}
