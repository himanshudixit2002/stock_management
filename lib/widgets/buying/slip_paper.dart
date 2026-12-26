import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../brand/toy_pen.dart';

/// The paints of a slip from the pad on the counter: the same paper, lines and
/// pen as the khata. By day and by night, for paper stays paper.
abstract final class SlipPaint {
  static const paper = Color(0xFFFFFAEC);
  static const fold = Color(0xFFEBDDBD);
  static const rule = Color(0xFFCBDCE6);
  static const margin = Color(0xFFE0A39C);
  static const ink = Color(0xFF1F2933);
  static const quiet = Color(0xFF52606D);

  /// What is asked for is written in blue.
  static const pen = Color(0xFF1D3F8C);
  static const asked = Color(0xFF5A4391);
  static const came = Color(0xFF12734B);
  static const crossed = Color(0xFFB3243B);

  /// Not all of it, or dearer than last time.
  static const fewer = Color(0xFF8A4600);

  /// Behind a line that somebody has to look at.
  static const look = Color(0xFFFFEFC2);
}

/// A slip of paper, torn off the pad at the bottom. With a clip it hangs, as the
/// lists for suppliers do beside the counter.
class SlipPaper extends StatelessWidget {
  const SlipPaper({
    super.key,
    required this.child,
    this.seed = 0,
    this.clip = true,
    this.chosen = false,
    this.onTap,
    this.semanticLabel,
  });

  final Widget child;

  /// Each slip is torn in its own way, and always in the same one.
  final int seed;
  final bool clip;

  /// Drawn with a line around it: it is the one that is open.
  final bool chosen;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final tear = _Tear(seed);
    final sheet = CustomPaint(
      painter: _PaperPainter(tear),
      foregroundPainter: chosen ? _EdgePainter(tear) : null,
      child: ClipPath(
        clipper: tear,
        // What stands on paper is written for a light ground, also at night.
        child: Theme(
          data: AppTheme.lightTheme,
          child: Material(
            type: MaterialType.transparency,
            textStyle: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: SlipPaint.ink),
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.only(top: clip ? 12 : 0, bottom: 6),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      container: true,
      button: onTap != null,
      label: semanticLabel,
      child: Padding(
        padding: EdgeInsets.only(top: clip ? 14 : 0, bottom: 4),
        child: clip
            ? Stack(
                clipBehavior: Clip.none,
                children: [
                  sheet,
                  const Positioned(
                    top: -14,
                    left: 0,
                    right: 0,
                    child: Center(child: _Clip()),
                  ),
                ],
              )
            : sheet,
      ),
    );
  }
}

/// Where the paper was torn.
class _Tear extends CustomClipper<Path> {
  const _Tear(this.seed);

  final int seed;

  static const double _corner = 5;
  static const double _depth = 5;

  @override
  Path getClip(Size size) {
    final random = math.Random(seed);
    final path = Path()
      ..moveTo(0, _corner)
      ..quadraticBezierTo(0, 0, _corner, 0)
      ..lineTo(size.width - _corner, 0)
      ..quadraticBezierTo(size.width, 0, size.width, _corner)
      ..lineTo(size.width, size.height - _depth);
    var x = size.width;
    while (x > 0) {
      x = math.max(0, x - 6 - random.nextDouble() * 9);
      path.lineTo(x, size.height - random.nextDouble() * _depth);
    }
    return path..close();
  }

  @override
  bool shouldReclip(_Tear old) => old.seed != seed;
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter(this.tear);

  final _Tear tear;

  @override
  void paint(Canvas canvas, Size size) {
    final sheet = tear.getClip(size);
    canvas
      ..drawPath(
        sheet.shift(const Offset(0, 3)),
        Paint()..color = SlipPaint.fold,
      )
      ..drawPath(sheet, Paint()..color = SlipPaint.paper);
  }

  @override
  bool shouldRepaint(_PaperPainter old) => old.tear.seed != tear.seed;
}

class _EdgePainter extends CustomPainter {
  const _EdgePainter(this.tear);

  final _Tear tear;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    tear.getClip(size),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeJoin = StrokeJoin.round
      ..color = AppTheme.peacockLit,
  );

  @override
  bool shouldRepaint(_EdgePainter old) => old.tear.seed != tear.seed;
}

