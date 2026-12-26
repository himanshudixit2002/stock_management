import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../guide/ways.dart';
import 'guide_layer.dart';

/// Chiku's speech bubble.
///
/// The only thing of him that takes a touch while he works. It never covers what
/// it is about.
class GuideSay extends StatelessWidget {
  const GuideSay({
    super.key,
    required this.text,
    this.it = '',
    this.more,
    this.count,
    this.stop,
    this.onStop,
    this.action,
    this.onAction,
    this.target,
    this.others = const [],
  });

  /// `{it}` in it is written bold: the words that are on the button.
  final String text;
  final String it;

  /// A smaller line under it.
  final String? more;

  /// "2 of 5".
  final String? count;
  final String? stop;
  final VoidCallback? onStop;
  final String? action;
  final VoidCallback? onAction;

  /// What it is about, on the whole screen. It has a point towards it, but not when
  /// one of the [others] is in between: that would look like the one to press.
  final Rect? target;
  final List<Rect> others;

  @override
  Widget build(BuildContext context) {
    final words = TextStyle(
      fontSize: 16,
      height: 1.35,
      color: AppTheme.textPri(context),
    );
    final small = TextStyle(
      fontSize: 14,
      height: 1.35,
      color: AppTheme.textSec(context),
    );
    final parts = text.split('{it}');
    final row = count != null || onStop != null || action != null;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      // A tap on it is no tap away from the box somebody writes in.
      child: TextFieldTapRegion(
        child: Builder(
          builder: (context) => CustomPaint(
            painter: _Bubble(
              AppTheme.card(context),
              shadow: !AppTheme.isDark(context),
              edge: AppTheme.isDark(context)
                  ? AppTheme.dividerStrongC(context)
                  : null,
              target: target,
              others: others,
              here: () {
                final it = context.findRenderObject();
                if (it is! RenderBox || !it.attached) return null;
                final layer = GuideLayer.of(context)?.box;
                return it.localToGlobal(Offset.zero, ancestor: layer);
              },
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, row ? 4 : 13),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // A screen reader says what he says. The words and the mark have
                    // to be on the same thing, or it stays silent.
                    Semantics(
                      container: true,
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(
                            TextSpan(
                              children: [
                                for (final (i, part) in parts.indexed) ...[
                                  if (i > 0)
                                    TextSpan(
                                      text: it,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  TextSpan(text: part),
                                ],
                              ],
                            ),
                            style: words,
                          ),
                          if (more case final more?)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(more, style: small),
                            ),
                        ],
                      ),
                    ),
                    if (row)
                      Row(
                        children: [
                          if (count case final count?)
                            Text(count, style: small),
                          const Spacer(),
                          if (onStop != null)
                            _Quiet(stop ?? '', onTap: onStop!),
                          if (onAction != null) ...[
                            const SizedBox(width: 6),
                            _Quiet(
                              action ?? '',
                              onTap: onAction!,
                              strong: true,
                            ),
                          ],
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A button that leaves the cursor where it is.
class _Quiet extends StatelessWidget {
  const _Quiet(this.label, {required this.onTap, this.strong = false});

  final String label;
  final VoidCallback onTap;
  final bool strong;

  @override
  Widget build(BuildContext context) => ExcludeFocus(
    child: strong
        ? FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(64, 44),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              backgroundColor: AppTheme.marigold,
              foregroundColor: AppTheme.toyInk,
            ),
            onPressed: onTap,
            child: Text(label),
          )
        : TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(56, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              foregroundColor: AppTheme.textSec(context),
            ),
            onPressed: onTap,
            child: Text(label),
          ),
  );
}

/// Round, flat, and with a point towards what it is about.
class _Bubble extends CustomPainter {
  _Bubble(
    this.color, {
    required this.shadow,
    required this.edge,
    required this.target,
    required this.others,
    required this.here,
  });

  final Color color;
  final bool shadow;
  final Color? edge;
  final Rect? target;
  final List<Rect> others;

  /// Where the bubble stands, measured as [target] is.
  final Offset? Function() here;

  @override
  void paint(Canvas canvas, Size size) {
    final body = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(AppTheme.radiusLG),
        ),
      );
    var shape = body;
    if ((target, here()) case (final to?, final at?)) {
      final here = at & size;
      final below = here.center.dy > to.center.dy;
      final x = to.center.dx.clamp(here.left + 22, here.right - 22) - here.left;
      final y = below ? 0.0 : size.height, out = below ? -9.0 : 9.0;
      final between = Rect.fromLTRB(
        here.left + x - 6,
        below ? to.bottom : here.bottom,
        here.left + x + 6,
        below ? here.top : to.top,
      );
      if (between.height <= 0 || !others.any(between.overlaps)) {
        shape = Path.combine(
          PathOperation.union,
          body,
          Path()
            ..moveTo(x - 10, y)
            ..quadraticBezierTo(x - 1, y + out * .4, x, y + out)
            ..quadraticBezierTo(x + 1, y + out * .4, x + 10, y)
            ..close(),
        );
      }
    }
    if (shadow) canvas.drawShadow(shape, const Color(0x8007333F), 5, true);
    canvas.drawPath(shape, Paint()..color = color);
    if (edge case final edge?) {
      canvas.drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = edge,
      );
    }
  }

  @override
  bool shouldRepaint(_Bubble old) =>
      old.color != color ||
      old.target != target ||
      old.edge != edge ||
      !identical(old.others, others);
}

/// Puts the bubble where [placeSay] says.
class SayPlace extends SingleChildLayoutDelegate {
  const SayPlace({
    required this.target,
    required this.pet,
    required this.room,
    this.over = false,
    this.found,
    this.others = const [],
  });

  final Rect target;
  final Rect pet;
  final Rect room;
  final bool over;
  final Rect? found;
  final List<Rect> others;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: (room.width - 16).clamp(120, 300),
        maxHeight: room.height,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) => placeSay(
    target: target,
    say: childSize,
    pet: pet,
    room: room,
    over: over,
    found: found,
    others: others,
  ).box.topLeft;

  @override
  bool shouldRelayout(SayPlace old) =>
      old.target != target ||
      old.pet != pet ||
      old.room != room ||
      old.over != over ||
      old.found != found ||
      !identical(old.others, others);
}
