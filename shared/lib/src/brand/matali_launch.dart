import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'matali_brand.dart';
import 'matali_logo.dart';

/// The opening of both apps: a navy screen on which the mark unfolds into the
/// name, shown over [child] until the app is [ready] and the name has been
/// seen.
///
/// Its first frame is the native launch screen — the mark centred, the
/// wordmark at the foot (`android/app/src/main/res`: `splash_icon`,
/// `splash_branding`) — so the hand-over from the system is invisible. Then
/// the foot wordmark fades, the mark's bar reaches out and A-T-A-L-I are
/// uncovered behind it. When that has played, the [minimum] has passed and
/// [ready] is true, the screen lifts off [child].
///
/// A pure view: it owns no session logic. With the OS "reduce motion" setting
/// on, the name is simply shown, and lifts without a fade.
class MataliLaunch extends StatefulWidget {
  const MataliLaunch({
    super.key,
    required this.ready,
    required this.child,
    this.saathi = false,
    this.minimum = const Duration(milliseconds: 1500),
  });

  /// Whether [child] has what it needs to be shown (the saved session is
  /// read). Until then the launch screen stays, however long that takes.
  final bool ready;

  /// The app. Built from the start, underneath, so it is warm when uncovered.
  final Widget child;

  /// The driver app's lockup (SAATHI over the wordmark).
  final bool saathi;

  /// The least time the launch screen shows, so the name is seen even when
  /// the session is read at once.
  final Duration minimum;

  /// The mark's height on the native launch screen, in dp — the first frame
  /// here must match it. Keep in step with `scripts/gen-brand-assets.sh`.
  static const double markHeight = 96;

  /// The foot wordmark's width and its distance from the bottom edge on the
  /// native launch screen (Android 12+ places the branding image there).
  static const double footWordmarkWidth = 152;
  static const double footInset = 60;
  static const double footBoxHeight = 80;

  @override
  State<MataliLaunch> createState() => _MataliLaunchState();
}

class _MataliLaunchState extends State<MataliLaunch>
    with TickerProviderStateMixin {
  /// Plays the opening once: a beat on the mark, then the unfold.
  late final AnimationController _opening = AnimationController(
    vsync: this,
    duration: widget.minimum,
  );

  /// Lifts the screen off the app.
  late final AnimationController _lift = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );

  // Fractions of the opening: hold the mark, unfold, hold the name.
  static const double _unfoldFrom = 0.14;
  static const double _unfoldTo = 0.68;

  late final Animation<double> _unfold = CurvedAnimation(
    parent: _opening,
    curve: const Interval(_unfoldFrom, _unfoldTo, curve: Curves.easeInOutCubic),
  );
  late final Animation<double> _foot = CurvedAnimation(
    parent: _opening,
    curve: const Interval(0, _unfoldFrom + 0.1, curve: Curves.easeOut),
  );

  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _opening
      ..addStatusListener((_) => _maybeLift())
      ..forward();
    _lift.addStatusListener((status) {
      if (status == AnimationStatus.completed) setState(() => _gone = true);
    });
  }

  @override
  void didUpdateWidget(MataliLaunch oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeLift();
  }

  void _maybeLift() {
    if (!widget.ready || !_opening.isCompleted || _lift.isAnimating || _gone) {
      return;
    }
    _lift.forward();
  }

  @override
  void dispose() {
    _opening.dispose();
    _lift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_gone) return widget.child;

    final still = MediaQuery.disableAnimationsOf(context);
    if (still && widget.ready && _opening.isCompleted) return widget.child;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Not interactive until uncovered, and silent to screen readers.
        ExcludeSemantics(child: IgnorePointer(child: widget.child)),
        FadeTransition(
          opacity: ReverseAnimation(_lift),
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            // White status-bar icons on the navy.
            value: SystemUiOverlayStyle.light,
            child: ColoredBox(
              color: MataliBrand.navy,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  // The name at rest: wide enough to be read across the
                  // room, never touching the edges.
                  final wordmarkWidth = (width * 0.62).clamp(160.0, 340.0);
                  return AnimatedBuilder(
                    animation: _opening,
                    builder: (context, _) => Stack(
                      fit: StackFit.expand,
                      children: [
                        MataliUnfold(
                          progress: still ? 1 : _unfold.value,
                          markHeight: MataliLaunch.markHeight,
                          wordmarkWidth: wordmarkWidth,
                          saathi: widget.saathi,
                        ),
                        if (!still)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: MataliLaunch.footInset,
                            height: MataliLaunch.footBoxHeight,
                            child: Opacity(
                              opacity: 1 - _foot.value,
                              child: Center(
                                child: ExcludeSemantics(
                                  child: SizedBox(
                                    width: MataliLaunch.footWordmarkWidth,
                                    child: MataliWordmark(
                                      inkColor: MataliBrand.white,
                                      saathi: widget.saathi,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}