/// The clip that holds a slip.
class _Clip extends StatelessWidget {
  const _Clip();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: const Size(52, 32),
      painter: _ClipPainter(night: AppTheme.isDark(context)),
    ),
  );
}

class _ClipPainter extends CustomPainter {
  const _ClipPainter({required this.night});

  final bool night;

  @override
  void paint(Canvas canvas, Size size) {
    final body = night ? AppTheme.peacockLit : AppTheme.peacock;
    ToyPen(canvas)
      ..line(
        'M18 15C13 1 39 1 34 15',
        night ? AppTheme.creamShade : AppTheme.iconMuted,
        3.2,
      )
      ..path(
        'M9 13h34l4 13c1 3-1 6-4 6H9c-3 0-5-3-4-6z',
        night ? AppTheme.peacock : AppTheme.peacockDeep,
      )
      ..path('M9 11h34l4 12c1 3-1 5-4 5H9c-3 0-5-2-4-5z', body)
      ..line(
        'M12 17h28',
        night ? AppTheme.primaryLight : AppTheme.peacockLit,
        2.4,
      );
  }

  @override
  bool shouldRepaint(_ClipPainter old) => old.night != night;
}

/// The lines of a slip, one under the other, with the red line that keeps the
/// numbers apart.
class SlipLines extends StatelessWidget {
  const SlipLines({super.key, required this.children});

  final List<Widget> children;

  /// Room for the numbers, left of the red line.
  static double marginOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(13).clamp(13, 22) * 2 + 8;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _MarginPainter(marginOf(context)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    ),
  );
}

class _MarginPainter extends CustomPainter {
  const _MarginPainter(this.x);

  final double x;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(x, 0, 1.2, size.height),
      Paint()..color = SlipPaint.margin,
    );
  }

  @override
  bool shouldRepaint(_MarginPainter old) => old.x != x;
}

/// One ruled line: its number, and what stands on it.
class SlipLine extends StatelessWidget {
  const SlipLine({
    super.key,
    this.number,
    required this.child,
    this.height = 44,
    this.onTap,
    this.color,
  });

  /// Nothing for a line that is not sent.
  final int? number;
  final Widget child;
  final double height;
  final VoidCallback? onTap;

  /// Behind it, where it stands out from the others.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final margin = SlipLines.marginOf(context);
    return InkWell(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          border: const Border(bottom: BorderSide(color: SlipPaint.rule)),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: Row(
            children: [
              SizedBox(
                width: margin,
                child: number == null
                    ? null
                    : Text(
                        '$number',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppTheme.tabular,
                          color: SlipPaint.quiet,
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(child: child),
              const SizedBox(width: 14),
            ],
          ),
        ),
      ),
    );
  }
}

/// A rubber stamp on a slip: `ASKED` and the day under it.
///
/// [press] lets it come down once, when it was just now.
class SlipStamp extends StatefulWidget {
  const SlipStamp({
    super.key,
    required this.word,
    this.day = '',
    this.color = SlipPaint.asked,
    this.press = false,
  });

  final String word;
  final String day;
  final Color color;
  final bool press;

  @override
  State<SlipStamp> createState() => _SlipStampState();
}

class _SlipStampState extends State<SlipStamp>
    with SingleTickerProviderStateMixin {
  late final AnimationController _down = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: widget.press ? 0 : 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_down.value > 0 || _down.isAnimating) return;
    reduceMotion(context) ? _down.value = 1 : _down.forward();
  }

  @override
  void dispose() {
    _down.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = AppTheme.display(16, color: widget.color, height: 1.05);
    return Semantics(
      label: '${widget.word} ${widget.day}'.trim(),
      excludeSemantics: true,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _down,
          builder: (context, child) => Opacity(
            opacity: (_down.value * 2.5).clamp(0, 1),
            child: Transform.rotate(
              angle: -.11,
              child: Transform.scale(
                scale: 1 + (1 - Curves.easeInCubic.transform(_down.value)) * .7,
                child: child,
              ),
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: widget.color, width: 2.4),
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            ),
            child: Padding(
              padding: const EdgeInsets.all(2.5),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: widget.color),
                  borderRadius: BorderRadius.circular(AppTheme.radiusXS),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(9, 5, 9, 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(widget.word.toUpperCase(), style: style),
                      if (widget.day.isNotEmpty)
                        Text(
                          widget.day.toUpperCase(),
                          style: style.copyWith(fontSize: 12),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
