import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/shop_scan_item.dart';
import '../../../services/shop_scan/shop_scan_controller.dart';
import '../../../widgets/brand/toy_pen.dart';
import '../../../widgets/brand/toys.dart';

/// Wide enough to read a pack on any screen, small enough that forty photos
/// fit in a cheap phone's memory.
const int _decodeWidth = 1000;

Widget _photo(ScanPhoto photo, {BoxFit fit = BoxFit.fill}) => Image.memory(
  photo.bytes,
  fit: fit,
  cacheWidth: _decodeWidth,
  gaplessPlayback: true,
  excludeFromSemantics: true,
  errorBuilder: (_, _, _) => const SizedBox.expand(),
);

/// One product, cut out of the photo it was found in, with enough of the shelf
/// around it to know where it stands.
class PackPicture extends StatelessWidget {
  const PackPicture({
    super.key,
    required this.photo,
    required this.box,
    this.radius = AppTheme.radiusMD,
    this.outline = true,
  });

  /// Null when it was only spoken about, or comes from an earlier visit.
  final ScanPhoto? photo;
  final Rect? box;
  final double radius;
  final bool outline;

  @override
  Widget build(BuildContext context) {
    final photo = this.photo;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: AppTheme.well(context),
        child: photo == null
            ? LayoutBuilder(
                builder: (context, size) => Center(
                  child: Icon(
                    Icons.inventory_2_rounded,
                    size: (size.biggest.shortestSide * 0.42).clamp(18, 72),
                    color: AppTheme.iconMute(context),
                  ),
                ),
              )
            : LayoutBuilder(
                builder: (context, size) =>
                    _cropped(context, photo, size.biggest),
              ),
      ),
    );
  }

  Widget _cropped(BuildContext context, ScanPhoto photo, Size view) {
    if (view.isEmpty || !view.isFinite) return const SizedBox.shrink();
    final whole = box == null;
    final pack = box ?? const Rect.fromLTRB(0, 0, 1, 1);
    final around = whole
        ? pack
        : Rect.fromLTRB(
            math.max(0, pack.left - pack.width * 0.18),
            math.max(0, pack.top - pack.height * 0.12),
            math.min(1, pack.right + pack.width * 0.18),
            math.min(1, pack.bottom + pack.height * 0.12),
          );
    // Height the whole photo is drawn at, so that the pack fits the view and
    // the photo still covers it.
    final fit = math.min(
      view.width / (around.width * photo.aspect),
      view.height / around.height,
    );
    final cover = math.max(view.width / photo.aspect, view.height);
    final height = math.max(fit, cover);
    final width = height * photo.aspect;
    double place(double centre, double full, double room) =>
        (room / 2 - centre * full).clamp(room - full, 0);
    final left = place(around.center.dx, width, view.width);
    final top = place(around.center.dy, height, view.height);

    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned(
          left: left,
          top: top,
          width: width,
          height: height,
          child: _photo(photo),
        ),
        if (!whole && outline)
          Positioned(
            left: left + pack.left * width - 3,
            top: top + pack.top * height - 3,
            width: pack.width * width + 6,
            height: pack.height * height + 6,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 3),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A photo being read: a line passes over it, and each product found is
/// outlined with its name.
class ShelfPicture extends StatefulWidget {
  const ShelfPicture({
    super.key,
    required this.photo,
    required this.sightings,
    required this.isReading,
  });

  final ScanPhoto photo;
  final List<ShopScanItem> sightings;
  final bool isReading;

  @override
  State<ShelfPicture> createState() => _ShelfPictureState();
}

class _ShelfPictureState extends State<ShelfPicture>
    with SingleTickerProviderStateMixin {
  late final AnimationController _beam = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );

  void _run() {
    if (widget.isReading && !reduceMotion(context)) {
      if (!_beam.isAnimating) _beam.repeat(reverse: true);
    } else {
      _beam.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(ShelfPicture old) {
    super.didUpdateWidget(old);
    _run();
  }

  @override
  void dispose() {
    _beam.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final found = [
      for (final i in widget.sightings)
        if (i.photoId == widget.photo.id && i.box != null) i,
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      child: AspectRatio(
        aspectRatio: widget.photo.aspect,
        child: LayoutBuilder(
          builder: (context, size) => Stack(
            fit: StackFit.expand,
            children: [
              _photo(widget.photo),
              AnimatedOpacity(
                opacity: widget.isReading ? 1 : 0,
                duration: const Duration(milliseconds: 300),
                child: RepaintBoundary(
                  child: CustomPaint(painter: _BeamPainter(_beam)),
                ),
              ),
              for (final (n, item) in found.indexed)
                _tag(context, item, n, size.biggest),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tag(BuildContext context, ShopScanItem item, int n, Size size) {
    final box = item.box!;
    final still = reduceMotion(context);
    return Positioned(
      left: box.left * size.width,
      top: box.top * size.height,
      width: box.width * size.width,
      height: box.height * size.height,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(item.id),
        tween: Tween(begin: still ? 1 : 0, end: 1),
        duration: Duration(milliseconds: 260 + math.min(n, 12) * 60),
        curve: const Interval(0.35, 1, curve: Curves.easeOutBack),
        builder: (_, t, child) => Opacity(
          opacity: t.clamp(0, 1),
          child: Transform.scale(scale: 0.8 + 0.2 * t, child: child),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white, width: 2.5),
          ),
          child: Align(
            alignment: Alignment.bottomLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: const BoxDecoration(
                color: AppTheme.toyInk,
                borderRadius: BorderRadius.only(
                  topRight: Radius.circular(6),
                  bottomLeft: Radius.circular(5),
                ),
              ),
              child: Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BeamPainter extends CustomPainter {
  _BeamPainter(this.at) : super(repaint: at);

  final Animation<double> at;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0x3D001A22),
    );
    final y = size.height * Curves.easeInOut.transform(at.value);
    canvas.drawRect(
      Rect.fromLTWH(0, y - 2, size.width, 4),
      Paint()..color = AppTheme.marigold,
    );
  }

  @override
  bool shouldRepaint(_BeamPainter old) => old.at != at;
}

/// What this does, without a word: a phone passes along a shelf and each
/// packet gets its price and count.
class ShelfDemo extends StatefulWidget {
  const ShelfDemo({super.key, this.height = 168});

  final double height;

  @override
  State<ShelfDemo> createState() => _ShelfDemoState();
}

class _ShelfDemoState extends State<ShelfDemo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _time
        ..stop()
        ..value = 0.8;
    } else if (!_time.isAnimating) {
      _time.repeat();
    }
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(
          painter: _DemoPainter(
            _time,
            board: AppTheme.isDark(context)
                ? AppTheme.peacockLit
                : AppTheme.peacock,
            phone: AppTheme.isDark(context) ? AppTheme.cream : AppTheme.toyInk,
          ),
        ),
      ),
    ),
  );
}

class _DemoPainter extends CustomPainter {
  _DemoPainter(this.time, {required this.board, required this.phone})
    : super(repaint: time);

  final Animation<double> time;
  final Color board, phone;

  /// What stands on the shelf, and what is said about it.
  static const _packs = [
    ('biscuit', '₹10', '24'),
    ('oil', '₹165', '12'),
    ('soap', '₹45', '36'),
    ('atta', '₹260', '6'),
    ('chai', '₹140', '18'),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = time.value;
    final width = math.min(size.width, 460.0);
    final left = (size.width - width) / 2;
    final floor = size.height * 0.88;
    final slot = width / _packs.length;
    // The phone crosses in the first two thirds, then everything rests.
    final walk = Curves.easeInOut.transform((t / 0.68).clamp(0, 1));
    final eye = left - slot * 0.4 + walk * (width + slot * 0.8);
    final fade = t > 0.93 ? (1 - t) / 0.07 : math.min(1.0, t / 0.04);
    // One scale for all of them, so a sack is bigger than a bar of soap.
    final scale = math.min(slot * 0.88 / 112, size.height * 0.58 / 138);

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, floor, width, 9),
        const Radius.circular(4.5),
      ),
      Paint()..color = board,
    );

    for (final (n, pack) in _packs.indexed) {
      final (id, price, count) = pack;
      final toy = toys[id]!;
      final fit = math.min(scale, slot * 0.92 / toy.width);
      final centre = left + slot * (n + 0.5);
      final high = toy.height * fit;
      canvas
        ..save()
        ..translate(centre - toy.width * fit / 2, floor - high)
        ..scale(fit);
      toy.draw(ToyPen(canvas));
      canvas.restore();

      // Its tag drops in once the phone has passed.
      final seen = ((eye - centre) / (slot * 0.9)).clamp(0.0, 1.0);
      if (seen <= 0) continue;
      final pop = Curves.easeOutBack.transform(seen);
      final alpha = (seen * fade).clamp(0.0, 1.0);
      final label = Rect.fromCenter(
        center: Offset.zero,
        width: math.min(slot * 0.96, 82),
        height: 25,
      );
      canvas
        ..save()
        ..translate(centre, floor - high - 19 * pop - 2)
        ..scale(0.6 + 0.4 * pop)
        ..drawRRect(
          RRect.fromRectAndRadius(label, const Radius.circular(7)),
          Paint()..color = Colors.white.withValues(alpha: alpha),
        );
      _text(canvas, price, AppTheme.toyInk, alpha, -label.width * 0.2);
      _text(canvas, '×$count', _count, alpha, label.width * 0.27);
      canvas.restore();
    }

    if (t < 0.72) {
      final alpha = (fade * ((0.72 - t) / 0.05).clamp(0, 1)).toDouble();
      _phone(canvas, Offset(eye, floor - size.height * 0.33), size, alpha);
    }
  }

  static const _count = Color(0xFF456770);

  void _phone(Canvas canvas, Offset at, Size size, double alpha) {
    final high = size.height * 0.7, wide = high * 0.56;
    final frame = Rect.fromCenter(center: at, width: wide, height: high);
    final round = RRect.fromRectAndRadius(frame, const Radius.circular(16));
    canvas
      ..drawRRect(
        round,
        Paint()..color = Colors.white.withValues(alpha: 0.22 * alpha),
      )
      ..drawRRect(
        round,
        Paint()
          ..color = phone.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6,
      )
      ..drawCircle(
        Offset(at.dx, frame.bottom - 13),
        5,
        Paint()..color = const Color(0xFFD93A5E).withValues(alpha: alpha),
      );
  }

  void _text(Canvas canvas, String text, Color colour, double alpha, double x) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: AppTheme.fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: colour.withValues(alpha: alpha),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter
      ..paint(canvas, Offset(x - painter.width / 2, -painter.height / 2))
      ..dispose();
  }

  @override
  bool shouldRepaint(_DemoPainter old) =>
      old.time != time || old.board != board || old.phone != phone;
}

