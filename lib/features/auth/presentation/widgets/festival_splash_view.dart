import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lottie/lottie.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/splash/festival_splash.dart';

/// The admin's festival splash, full screen, from the file already on the phone.
///
/// Same contract as `SevoniqSplash`: it stays for [minDuration] and until [beforeFinish] is done, then calls [onFinished]
/// and stays visible until Home replaces it. If the file cannot be shown it calls [onFailed] and the normal splash takes over.
class FestivalSplashView extends StatefulWidget {
  const FestivalSplashView({
    super.key,
    required this.splash,
    required this.minDuration,
    required this.beforeFinish,
    required this.onFinished,
    required this.onFailed,
  });

  final FestivalSplash splash;
  final Duration minDuration;
  final Future<void> Function() beforeFinish;
  final VoidCallback onFinished;
  final VoidCallback onFailed;

  @override
  State<FestivalSplashView> createState() => _FestivalSplashViewState();
}

class _FestivalSplashViewState extends State<FestivalSplashView> with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(vsync: this, duration: widget.minDuration);
  VideoPlayerController? _video;
  bool _videoReady = false;
  bool _failed = false;

  FestivalSplash get _s => widget.splash;

  @override
  void initState() {
    super.initState();
    final background = Color(_s.background);
    final onDark = ThemeData.estimateBrightnessForColor(background) == Brightness.dark;
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: onDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: onDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: background,
      systemNavigationBarIconBrightness: onDark ? Brightness.light : Brightness.dark,
    ));
    if (_s.mediaType == 'video') unawaited(_startVideo());
    unawaited(_run());
  }

  Future<void> _startVideo() async {
    // Silent, and never stops the customer's own music.
    final video = VideoPlayerController.file(File(_s.mediaPath!), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    _video = video;
    try {
      await video.initialize();
      await video.setVolume(0);
      if (!mounted) return;
      await video.play();
      if (mounted) setState(() => _videoReady = true);
    } catch (_) {
      // The first picture is already on screen: keep it. Without one there is nothing to show.
      if (_s.posterPath == null) _fail();
    }
  }

  Future<void> _run() async {
    try {
      await Future.wait<void>([_intro.forward().orCancel, widget.beforeFinish()]);
    } on TickerCanceled {
      return;
    } catch (_) {
      // start-up work failed: leave the splash, Home handles its own errors
    }
    if (!mounted || _failed) return;
    // Hand the system bars to Home exactly as the normal splash does.
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFFF0F6FF),
      systemNavigationBarIconBrightness: Brightness.dark,
    ));
    widget.onFinished();
  }

  /// Called while building, so the change waits for the end of the frame.
  void _fail() {
    if (_failed) return;
    _failed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onFailed();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _intro.dispose();
    _video?.dispose();
    super.dispose();
  }

  Widget _picture(String path, {required bool required}) => Image.file(
        File(path),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) {
          if (required) _fail();
          return const SizedBox.expand();
        },
      );

  Widget _media() {
    switch (_s.mediaType) {
      case 'video':
        final video = _video;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (_s.posterPath != null) _picture(_s.posterPath!, required: false),
            if (_videoReady && video != null)
              FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(width: video.value.size.width, height: video.value.size.height, child: VideoPlayer(video)),
              ),
          ],
        );
      case 'lottie':
        return Lottie.file(
          File(_s.mediaPath!),
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) {
            _fail();
            return const SizedBox.expand();
          },
        );
      default:
        return _picture(_s.mediaPath!, required: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final still = _s.mediaType == 'image' && !MediaQuery.of(context).disableAnimations;
    Widget media = _media();
    if (still) {
      // A still picture comes gently closer, so the screen feels alive.
      media = ScaleTransition(
        scale: Tween<double>(begin: 1, end: 1.05).animate(CurvedAnimation(parent: _intro, curve: Curves.easeOut)),
        child: media,
      );
    }
    return Scaffold(
      backgroundColor: Color(_s.background),
      body: Stack(
        fit: StackFit.expand,
        children: [
          ClipRect(child: media),
          if (_s.greeting.isNotEmpty)
            Positioned(
              left: 24,
              right: 24,
              bottom: MediaQuery.sizeOf(context).height * 0.11,
              child: FadeTransition(
                opacity: CurvedAnimation(parent: _intro, curve: const Interval(0.1, 0.4, curve: Curves.easeOut)),
                child: Text(
                  _s.greeting,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 30,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    color: Color(_s.greetingColor),
                    shadows: const [Shadow(color: Color(0x59000000), blurRadius: 10, offset: Offset(0, 2))],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
