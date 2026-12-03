import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../brand/matali_brand.dart';
import '../brand/matali_logo.dart';
import '../theme/sarthi_type.dart';
import '../theme/skyline/skyline_tokens.dart';

/// The first screen a signed-out person sees: a film of a night road playing
/// edge to edge, the name, one line saying what this is, and one button.
///
/// A pure view — the words come in, a tap goes out. Both apps use it with
/// their own copy; the driver app passes [saathi] for its lockup.
class MataliIntro extends StatelessWidget {
  const MataliIntro({
    super.key,
    required this.headline,
    required this.body,
    required this.actionLabel,
    required this.onAction,
    this.trailing,
    this.saathi = false,
    this.film = const MataliIntroFilm(),
  });

  /// The one line, set heavy. Keep it to a few words; it may wrap to two
  /// lines.
  final String headline;

  /// A sentence under the headline.
  final String body;

  final String actionLabel;
  final VoidCallback onAction;

  /// A control for the top-right corner — the language switch. Drawn in white.
  final Widget? trailing;

  /// The driver app's lockup (SAATHI over the wordmark).
  final bool saathi;

  /// What plays behind. Replaceable so tests and previews need no video.
  final Widget film;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const white = MataliBrand.white;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // White status-bar icons over the film.
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: MataliBrand.navy,
        body: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeSemantics(child: film),
            // The film keeps its own sky dark; this only guarantees the
            // words their contrast on any frame.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 0.42, 0.78, 1],
                  colors: [
                    Color(0xB30B2239),
                    Color(0x000B2239),
                    Color(0x000B2239),
                    Color(0xCC0B2239),
                  ],
                ),
              ),
            ),
            SafeArea(
              minimum: const EdgeInsets.fromLTRB(
                Skyline.s24,
                Skyline.s16,
                Skyline.s24,
                Skyline.s24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        MataliWordmark(
                          height: 24,
                          inkColor: white,
                          saathi: saathi,
                        ),
                        const Spacer(),
                        if (trailing != null)
                          Theme(
                            data: theme.copyWith(
                              iconTheme: const IconThemeData(color: white),
                              iconButtonTheme: IconButtonThemeData(
                                style: IconButton.styleFrom(
                                  foregroundColor: white,
                                ),
                              ),
                            ),
                            child: trailing!,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Skyline.s32),
                  // The words sit on the sky, above the road; the button
                  // stays at the foot.
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            headline,
                            style: SarthiType.style(
                              fontSize: 44,
                              height: 1.08,
                              fontWeight: FontWeight.w800,
                              color: white,
                            ),
                          ),
                          const SizedBox(height: Skyline.s12),
                          Text(
                            body,
                            style: SarthiType.style(
                              fontSize: 17,
                              height: 1.4,
                              fontWeight: FontWeight.w500,
                              color: white.withValues(alpha: 0.78),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: Skyline.s16),
                  SizedBox(
                    width: double.infinity,
                    height: Skyline.controlHeight,
                    child: FilledButton(
                      onPressed: onAction,
                      style: FilledButton.styleFrom(
                        backgroundColor: white,
                        foregroundColor: MataliBrand.navy,
                      ),
                      child: Text(actionLabel),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The intro's film: a ten-second loop of a night road, bundled with the app
/// (`assets/intro/`), muted, edge to edge.
///
/// Its poster — the film's first frame — shows at once and stays if the film
/// can't play. With the OS "reduce motion" setting on, the film is never
/// started. It pauses while another screen covers it or the app is in the
/// background.
///
/// To use real footage instead, replace the two files; see
/// `assets/intro/README.md`.
class MataliIntroFilm extends StatefulWidget {
  const MataliIntroFilm({super.key});

  static const String videoAsset = 'assets/intro/intro.mp4';
  static const String posterAsset = 'assets/intro/intro_poster.jpg';

  @override
  State<MataliIntroFilm> createState() => _MataliIntroFilmState();
}

class _MataliIntroFilmState extends State<MataliIntroFilm>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;

  /// The film has a first frame to show.
  bool _playing = false;

  /// On screen and in the foreground.
  bool _visible = true;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A covered route has its tickers muted: the film rests with it.
    _visible = TickerMode.valuesOf(context).enabled;
    if (_controller == null && !MediaQuery.disableAnimationsOf(context)) {
      _start();
    }
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  Future<void> _start() async {
    final controller = VideoPlayerController.asset(
      MataliIntroFilm.videoAsset,
      package: SarthiType.package,
      // Never takes audio focus: music the person is playing keeps playing.
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _controller = controller;
    try {
      await controller.setVolume(0);
      await controller.setLooping(true);
      await controller.initialize();
    } catch (_) {
      // No player on this platform, or the file won't decode: the poster
      // is the intro.
      return;
    }
    if (!mounted) return;
    setState(() => _playing = true);
    _sync();
  }

  void _sync() {
    final controller = _controller;
    if (controller == null || !_playing) return;
    if (_visible && _foreground) {
      controller.play();
    } else {
      controller.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          MataliIntroFilm.posterAsset,
          package: SarthiType.package,
          fit: BoxFit.cover,
          // The canvas colour stands in if even the poster is missing.
          errorBuilder: (_, _, _) => const ColoredBox(color: MataliBrand.navy),
        ),
        if (controller != null)
          AnimatedOpacity(
            opacity: _playing ? 1 : 0,
            duration: Skyline.motion,
            child: _playing
                ? FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: controller.value.size.width,
                      height: controller.value.size.height,
                      child: VideoPlayer(controller),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
      ],
    );
  }
}
