import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../theme/sarthi_type.dart';
import 'matali_brand.dart';

/// The Mātali logo, **painted, not imported**.
///
/// The whole identity is straight edges on a grid: a heavy M under a bar — the
/// macron of the ā — and the caps wordmark that the same bar opens. Drawing it
/// with `Canvas` keeps it pin-sharp at any size with no density variants, lets
/// the launch screen unfold the mark into the wordmark, and costs no assets.
/// The masters these coordinates come from live in the repo-root `logo/`.

// --- Geometry ---------------------------------------------------------------

/// The mark's box: a 448 × 512 grid. The bar is the top 112; the M stands
/// from 176 to the foot.
const Size _markBox = Size(448, 512);
const Rect _markBar = Rect.fromLTRB(0, 0, 448, 112);
const List<Offset> _markM = [
  Offset(0, 512),
  Offset(0, 176),
  Offset(128, 176),
  Offset(224, 312),
  Offset(320, 176),
  Offset(448, 176),
  Offset(448, 512),
  Offset(320, 512),
  Offset(320, 376),
  Offset(224, 512),
  Offset(128, 376),
  Offset(128, 512),
];

/// The wordmark's box: 1104 × 256. The bar is the top 56 and runs over the
/// first syllable (M and A); the letters stand from 88 to the foot.
const Size _wordBox = Size(1104, 256);
const double _wordBarRight = 472;
const double _wordBarBottom = 56;

/// The wordmark's M: the mark's M at half scale, at the left edge.
const double _wordMRight = 224;

/// Each letter after the M, as closed outlines (an A carries its counter).
const List<List<List<Offset>>> _wordLetters = [
  // A
  [
    [
      Offset(248, 256),
      Offset(308, 256),
      Offset(321.33, 228),
      Offset(398.67, 228),
      Offset(412, 256),
      Offset(472, 256),
      Offset(392, 88),
      Offset(328, 88),
    ],
    [Offset(342.29, 184), Offset(360, 146.8), Offset(377.71, 184)],
  ],
  // T
  [
    [
      Offset(464, 144),
      Offset(520, 144),
      Offset(520, 256),
      Offset(584, 256),
      Offset(584, 144),
      Offset(640, 144),
      Offset(640, 88),
      Offset(464, 88),
    ],
  ],
  // A
  [
    [
      Offset(632, 256),
      Offset(692, 256),
      Offset(705.33, 228),
      Offset(782.67, 228),
      Offset(796, 256),
      Offset(856, 256),
      Offset(776, 88),
      Offset(712, 88),
    ],
    [Offset(726.29, 184), Offset(744, 146.8), Offset(761.71, 184)],
  ],
  // L
  [
    [
      Offset(880, 256),
      Offset(1008, 256),
      Offset(1008, 200),
      Offset(944, 200),
      Offset(944, 88),
      Offset(880, 88),
    ],
  ],
  // I
  [
    [Offset(1040, 256), Offset(1104, 256), Offset(1104, 88), Offset(1040, 88)],
  ],
];

Path _polygon(List<Offset> points) => Path()..addPolygon(points, true);

/// The M as it stands in the wordmark box (the mark's M at half scale).
Path _wordM() => _polygon([for (final p in _markM) Offset(p.dx / 2, p.dy / 2)]);

Path _letters() {
  final path = Path()..fillType = PathFillType.evenOdd;
  for (final letter in _wordLetters) {
    for (final outline in letter) {
      path.addPolygon(outline, true);
    }
  }
  return path;
}

// --- Widgets ----------------------------------------------------------------

/// The mark: a heavy M under the bar.
///
/// [inkColor] defaults to the surrounding text colour, so the mark sits in the
/// page; the bar is always [MataliBrand.signal] unless [barColor] says
/// otherwise (the driver app's icon reverses it).
class MataliMark extends StatelessWidget {
  const MataliMark({super.key, this.height, this.inkColor, this.barColor});

  /// The mark's height; its width follows (7 : 8). Null fills the parent.
  final double? height;
  final Color? inkColor;
  final Color? barColor;

  @override
  Widget build(BuildContext context) {
    return _Art(
      aspect: _markBox.width / _markBox.height,
      height: height,
      label: MataliBrand.name,
      painter: _MarkPainter(
        ink:
            inkColor ??
            (DefaultTextStyle.of(context).style.color ?? MataliBrand.navy),
        bar: barColor ?? MataliBrand.signal,
      ),
    );
  }
}

