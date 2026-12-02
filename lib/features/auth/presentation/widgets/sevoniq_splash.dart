import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// SEVONIQ launch animation (light, "color flow" version).
///
/// Pure Flutter, no extra packages. Sequence (~3.2 s):
///  1. three wavy colour ribbons (green, sky blue, deep blue) sweep from the
///     bottom of the screen to the top, washing over a clean white canvas
///  2. the logo appears as a pale silhouette, then fills with colour from the
///     bottom up like liquid, with a moving wave surface
///  3. a light sweep crosses the logo; a soft tide settles at the bottom and
///     rises slightly as loading progresses; bubbles drift upward
///  4. the screen fades out and [onFinished] is called
///
/// The app's launch screen (splash_screen.dart) wraps this widget and does the start-up work in [beforeFinish].
class SevoniqSplash extends StatefulWidget {
  const SevoniqSplash({
    super.key,
    required this.onFinished,
    this.minDuration = const Duration(milliseconds: 3200),
    this.beforeFinish,
    this.tagline = 'Everything you need, in one place',
    this.footer,
  });

  /// Called once, after the intro AND [beforeFinish] are done and the screen
  /// has faded out.
  final VoidCallback onFinished;
  final Duration minDuration;

  /// Optional startup work (restore session, load config) done while the
  /// splash plays. The splash waits for it and for [minDuration].
  final Future<void> Function()? beforeFinish;

  /// Line under the logo. Pass null to hide it.
  final String? tagline;

  /// Optional small text near the bottom, e.g. 'v1.0.0'. Hidden if null.
  final String? footer;

  @override
  State<SevoniqSplash> createState() => _SevoniqSplashState();
}

class _Letter {
  const _Letter(this.asset, this.left, this.width);
  final String asset;
  final double left; // fraction of full logo width
  final double width; // fraction of full logo width
}

// Slices of assets/images/sevoniq_logo.png (S E V O N I Q), cut at the gaps between the letters.
const _letters = <_Letter>[
  _Letter('assets/images/letter_0.png', 0.00096, 0.15835),
  _Letter('assets/images/letter_1.png', 0.16699, 0.14491),
  _Letter('assets/images/letter_2.png', 0.32054, 0.14491),
  _Letter('assets/images/letter_3.png', 0.46641, 0.14779),
  _Letter('assets/images/letter_4.png', 0.62476, 0.14491),
  _Letter('assets/images/letter_5.png', 0.78695, 0.03551),
  _Letter('assets/images/letter_6.png', 0.83589, 0.16315),
];
const _logoAspect = 0.14683; // height / width

const _white = Color(0xFFFFFFFF);
const _paleBlue = Color(0xFFF0F6FF);
const _blue = Color(0xFF0462FB);
const _deepBlue = Color(0xFF0236A8);
const _sky = Color(0xFF38B6FF);
const _green = Color(0xFF16C75A);
const _silhouette = Color(0xFFDCE6F6);

class _SevoniqSplashState extends State<SevoniqSplash> with TickerProviderStateMixin {
  late final AnimationController _intro;
  late final AnimationController _ambient;
  late final AnimationController _exit;

