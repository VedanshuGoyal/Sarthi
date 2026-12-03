import 'package:flutter/painting.dart';

/// The fixed Mātali brand constants — the identity's own values, the same in
/// every theme and on every surface.
abstract final class MataliBrand {
  /// Deep navy: the wordmark's ink on light, and the launch / intro canvas.
  static const Color navy = Color(0xFF0B2239);

  /// Signal blue: the bar — the macron over the ā — and nothing else.
  static const Color signal = Color(0xFF2A93BE);

  /// The ink on a navy canvas.
  static const Color white = Color(0xFFFFFFFF);

  /// The name as it is always spelled.
  static const String name = 'Mātali';

  /// The driver app's name.
  static const String saathiName = 'Mātali Saathi';
}