/// The wordmark: MĀTALI in caps, the bar over its first syllable. With
/// [saathi], the driver app's lockup — SAATHI set small over the last letters.
class MataliWordmark extends StatelessWidget {
  const MataliWordmark({
    super.key,
    this.height,
    this.inkColor,
    this.barColor,
    this.saathi = false,
  });

  /// The wordmark's height; its width follows (69 : 16). Null fills the
  /// parent.
  final double? height;
  final Color? inkColor;
  final Color? barColor;

  /// Adds the driver app's SAATHI over the wordmark's right end.
  final bool saathi;

  @override
  Widget build(BuildContext context) {
    final ink =
        inkColor ??
        (DefaultTextStyle.of(context).style.color ?? MataliBrand.navy);
    return _Art(
      aspect: _wordBox.width / _wordBox.height,
      height: height,
      label: saathi ? MataliBrand.saathiName : MataliBrand.name,
      painter: _WordmarkPainter(
        ink: ink,
        bar: barColor ?? MataliBrand.signal,
        unfold: 1,
        saathi: saathi ? 1 : 0,
      ),
    );
  }
}

/// The mark over the wordmark — the launcher-tile composition, for places
/// with room for both.
class MataliLockup extends StatelessWidget {
  const MataliLockup({
    super.key,
    required this.markHeight,
    this.inkColor,
    this.barColor,
    this.saathi = false,
  });

  final double markHeight;
  final Color? inkColor;
  final Color? barColor;
  final bool saathi;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: saathi ? MataliBrand.saathiName : MataliBrand.name,
      image: true,
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MataliMark(
              height: markHeight,
              inkColor: inkColor,
              barColor: barColor,
            ),
            SizedBox(height: markHeight * 0.34),
            MataliWordmark(
              height: markHeight * 0.42,
              inkColor: inkColor,
              barColor: barColor,
              saathi: saathi,
            ),
          ],
        ),
      ),
    );
  }
}

/// The mark unfolding into the wordmark, for the launch screen.
///
/// At [progress] 0 it is the mark alone — the M under a bar its own width —
/// centred in the box. As [progress] runs to 1 the bar reaches out over the
/// next letter and A-T-A-L-I are uncovered behind it, until the whole wordmark
/// sits centred at [wordmarkWidth]. [markHeight] is the mark's height at 0.
class MataliUnfold extends StatelessWidget {
  const MataliUnfold({
    super.key,
    required this.progress,
    required this.markHeight,
    required this.wordmarkWidth,
    this.inkColor = MataliBrand.white,
    this.barColor = MataliBrand.signal,
    this.saathi = false,
  });

  final double progress;
  final double markHeight;
  final double wordmarkWidth;
  final Color inkColor;
  final Color barColor;
  final bool saathi;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: saathi ? MataliBrand.saathiName : MataliBrand.name,
      image: true,
      child: CustomPaint(
        size: Size.infinite,
        painter: _UnfoldPainter(
          progress: progress.clamp(0, 1).toDouble(),
          markHeight: markHeight,
          wordmarkWidth: wordmarkWidth,
          ink: inkColor,
          bar: barColor,
          saathi: saathi,
        ),
      ),
    );
  }
}

/// Sizes a painter to [aspect] and names it for screen readers.
class _Art extends StatelessWidget {
  const _Art({
    required this.aspect,
    required this.painter,
    required this.label,
    this.height,
  });

  final double aspect;
  final CustomPainter painter;
  final String label;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final art = CustomPaint(painter: painter, size: Size.infinite);
    return Semantics(
      label: label,
      image: true,
      child: height == null
          ? AspectRatio(aspectRatio: aspect, child: art)
          : SizedBox(width: height! * aspect, height: height, child: art),
    );
  }
}

// --- Painters ---------------------------------------------------------------

class _MarkPainter extends CustomPainter {
  const _MarkPainter({required this.ink, required this.bar});

  final Color ink;
  final Color bar;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = _fit(_markBox, size);
    canvas
      ..save()
      ..translate(
        (size.width - _markBox.width * scale) / 2,
        (size.height - _markBox.height * scale) / 2,
      )
      ..scale(scale)
      ..drawRect(_markBar, Paint()..color = bar)
      ..drawPath(_polygon(_markM), Paint()..color = ink)
      ..restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.ink != ink || old.bar != bar;
}

