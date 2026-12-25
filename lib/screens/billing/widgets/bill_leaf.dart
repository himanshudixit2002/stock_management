import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/khata/khata_paper.dart' show KhataPaint;
import '../../../widgets/product_visuals.dart';

/// The bill book that lies on every counter: a cardboard back with two staples, a
/// leaf that is torn off along the holes, and the pink copy under it.
///
/// Paper stays paper, by day and by night, as in the khata.
class BillLeaf extends StatelessWidget {
  const BillLeaf({
    super.key,
    required this.children,
    this.title = 'Bill',
    this.end = '',
    this.torn = false,
    this.stamp,
  });

  /// Printed on the cardboard: "Bill", "Delivery slip".
  final String title;

  /// On its right side: the day, or the number.
  final String end;
  final List<Widget> children;

  /// Off the book: without the cardboard, and with a torn upper edge.
  final bool torn;

  /// Pressed on the paper, over whatever stands there.
  final Widget? stamp;

  static const _carbon = Color(0xFFF3CDD0);
  static const _holes = Color(0xFFBFD0CF);

  @override
  Widget build(BuildContext context) {
    final leaf = CustomPaint(
      painter: _LeafPainter(torn: torn),
      child: Padding(
        padding: EdgeInsets.fromLTRB(0, torn ? 16 : 9, 0, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
    final paper = stamp == null
        ? leaf
        : Stack(
            children: [
              leaf,
              Positioned(
                right: 16,
                bottom: 14,
                child: IgnorePointer(child: stamp),
              ),
            ],
          );
    if (torn) return paper;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [_back(context), paper],
    );
  }

  Widget _back(BuildContext context) => CustomPaint(
    painter: const _BackPainter(),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 9, 16, 9),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.display(16, color: Colors.white, height: 1.2),
              ),
            ),
          ),
          if (end.isNotEmpty)
            Text(
              end,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.sceneQuiet,
              ),
            ),
        ],
      ),
    ),
  );
}

/// The cardboard, and the staples that hold the leaves.
class _BackPainter extends CustomPainter {
  const _BackPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const r = Radius.circular(14);
    canvas.drawRRect(
      RRect.fromRectAndCorners(Offset.zero & size, topLeft: r, topRight: r),
      Paint()..color = AppTheme.peacock,
    );
    final wire = Paint()..color = const Color(0xFFD5E2E4);
    for (final at in const [.36, .64]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(size.width * at, size.height - 6),
            width: 20,
            height: 3,
          ),
          const Radius.circular(2),
        ),
        wire,
      );
    }
  }

  @override
  bool shouldRepaint(_BackPainter old) => false;
}

class _LeafPainter extends CustomPainter {
  const _LeafPainter({required this.torn});

  final bool torn;

  @override
  void paint(Canvas canvas, Size size) {
    // The copy looks out below, as in a book where the paper is not cut exactly.
    final copy = RRect.fromLTRBAndCorners(
      3,
      size.height - 20,
      size.width - 3,
      size.height,
      bottomLeft: const Radius.circular(9),
      bottomRight: const Radius.circular(9),
    );
    if (!torn) {
      canvas.drawRRect(copy, Paint()..color = BillLeaf._carbon);
    }
    final sheet = Rect.fromLTRB(0, 0, size.width, size.height - (torn ? 0 : 4));
    const r = 9.0;
    final path = Path();
    if (torn) {
      const tooth = 7.0;
      final n = math.max(1, (size.width / tooth).round());
      final w = size.width / n;
      path.moveTo(0, 3);
      for (var i = 0; i < n; i++) {
        path
          ..lineTo(w * (i + .5), 0)
          ..lineTo(w * (i + 1), 3);
      }
    } else {
      path
        ..moveTo(0, 0)
        ..lineTo(size.width, 0);
    }
    path
      ..lineTo(size.width, sheet.bottom - r)
      ..quadraticBezierTo(
        size.width,
        sheet.bottom,
        size.width - r,
        sheet.bottom,
      )
      ..lineTo(r, sheet.bottom)
      ..quadraticBezierTo(0, sheet.bottom, 0, sheet.bottom - r)
      ..close();
    canvas.drawPath(path, Paint()..color = KhataPaint.paper);
    if (torn) return;
    // The holes it will be torn off along.
    final hole = Paint()..color = BillLeaf._holes;
    for (var x = 8.0; x < size.width - 6; x += 9) {
      canvas.drawCircle(Offset(x, 4), 1.3, hole);
    }
  }

  @override
  bool shouldRepaint(_LeafPainter old) => old.torn != torn;
}

/// A blue line across the paper.
class LeafRule extends StatelessWidget {
  const LeafRule({super.key, this.strong = false});

  final bool strong;