/// Paper bits thrown up once, for a job done.
class Celebration extends StatefulWidget {
  const Celebration({super.key});

  @override
  State<Celebration> createState() => _CelebrationState();
}

class _CelebrationState extends State<Celebration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  bool _thrown = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_thrown || reduceMotion(context)) return;
    _thrown = true;
    _time.forward();
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: CustomPaint(painter: _PaperPainter(_time), size: Size.infinite),
    ),
  );
}

class _PaperPainter extends CustomPainter {
  _PaperPainter(this.time) : super(repaint: time);

  final Animation<double> time;

  static final _bits = () {
    final random = math.Random(7);
    const colours = [
      AppTheme.marigold,
      Color(0xFFF07F0E),
      Color(0xFF1F9D6B),
      Color(0xFFD93A5E),
      Color(0xFF6CC4DE),
    ];
    return [
      for (var i = 0; i < 70; i++)
        (
          angle: -math.pi / 2 + (random.nextDouble() - 0.5) * 2.1,
          speed: 0.55 + random.nextDouble() * 0.75,
          spin: (random.nextDouble() - 0.5) * 16,
          size: 5 + random.nextDouble() * 6,
          colour: colours[i % colours.length],
        ),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    if (t <= 0 || t >= 1) return;
    final from = Offset(size.width / 2, size.height * 0.42);
    final reach = math.min(size.width, 620.0) * 0.75;
    for (final bit in _bits) {
      final far = bit.speed * reach * t;
      canvas
        ..save()
        ..translate(
          from.dx + math.cos(bit.angle) * far,
          from.dy + math.sin(bit.angle) * far + 1.15 * reach * t * t,
        )
        ..rotate(bit.spin * t)
        ..drawRect(
          Rect.fromCenter(
            center: Offset.zero,
            width: bit.size,
            height: bit.size * 0.55,
          ),
          Paint()
            ..color = bit.colour.withValues(alpha: math.min(1, (1 - t) * 2.4)),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_PaperPainter old) => false;
}