class _WordmarkPainter extends CustomPainter {
  const _WordmarkPainter({
    required this.ink,
    required this.bar,
    required this.unfold,
    required this.saathi,
  });

  final Color ink;
  final Color bar;

  /// 0 = only the M under a bar its own width; 1 = the whole wordmark.
  final double unfold;

  /// Opacity of the SAATHI label, 0–1.
  final double saathi;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = _fit(_wordBox, size);
    canvas
      ..save()
      ..translate(
        (size.width - _wordBox.width * scale) / 2,
        (size.height - _wordBox.height * scale) / 2,
      )
      ..scale(scale);
    paintWordmark(canvas, ink: ink, bar: bar, unfold: unfold, saathi: saathi);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WordmarkPainter old) =>
      old.ink != ink ||
      old.bar != bar ||
      old.unfold != unfold ||
      old.saathi != saathi;
}

/// Paints the wordmark in its own 1104 × 256 box at the canvas origin.
void paintWordmark(
  Canvas canvas, {
  required Color ink,
  required Color bar,
  required double unfold,
  required double saathi,
}) {
  final inkPaint = Paint()..color = ink;
  // The bar reaches from the M's width out over the A.
  final barRight = lerpDouble(_wordMRight, _wordBarRight, unfold)!;
  canvas
    ..drawRect(
      Rect.fromLTRB(0, 0, barRight, _wordBarBottom),
      Paint()..color = bar,
    )
    ..drawPath(_wordM(), inkPaint);

  if (unfold > 0) {
    // A-T-A-L-I are uncovered left to right, behind the bar's leading edge.
    final reveal = lerpDouble(_wordMRight, _wordBox.width, unfold)!;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(_wordMRight, 0, reveal, _wordBox.height))
      ..drawPath(_letters(), inkPaint)
      ..restore();
  }

  if (saathi > 0) {
    // SAATHI, small caps tracked out, on the bar's line over A-L-I.
    final label = TextPainter(
      text: TextSpan(
        text: 'SAATHI',
        style: SarthiType.style(
          fontSize: 60,
          fontWeight: FontWeight.w600,
          height: 1,
          letterSpacing: 16,
          color: ink.withValues(alpha: ink.a * saathi),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // Tracking trails the last letter; pull it back so the I ends flush.
    label.paint(
      canvas,
      Offset(
        _wordBox.width - label.width + 16,
        (_wordBarBottom - label.height) / 2,
      ),
    );
  }
}

class _UnfoldPainter extends CustomPainter {
  const _UnfoldPainter({
    required this.progress,
    required this.markHeight,
    required this.wordmarkWidth,
    required this.ink,
    required this.bar,
    required this.saathi,
  });

  final double progress;
  final double markHeight;
  final double wordmarkWidth;
  final Color ink;
  final Color bar;
  final bool saathi;

  @override
  void paint(Canvas canvas, Size size) {
    // The mark is the wordmark's first letter: at 0 the wordmark box is
    // scaled so its M-under-bar is [markHeight] tall and centred; at 1 the
    // whole box is [wordmarkWidth] wide and centred.
    final scale = lerpDouble(
      markHeight / _wordBox.height,
      wordmarkWidth / _wordBox.width,
      progress,
    )!;
    final visibleWidth = lerpDouble(_wordMRight, _wordBox.width, progress)!;
    canvas
      ..save()
      ..translate(
        (size.width - visibleWidth * scale) / 2,
        (size.height - _wordBox.height * scale) / 2,
      )
      ..scale(scale);
    paintWordmark(
      canvas,
      ink: ink,
      bar: bar,
      unfold: progress,
      // SAATHI arrives once the wordmark is nearly out.
      saathi: saathi ? ((progress - 0.75) / 0.25).clamp(0, 1).toDouble() : 0,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_UnfoldPainter old) =>
      old.progress != progress ||
      old.markHeight != markHeight ||
      old.wordmarkWidth != wordmarkWidth ||
      old.ink != ink ||
      old.bar != bar ||
      old.saathi != saathi;
}

/// The largest scale at which [box] fits in [size].
double _fit(Size box, Size size) {
  final byWidth = size.width / box.width;
  final byHeight = size.height / box.height;
  return byWidth < byHeight ? byWidth : byHeight;
}