  @override
  Widget build(BuildContext context) => Container(
    height: strong ? 1.6 : 1,
    margin: const EdgeInsets.symmetric(horizontal: 14),
    color: strong ? KhataPaint.pen.withValues(alpha: .55) : KhataPaint.rule,
  );
}

/// One thing on the paper: its picture, how many at what price, what it comes to.
class LeafRow extends StatelessWidget {
  const LeafRow({
    super.key,
    required this.name,
    required this.line,
    required this.amount,
    this.onTap,
    this.isNew = false,
    this.asks = '',
    this.under,
  });

  final String name;

  /// "2 box at ₹96".
  final String line;
  final String amount;
  final VoidCallback? onTap;

  /// Written just now: the pen goes over it.
  final bool isNew;

  /// What is missing on this line: "Write a price".
  final String asks;

  /// A note that belongs to it, with something to press.
  final Widget? under;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Row(
        children: [
          ProductAvatar(look: ProductLook.named(name), size: 38),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: KhataPaint.ink,
                  ),
                ),
                Text(
                  asks.isEmpty ? line : asks,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    fontWeight: asks.isEmpty
                        ? FontWeight.w500
                        : FontWeight.w700,
                    color: asks.isEmpty ? KhataPaint.quiet : KhataPaint.cross,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 116),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                amount,
                style: AppTheme.display(
                  17,
                  weight: FontWeight.w700,
                  color: KhataPaint.pen,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: onTap != null,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              child: _Written(isNew: isNew, child: row),
            ),
          ),
        ),
        if (under case final under?)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: under,
          ),
      ],
    );
  }
}

/// Shows its child from left to right, as a pen would write it.
class _Written extends StatelessWidget {
  const _Written({required this.isNew, required this.child});

  final bool isNew;
  final Widget child;

  @override
  Widget build(BuildContext context) => !isNew || reduceMotion(context)
      ? child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOut,
          builder: (context, t, child) =>
              ClipRect(clipper: _UpTo(t), child: child),
          child: child,
        );
}

class _UpTo extends CustomClipper<Rect> {
  const _UpTo(this.part);

  final double part;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * part, size.height);

  @override
  bool shouldReclip(_UpTo old) => old.part != part;
}

/// "Total ₹845" at the foot of the paper, with what led to it above.
class LeafSum extends StatelessWidget {
  const LeafSum({
    super.key,
    required this.label,
    required this.amount,
    this.strong = false,
    this.ink,
  });

  final String label;
  final String amount;
  final bool strong;

  /// Green for money that came, red for what went back or is still open.
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final name = Text(
      label,
      style: strong
          ? AppTheme.display(18, color: KhataPaint.ink)
          : TextStyle(fontSize: 14, color: ink ?? KhataPaint.quiet),
    );
    final figure = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Text(
        amount,
        style: strong
            ? AppTheme.display(26, color: ink ?? KhataPaint.pen)
            : TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                fontFeatures: AppTheme.tabular,
                color: ink ?? KhataPaint.ink,
              ),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(16, strong ? 8 : 4, 16, 2),
      child: strong
          // Below each other where the letters are large and the sum is long.
          ? OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 12,
              children: [name, figure],
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(flex: 3, child: name),
                const SizedBox(width: 12),
                Flexible(flex: 2, child: figure),
              ],
            ),
    );
  }
}

/// The rubber stamp that says whether a bill is paid. It is what one looks for
/// first on any bill.
class PaidStamp extends StatelessWidget {
  const PaidStamp({
    super.key,
    required this.words,
    required this.isPaid,
    this.line = '',
    this.pressed = false,
    this.ink,
  });

  /// "PAID", "NOT PAID", "₹200 LEFT".
  final String words;

  /// Small below: "in cash", "by 5 Jan".
  final String line;
  final bool isPaid;

  /// It comes down now. Else it has been there for a while.
  final bool pressed;

  /// For a stamp that says nothing about money: "NOT FINISHED".
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final ink = this.ink ?? (isPaid ? KhataPaint.got : KhataPaint.cross);
    final mark = Transform.rotate(
      angle: -.1,
      child: Opacity(
        opacity: .86,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 5, 12, 5),
          decoration: BoxDecoration(
            border: Border.all(color: ink, width: 2.6),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                words,
                textScaler: TextScaler.noScaling,
                style: AppTheme.display(21, color: ink, height: 1.1),
              ),
              if (line.isNotEmpty)
                Text(
                  line,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return !pressed || reduceMotion(context)
        ? mark
        : TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInCubic,
            builder: (_, t, child) => Opacity(
              opacity: math.min(1, t * 2),
              child: Transform.scale(scale: 1.9 - .9 * t, child: child),
            ),
            child: mark,
          );
  }
}
