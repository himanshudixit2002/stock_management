import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/motion.dart';
import '../../config/shop_scan_words.dart';
import '../../config/theme.dart';
import '../../services/shop_scan/shop_scan_controller.dart';

/// What the owner filmed: one video, or a few photos.
class ShopCapture {
  const ShopCapture({this.video, this.photos = const []});

  final XFile? video;
  final List<Uint8List> photos;
}

/// The camera, with nothing on it but one big button.
///
/// Pops with a [ShopCapture], or null when the owner backs out.
class ShopCaptureScreen extends StatefulWidget {
  const ShopCaptureScreen({super.key, required this.words});

  final ShopScanWords words;

  @override
  State<ShopCaptureScreen> createState() => _ShopCaptureScreenState();
}

class _ShopCaptureScreenState extends State<ShopCaptureScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;
  bool _failed = false;
  bool _isVideo = true;
  bool _busy = false;
  bool _torch = false;
  Duration _elapsed = Duration.zero;
  Timer? _clock;
  final List<Uint8List> _photos = [];

  bool get _filming => _clock != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    unawaited(_camera?.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final camera = _camera;
    if (kIsWeb || camera == null || !camera.value.isInitialized) return;
    if (state == AppLifecycleState.paused) {
      // A call came in. The system takes the camera away; let go of it first,
      // and keep what was filmed.
      if (_filming) {
        unawaited(_finishFilming());
      } else {
        _camera = null;
        setState(() {});
        unawaited(camera.dispose());
      }
    } else if (state == AppLifecycleState.resumed && _camera == null) {
      unawaited(_open());
    }
  }

  Future<void> _open() async {
    setState(() => _failed = false);
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw CameraException('none', '');
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      // An MRP is a couple of millimetres tall, so as sharp as the phone can
      // film. Some cheap ones cannot manage 1080p.
      for (final quality in [
        ResolutionPreset.veryHigh,
        ResolutionPreset.high,
      ]) {
        final camera = CameraController(back, quality);
        try {
          await camera.initialize();
          if (!mounted) return unawaited(camera.dispose());
          setState(() => _camera = camera);
          return;
        } on CameraException catch (e) {
          await camera.dispose();
          final refused = e.code.toLowerCase().contains('denied');
          if (refused || quality == ResolutionPreset.high) rethrow;
        }
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _press() async {
    final camera = _camera;
    if (_busy || camera == null) return;
    HapticFeedback.mediumImpact();
    if (!_isVideo) return _takePhoto(camera);
    if (_filming) return _finishFilming();
    setState(() => _busy = true);
    try {
      await camera.startVideoRecording();
      if (!mounted) return;
      _elapsed = Duration.zero;
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        setState(() => _elapsed += const Duration(seconds: 1));
        if (_elapsed >= ShopScanController.maxVideo) _finishFilming();
      });
    } catch (_) {
      if (mounted) _failed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finishFilming() async {
    final camera = _camera;
    if (camera == null || !_filming) return;
    _clock?.cancel();
    _clock = null;
    setState(() => _busy = true);
    try {
      final video = await camera.stopVideoRecording();
      if (mounted) Navigator.pop(context, ShopCapture(video: video));
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _takePhoto(CameraController camera) async {
    setState(() => _busy = true);
    try {
      final shot = await camera.takePicture();
      final bytes = await shot.readAsBytes();
      if (mounted) setState(() => _photos.add(bytes));
    } catch (_) {
      // Nothing taken; the button is still there to press again.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _camera?.setFlashMode(_torch ? FlashMode.off : FlashMode.torch);
      if (mounted) setState(() => _torch = !_torch);
    } catch (_) {
      // This phone has no light.
    }
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.words;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              _top(words),
              Expanded(child: _view(words)),
              _bottom(words),
            ],
          ),
        ),
      ),
    );
  }

  Widget _top(ShopScanWords words) => SizedBox(
    height: 56,
    child: Row(
      children: [
        IconButton(
          tooltip: words.close,
          onPressed: _filming ? null : () => Navigator.pop(context),
          icon: const Icon(Icons.close_rounded, color: Colors.white),
          disabledColor: Colors.white38,
        ),
        Expanded(
          child: AnimatedOpacity(
            opacity: _filming ? 1 : 0,
            duration: const Duration(milliseconds: 180),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const _Blink(
                  child: Icon(Icons.circle, size: 12, color: Color(0xFFEF4444)),
                ),
                const SizedBox(width: 8),
                Text(
                  '${_elapsed.inMinutes}:'
                  '${(_elapsed.inSeconds % 60).toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTheme.tabular,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (kIsWeb)
          const SizedBox(width: 48)
        else
          IconButton(
            onPressed: _camera == null ? null : _toggleTorch,
            icon: Icon(
              _torch
                  ? Icons.flashlight_on_rounded
                  : Icons.flashlight_off_rounded,
              color: Colors.white,
            ),
          ),
      ],
    ),
  );

  Widget _view(ShopScanWords words) {
    if (_failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.no_photography_rounded,
                color: Colors.white70,
                size: 56,
              ),
              const SizedBox(height: 16),
              Text(
                words.cameraOff,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(onPressed: _open, child: Text(words.tryAgain)),
            ],
          ),
        ),
      );
    }
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Colors.white),
            const SizedBox(height: 16),
            Text(
              words.openingCamera,
              style: const TextStyle(color: Colors.white70),
            ),
          ],
        ),
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusLG),
          child: CameraPreview(camera),
        ),
        const IgnorePointer(child: _Corners()),
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: _isVideo
              ? _Tips(tips: words.filmTips)
              : _Tips(tips: [words.photoTip, words.filmTips.last]),
        ),
      ],
    );
  }

  Widget _bottom(ShopScanWords words) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
    child: Column(
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: _filming
              // People press the words as often as the button.
              ? TextButton(
                  onPressed: _busy ? null : _press,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    foregroundColor: Colors.white,
                  ),
                  child: Text(
                    words.tapToStop,
                    style: const TextStyle(fontSize: 15),
                  ),
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _mode(words.video, Icons.videocam_rounded, true),
                    const SizedBox(width: 8),
                    _mode(words.photos, Icons.photo_camera_rounded, false),
                  ],
                ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _photos.isEmpty
                  ? const SizedBox()
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.memory(
                          _photos.last,
                          width: 56,
                          height: 56,
                          cacheWidth: 160,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
            ),
            _shutter(words),
            Expanded(
              child: _photos.isEmpty || _isVideo
                  ? const SizedBox()
                  : Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: _busy
                            ? null
                            : () => Navigator.pop(
                                context,
                                ShopCapture(photos: _photos),
                              ),
                        child: Text(words.donePhotos(_photos.length)),
                      ),
                    ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _mode(String label, IconData icon, bool video) {
    final on = _isVideo == video;
    return Semantics(
      selected: on,
      child: TextButton.icon(
        // Photos already taken would be left behind by switching to video.
        onPressed: video && _photos.isNotEmpty
            ? null
            : () => setState(() => _isVideo = video),
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape: const StadiumBorder(),
          backgroundColor: on ? Colors.white : const Color(0x33FFFFFF),
          foregroundColor: on ? Colors.black : Colors.white,
          disabledForegroundColor: Colors.white38,
        ),
        icon: Icon(icon, size: 20),
        label: Text(label),
      ),
    );
  }

  Widget _shutter(ShopScanWords words) {
    final ready = _camera != null && !_failed;
    final red = _isVideo;
    return Semantics(
      button: true,
      label: _filming
          ? words.tapToStop
          : _isVideo
          ? words.tapToFilm
          : words.photos,
      child: GestureDetector(
        onTap: ready ? _press : null,
        child: AnimatedOpacity(
          opacity: ready && !_busy ? 1 : 0.45,
          duration: const Duration(milliseconds: 150),
          child: Container(
            width: 84,
            height: 84,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 4),
            ),
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                width: _filming ? 32 : 64,
                height: _filming ? 32 : 64,
                decoration: BoxDecoration(
                  color: red ? const Color(0xFFEF4444) : Colors.white,
                  borderRadius: BorderRadius.circular(_filming ? 8 : 32),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One short instruction at a time, changing every few seconds.
class _Tips extends StatefulWidget {
  const _Tips({required this.tips});

  final List<String> tips;

  @override
  State<_Tips> createState() => _TipsState();
}

class _TipsState extends State<_Tips> {
  int _at = 0;
  late final Timer _turn = Timer.periodic(const Duration(seconds: 4), (_) {
    setState(() => _at++);
  });

  @override
  void initState() {
    super.initState();
    _turn;
  }

  @override
  void dispose() {
    _turn.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tip = widget.tips[_at % widget.tips.length];
    return Center(
      child: AnimatedSwitcher(
        duration: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 320),
        transitionBuilder: (child, t) => FadeTransition(
          opacity: t,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.35),
              end: Offset.zero,
            ).animate(t),
            child: child,
          ),
        ),
        child: Container(
          key: ValueKey(tip),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xB3000000),
            borderRadius: BorderRadius.circular(AppTheme.radiusPill),
          ),
          child: Text(
            tip,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _Blink extends StatefulWidget {
  const _Blink({required this.child});

  final Widget child;

  @override
  State<_Blink> createState() => _BlinkState();
}

class _BlinkState extends State<_Blink> with SingleTickerProviderStateMixin {
  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
    lowerBound: 0.25,
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!reduceMotion(context)) _time.repeat(reverse: true);
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _time, child: widget.child);
}

/// Viewfinder corners, so the owner fills the frame with shelf.
class _Corners extends StatelessWidget {
  const _Corners();

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _CornerPainter(), size: Size.infinite);
}

class _CornerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = const Color(0xCCFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    const inset = 26.0, arm = 30.0;
    final frame = (Offset.zero & size).deflate(inset);
    for (final (corner, x, y) in [
      (frame.topLeft, 1.0, 1.0),
      (frame.topRight, -1.0, 1.0),
      (frame.bottomLeft, 1.0, -1.0),
      (frame.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(corner.dx + arm * x, corner.dy)
          ..lineTo(corner.dx, corner.dy)
          ..lineTo(corner.dx, corner.dy + arm * y),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_CornerPainter old) => false;
}