  @override
  void initState() {
    super.initState();
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: _paleBlue,
      systemNavigationBarIconBrightness: Brightness.dark,
    ));

    _intro = AnimationController(vsync: this, duration: widget.minDuration);
    _ambient = AnimationController(vsync: this, duration: const Duration(seconds: 8))..repeat();
    _exit = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));

    _run();
  }

  Future<void> _run() async {
    final work = widget.beforeFinish?.call() ?? Future<void>.value();
    try {
      await Future.wait([_intro.forward().orCancel, work]);
    } on TickerCanceled {
      return;
    } catch (_) {
      // startup work failed: leave the splash, the caller handles the state
    }
    if (!mounted) return;
    // No fade-out here: it faded the whole screen to a blank white page that stayed up while Home was being built.
    // The splash now stays fully on screen until Home replaces it (the route transition does the hand-over).
    widget.onFinished();
  }

  @override
  void dispose() {
    _intro.dispose();
    _ambient.dispose();
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final logoW = math.min(size.width * 0.74, 360.0);
    final logoH = logoW * _logoAspect;

    return Scaffold(
      backgroundColor: _white,
      body: AnimatedBuilder(
        animation: Listenable.merge([_intro, _ambient, _exit]),
        builder: (context, _) {
          final t = _intro.value;
          final amb = _ambient.value;
          final ex = Curves.easeIn.transform(_exit.value);

          final silIn = _iv(t, 0.34, 0.50, Curves.easeOut);
          final fill = _iv(t, 0.40, 0.80, Curves.easeInOutCubic);
          final glowIn = _iv(t, 0.60, 0.90, Curves.easeOut);
          final shimmer = _iv(t, 0.80, 0.97, Curves.easeInOut);
          final pop = _iv(t, 0.76, 0.90, Curves.easeOut);
          final tagIn = _iv(t, 0.74, 0.92, Curves.easeOut);
          final progress = _iv(t, 0.30, 0.97, Curves.easeInOutCubic);
          final scale = 1 + 0.035 * math.sin(math.pi * pop);

          return Opacity(
            opacity: 1 - ex,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // backdrop, bubbles, bottom tide, colour ribbons
                CustomPaint(
                  painter: _FlowPainter(t: t, amb: amb, progress: progress),
                ),

                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Transform.scale(
                        scale: scale,
                        child: SizedBox(
                          width: logoW,
                          height: logoH,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              // soft coloured glow
                              Positioned.fill(
                                child: Opacity(
                                  opacity: glowIn * 0.28,
                                  child: ImageFiltered(
                                    imageFilter: ImageFilter.blur(
                                      sigmaX: 18,
                                      sigmaY: 18,
                                      tileMode: TileMode.decal,
                                    ),
                                    child: _row(logoW, logoH),
                                  ),
                                ),
                              ),
                              // pale silhouette
                              Positioned.fill(
                                child: Opacity(
                                  opacity: silIn,
                                  child: ColorFiltered(
                                    colorFilter: const ColorFilter.mode(
                                      _silhouette,
                                      BlendMode.srcIn,
                                    ),
                                    child: _row(logoW, logoH),
                                  ),
                                ),
                              ),
                              // liquid colour rising bottom -> top
                              if (fill > 0)
                                Positioned.fill(
                                  child: _Sweep(
                                    t: shimmer,
                                    child: ClipPath(
                                      clipper: _LiquidClipper(
                                        p: fill,
                                        phase: t * math.pi * 6,
                                      ),
                                      child: _row(logoW, logoH),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (widget.tagline != null) ...[
                        const SizedBox(height: 26),
                        Opacity(
                          opacity: tagIn,
                          child: Transform.translate(
                            offset: Offset(0, 8 * (1 - tagIn)),
                            child: Text(
                              widget.tagline!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 15,
                                letterSpacing: 0.4,
                                height: 1.3,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF4A5B78),
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                if (widget.footer != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: MediaQuery.paddingOf(context).bottom + 20,
                    child: Opacity(
                      opacity: tagIn,
                      child: Text(
                        widget.footer!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11,
                          letterSpacing: 1.2,
                          color: Color(0xFFFFFFFF),
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _row(double w, double h) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final l in _letters)
          Positioned(
            left: l.left * w,
            top: 0,
            width: l.width * w,
            height: h,
            child: Image.asset(
              l.asset,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.high,
            ),
          ),
      ],
    );
  }
}

double _iv(double t, double a, double b, Curve c) => Interval(a, b, curve: c).transform(t);

// --------------------------------------------------------------------------
// Liquid fill clip for the logo: wave surface moves from bottom to top
// --------------------------------------------------------------------------
class _LiquidClipper extends CustomClipper<Path> {
  _LiquidClipper({required this.p, required this.phase});
  final double p; // 0..1
  final double phase;

  @override
  Path getClip(Size s) {
    final path = Path();
    if (p >= 0.999) {
      return path..addRect(Rect.fromLTWH(-20, -20, s.width + 40, s.height + 40));
    }
    final amp = s.height * 0.20 * math.sin(math.pi * p.clamp(0.0, 1.0));
    final level = lerpDouble(s.height + amp, -amp, p)!;
    final wl = s.width * 0.45;

    path.moveTo(-20, level);
    for (double x = -20; x <= s.width + 20; x += 6) {
      final y = level +
          amp * math.sin(2 * math.pi * x / wl + phase) +
          amp * 0.35 * math.sin(2 * math.pi * x / (wl * 0.5) - phase * 1.3);
      path.lineTo(x, y);
    }
    path
      ..lineTo(s.width + 20, s.height + 40)
      ..lineTo(-20, s.height + 40)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(_LiquidClipper o) => o.p != p || o.phase != phase;
}

// --------------------------------------------------------------------------
// Light sweep over the coloured logo
// --------------------------------------------------------------------------
class _Sweep extends StatelessWidget {
  const _Sweep({required this.t, required this.child});
  final double t;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (t <= 0 || t >= 1) return child;
    final pos = -0.3 + t * 1.6;
    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (rect) => LinearGradient(
        begin: const Alignment(-1, -0.4),
        end: const Alignment(1, 0.4),
        colors: const [
          Color(0x00FFFFFF),
          Color(0xA6FFFFFF),
          Color(0x00FFFFFF),
        ],
        stops: [
          (pos - 0.14).clamp(0.0, 1.0),
          pos.clamp(0.0, 1.0),
          (pos + 0.14).clamp(0.0, 1.0),
        ],
      ).createShader(rect),
      child: child,
    );
  }
}

// --------------------------------------------------------------------------
// Backdrop + colour flow
// --------------------------------------------------------------------------
double _edge(double x, double w, double phase, double amp) =>
    amp * math.sin(2 * math.pi * x / (w * 0.85) + phase) + amp * 0.45 * math.sin(2 * math.pi * x / (w * 0.43) - phase * 1.4);

// x fraction, radius, loops per ambient cycle (integer = seamless), offset
const _bubbles = <List<double>>[
  [0.08, 5, 1, 0.00],
  [0.18, 9, 2, 0.35],
  [0.29, 4, 1, 0.70],
  [0.41, 7, 2, 0.15],
  [0.52, 11, 1, 0.55],
  [0.63, 5, 3, 0.90],
  [0.72, 8, 1, 0.25],
  [0.81, 4, 2, 0.60],
  [0.90, 10, 1, 0.80],
  [0.35, 6, 3, 0.45],
  [0.58, 4, 2, 0.05],
  [0.95, 6, 2, 0.50],
];

class _FlowPainter extends CustomPainter {
  _FlowPainter({required this.t, required this.amb, required this.progress});
  final double t; // intro 0..1
  final double amb; // ambient loop 0..1
  final double progress; // loading progress 0..1

  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s;

    // 1. white canvas with a faint blue wash toward the bottom
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_white, _paleBlue],
        ).createShader(rect),
    );

    // 2. bubbles drifting upward
    final bubIn = _iv(t, 0.45, 0.75, Curves.easeOut);
    if (bubIn > 0) {
      for (final b in _bubbles) {
        final frac = (amb * b[2] + b[3]) % 1.0;
        final y = s.height * (1 - 0.12) - frac * s.height * 0.80;
        final x = s.width * b[0] + 6 * math.sin((amb * b[2] + b[3]) * 2 * math.pi * 2);
        final a = math.sin(math.pi * frac) * 0.28 * bubIn;
        final c = Color.lerp(_sky, _green, b[0])!;
        canvas.drawCircle(
          Offset(x, y),
          b[1],
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = c.withValues(alpha: a),
        );
        canvas.drawCircle(
          Offset(x, y),
          b[1],
          Paint()..color = c.withValues(alpha: a * 0.25),
        );
      }
    }

    // 3. settled tide at the bottom (rises a little with progress)
    final tideIn = _iv(t, 0.46, 0.74, Curves.easeOutCubic);
    if (tideIn > 0) _tide(canvas, s, tideIn);

    // 4. colour ribbons sweeping bottom -> top
    const ribbons = <List<dynamic>>[
      [0.50, Color(0xFF5EE08F), _green],
      [0.42, Color(0xFF6CC8FF), Color(0xFF2E8BFF)],
      [0.34, Color(0xFF2F7BFF), _deepBlue],
    ];
    for (var k = 0; k < ribbons.length; k++) {
      final e = _iv(t, 0.02 + 0.07 * k, 0.50 + 0.07 * k, Curves.easeInOutCubic);
      if (e <= 0 || e >= 1) continue;
      _ribbon(
        canvas,
        s,
        e: e,
        bandH: s.height * (ribbons[k][0] as double),
        phase: t * math.pi * 5 + k * 1.3,
        c1: ribbons[k][1] as Color,
        c2: ribbons[k][2] as Color,
      );
    }
  }

  void _ribbon(
    Canvas canvas,
    Size s, {
    required double e,
    required double bandH,
    required double phase,
    required Color c1,
    required Color c2,
  }) {
    const amp = 20.0;
    final top = lerpDouble(s.height + amp * 2, -bandH - amp * 2, e)!;
    final path = Path()..moveTo(0, top + _edge(0, s.width, phase, amp));
    for (double x = 6; x <= s.width + 6; x += 6) {
      path.lineTo(x, top + _edge(x, s.width, phase, amp));
    }
    for (double x = s.width + 6; x >= 0; x -= 6) {
      path.lineTo(x, top + bandH + _edge(x, s.width, phase + 1.2, amp * 0.8));
    }
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c1.withValues(alpha: 0.94), c2.withValues(alpha: 0.94)],
        ).createShader(Rect.fromLTWH(0, top - amp * 2, s.width, bandH + amp * 4)),
    );
  }

  void _tide(Canvas canvas, Size s, double strength) {
    final base = s.height * (1 - (0.085 + 0.055 * progress)) + (1 - strength) * 90;
    final a = amb * 2 * math.pi;

    void layer(double dy, double amp, double phase, List<Color> colors) {
      final path = Path()..moveTo(0, base + dy + _edge(0, s.width, phase, amp));
      for (double x = 6; x <= s.width + 6; x += 6) {
        path.lineTo(x, base + dy + _edge(x, s.width, phase, amp));
      }
      path
        ..lineTo(s.width, s.height)
        ..lineTo(0, s.height)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(colors: colors).createShader(Rect.fromLTWH(0, base, s.width, s.height - base)),
      );
    }

    layer(-14, 10, a, [_sky.withValues(alpha: 0.22), _green.withValues(alpha: 0.22)]);
    layer(-4, 8, -a * 2 + 1, [_blue.withValues(alpha: 0.40), _green.withValues(alpha: 0.40)]);
    layer(8, 6, a * 3 + 2, [_blue.withValues(alpha: 0.92), _deepBlue.withValues(alpha: 0.92)]);
  }

  @override
  bool shouldRepaint(_FlowPainter o) => o.t != t || o.amb != amb || o.progress != progress;
}
