import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../models/khata_model.dart';
import '../../utils/khata.dart';
import '../../utils/khata_words.dart';

/// The paints of the book every shop has under the counter: red cloth with a
/// stitch along the edge, lined paper, red lines beside the amounts, a blue pen.
///
/// The same by day and by night. Paper stays paper.
abstract final class KhataPaint {
  static const cloth = Color(0xFF9C2A2C);
  static const clothFoot = Color(0xFF74191D);
  static const stitch = Color(0xFFE8C58F);
  static const paper = Color(0xFFFFFAEC);
  static const fold = Color(0xFFF1E6CB);
  static const foldLit = Color(0xFFFFFFFB);
  static const rule = Color(0xFFCBDCE6);
  static const margin = Color(0xFFE0A39C);
  static const ink = Color(0xFF1F2933);
  static const quiet = Color(0xFF52606D);

  /// What they took is written in blue, what they gave in green.
  static const pen = Color(0xFF1D3F8C);
  static const got = Color(0xFF12734B);
  static const cross = Color(0xFFB3243B);
  static const stamp = Color(0xFF5A4391);
}

/// The open book: the cloth cover looks out around the page.
class KhataBook extends StatelessWidget {
  const KhataBook({
    super.key,
    this.head,
    required this.child,
    this.flat = false,
  });

  /// On the cloth above the page: whose khata it is. Left out where a red bar
  /// over the book says it.
  final Widget? head;
  final Widget child;

  /// It hangs from a red bar and goes to both edges of the screen: the upper
  /// corners are square.
  final bool flat;

  /// The cloth on each side of the page.
  static const double side = 9;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: KhataPaint.clothFoot,
      borderRadius: _corners,
    ),
    child: Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: CustomPaint(
        painter: _ClothPainter(flat: flat, hasHead: head != null),
        child: Padding(
          padding: EdgeInsets.fromLTRB(side, flat ? 0 : 9, side, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [?head, child],
          ),
        ),
      ),
    ),
  );

  BorderRadius get _corners => flat
      ? const BorderRadius.vertical(bottom: Radius.circular(16))
      : BorderRadius.circular(16);
}

class _ClothPainter extends CustomPainter {
  const _ClothPainter({required this.flat, required this.hasHead});

  final bool flat;
  final bool hasHead;

  @override
  void paint(Canvas canvas, Size size) {
    const r = Radius.circular(16);
    final top = flat ? Radius.zero : r;
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Offset.zero & size,
        topLeft: top,
        topRight: top,
        bottomLeft: r,
        bottomRight: r,
      ),
      Paint()..color = KhataPaint.cloth,
    );
    final pen = Paint()
      ..color = KhataPaint.stitch.withValues(alpha: .75)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    void run(Offset a, Offset b) {
      final d = b - a;
      final n = (d.distance / 9).floor();
      for (var i = 0; i < n; i++) {
        canvas.drawLine(a + d * ((i + .15) / n), a + d * ((i + .7) / n), pen);
      }
    }

    const m = 4.5;
    run(
      Offset(16, size.height - m - 1),
      Offset(size.width - 16, size.height - m - 1),
    );
    run(Offset(m, flat ? 4 : 16), Offset(m, size.height - 18));
    run(
      Offset(size.width - m, flat ? 4 : 16),
      Offset(size.width - m, size.height - 18),
    );
    if (!flat) run(const Offset(16, m), Offset(size.width - 16, m));
  }

  @override
  bool shouldRepaint(_ClothPainter old) =>
      old.flat != flat || old.hasHead != hasHead;
}

/// A line of stitches along the foot of a red bar.
class StitchedEdge extends StatelessWidget {
  const StitchedEdge({super.key});

  @override
  Widget build(BuildContext context) => const CustomPaint(
    painter: _StitchPainter(),
    size: Size(double.infinity, 6),
  );
}

class _StitchPainter extends CustomPainter {
  const _StitchPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = KhataPaint.stitch.withValues(alpha: .75)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (var x = 5.0; x < size.width - 5; x += 9) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(x + 5, size.height / 2),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_StitchPainter old) => false;
}

/// One page of the book: what they took, what they gave, and what is left running
/// down the side.
class KhataPaper extends StatelessWidget {
  const KhataPaper({
    super.key,
    required this.page,
    required this.words,
    this.khata,
    this.number = 1,
    this.pages = 1,
    this.onLine,
    this.onTurn,
    this.onOldBalance,
    this.waiting = const {},
    this.stamp = KhataStamp.none,
    this.leastRows = 7,
    this.fill = 0,
    this.withHead = true,
    this.now,
  });

  final KhataPage page;
  final KhataWords words;
  final KhataModel? khata;
  final int number;
  final int pages;

  /// Null where nothing can be opened, such as on a picture of the page.
  final void Function(KhataLine line)? onLine;

  /// Turns by one page, -1 back and 1 on.
  final void Function(int by)? onTurn;

  /// On a book that has no old balance yet, the first line asks for it.
  final VoidCallback? onOldBalance;

  /// Slips that are still on this device.
  final Set<String> waiting;
  final KhataStamp stamp;

  /// Empty lines follow the last one, so that a new khata looks like a page
  /// waiting to be written on.
  final int leastRows;

  /// The height the lines have to themselves: the page goes on with empty ones as
  /// far as that, and leaves no half of the screen bare.
  final double fill;

  /// Not where a [KhataHead] stands over the page already.
  final bool withHead;
  final DateTime? now;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = _Columns.of(context, box.maxWidth, page, words);
      final rows = <Widget>[
        if (page.forward case final forward?) _forward(forward, columns),
        if (onOldBalance != null)
          _Row(
            columns: columns,
            title: 'Old balance?',
            detail: 'From your paper book',
            quiet: true,
            onTap: onOldBalance,
            icon: Icons.edit_rounded,
            spoken: 'Write down the old balance from your paper book',
          ),
        for (final line in page.lines) _lineOf(line, columns),
      ];
      return Material(
        color: KhataPaint.paper,
        borderRadius: withHead
            ? BorderRadius.circular(3)
            : const BorderRadius.vertical(bottom: Radius.circular(3)),
        clipBehavior: Clip.antiAlias,
        child: CustomPaint(
          painter: _PaperPainter(columns.stacked ? const [] : columns.edges),
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (withHead) _Head(columns: columns, words: words),
                  _EmptyLines(
                    edges: columns.stacked ? columns.edges : const [],
                    lineHeight: columns.rowHeight,
                    minHeight: math.max(
                      leastRows * columns.rowHeight,
                      fill - _Foot.heightFor(pages, onTurn),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: rows,
                    ),
                  ),
                  _Foot(number: number, pages: pages, onTurn: onTurn),
                ],
              ),
              if (stamp != KhataStamp.none)
                Positioned(
                  right: 18,
                  bottom: 44,
                  child: ClearStamp(pressed: stamp == KhataStamp.now),
                ),
            ],
          ),
        ),
      );
    },
  );

  Widget _forward(int paise, _Columns columns) {
    final agreed = page.isAgreed ? words.agreed(khata, paise, now: now) : '';
    return _Row(
      columns: columns,
      title: 'Brought forward',
      detail: agreed,
      quiet: true,
      left: words.figure(paise),
      below: paise < 0,
      closes: agreed.isNotEmpty,
      spoken: [
        'Brought forward ${words.money(paise)}',
        if (agreed.isNotEmpty) agreed,
      ].join('. '),
    );
  }

  Widget _lineOf(KhataLine line, _Columns columns) {
    final waits = waiting.contains(line.receipt?.id);
    final open = onLine;
    return _Row(
      key: ValueKey((line.kind, line.receipt?.id ?? line.bill?.id, line.at)),
      columns: columns,
      title: words.title(line),
      detail: waits
          ? 'Not sent yet, waits for the internet'
          : words.detail(line, khata: khata, now: now),
      icon: waits ? Icons.schedule_rounded : null,
      gave: line.gave > 0 ? words.figure(line.gave) : '',
      got: line.got > 0 ? words.figure(line.got) : '',
      left: line.struck ? '' : words.figure(line.left),
      below: line.left < 0,
      struck: line.struck,
      quiet: line.kind == KhataLineKind.forward,
      onTap: open == null || line.kind == KhataLineKind.forward
          ? null
          : () => open(line),
      spoken: words.spoken(line, khata: khata),
    );
  }
}

/// How wide the amounts are, and whether they fit beside the words at all.
class _Columns {
  const _Columns({
    required this.amount,
    required this.stacked,
    required this.width,
    required this.scale,
  });

  factory _Columns.of(
    BuildContext context,
    double width,
    KhataPage page,
    KhataWords words,
  ) {
    final scale = MediaQuery.textScalerOf(context).scale(100) / 100;
    var longest = math.max(5, words.figure(page.forward ?? 0).length);
    for (final line in page.lines) {
      for (final paise in [line.gave, line.got, line.left]) {
        longest = math.max(longest, words.figure(paise).length);
      }
    }
    // A figure of these letters is about 7.8 wide at 13.5.
    final wants = (longest * 7.8 + 14) * scale;
    final amount = math.max(width < 420 ? 66.0 : 92.0, wants);
    final stacked = width - 3 * amount < 104 * math.min(scale, 1.4);
    return _Columns(
      amount: stacked ? width / 3 : amount,
      stacked: stacked,
      width: width,
      scale: scale,
    );
  }

  final double amount;

  /// Big letters on a small phone: the amounts go under the words.
  final bool stacked;
  final double width;
  final double scale;

  double get rowHeight => math.max(46, 34 * scale);
  double get head => headFor(scale);
  static double headFor(double scale) => math.max(30, 24 * scale);

  /// Where the red lines run. On whole pixels: between two of them a line is
  /// drawn pale and twice as wide.
  List<double> get edges => [
    if (!stacked) (width - 3 * amount).roundToDouble(),
    (width - 2 * amount).roundToDouble(),
    (width - amount).roundToDouble(),
  ];

  /// [child] with the red lines beside it, where the page itself has none: when
  /// the amounts are under the words, the lines would go through these.
  Widget ruled(Widget child) => stacked
      ? CustomPaint(painter: _PaperPainter(edges), child: child)
      : child;
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter(this.edges);

  final List<double> edges;

  /// The columns of these books are made by folding the paper. Each crease has a
  /// side in the shade and a lit one, and the red pen runs along it.
  static void folds(Canvas canvas, Rect page, List<double> edges) {
    final shade = Paint()..color = KhataPaint.fold;
    final lit = Paint()..color = KhataPaint.foldLit;
    final red = Paint()..color = KhataPaint.margin;
    for (final edge in edges) {
      final x = page.left + edge;
      canvas
        ..drawRect(Rect.fromLTWH(x - 2, page.top, 2, page.height), shade)
        ..drawRect(Rect.fromLTWH(x + 1, page.top, 1, page.height), lit)
        ..drawRect(Rect.fromLTWH(x, page.top, 1, page.height), red);
    }
  }

  @override
  void paint(Canvas canvas, Size size) =>
      folds(canvas, Offset.zero & size, edges);

  @override
  bool shouldRepaint(_PaperPainter old) => !listEquals(old.edges, edges);
}

/// The written lines, and under them empty ones as far as the page goes.
class _EmptyLines extends SingleChildRenderObjectWidget {
  const _EmptyLines({
    required this.lineHeight,
    required this.minHeight,
    required this.edges,
    required super.child,
  });

  final double lineHeight;
  final double minHeight;

  /// The red lines, where the page does not draw them itself.
  final List<double> edges;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEmptyLines(lineHeight, minHeight, edges);

  @override
  void updateRenderObject(BuildContext context, _RenderEmptyLines render) =>
      render
        ..lineHeight = lineHeight
        ..minHeight = minHeight
        ..edges = edges;
}

class _RenderEmptyLines extends RenderProxyBox {
  _RenderEmptyLines(this._lineHeight, this._minHeight, this._edges);

  List<double> _edges;
  set edges(List<double> value) {
    if (listEquals(value, _edges)) return;
    _edges = value;
    markNeedsPaint();
  }

  double _lineHeight;
  set lineHeight(double value) {
    if (value == _lineHeight) return;
    _lineHeight = value;
    markNeedsLayout();
  }

  double _minHeight;
  set minHeight(double value) {
    if (value == _minHeight) return;
    _minHeight = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child!
      ..layout(constraints.copyWith(minHeight: 0), parentUsesSize: true);
    size = constraints.constrain(
      Size(child.size.width, math.max(child.size.height, _minHeight)),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final written = child!.getDryLayout(constraints.copyWith(minHeight: 0));
    return constraints.constrain(
      Size(written.width, math.max(written.height, _minHeight)),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    _PaperPainter.folds(
      context.canvas,
      Rect.fromLTRB(
        offset.dx,
        offset.dy + child!.size.height,
        offset.dx + size.width,
        offset.dy + size.height,
      ),
      _edges,
    );
    final rule = Paint()..color = KhataPaint.rule;
    for (
      var y = child!.size.height + _lineHeight;
      y < size.height;
      y += _lineHeight
    ) {
      context.canvas.drawRect(
        Rect.fromLTWH(offset.dx, offset.dy + y - 1, size.width, 1),
        rule,
      );
    }
  }
}

class _Rule extends StatelessWidget {
  const _Rule({required this.child, this.closes = false});

  final Widget child;

  /// Two red lines instead of a blue one, as under every account that is agreed.
  final bool closes;

  @override
  Widget build(BuildContext context) {
    Widget line(Color color, Widget child) => DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: color)),
      ),
      child: child,
    );
    return closes
        ? line(
            KhataPaint.cross,
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: line(KhataPaint.cross, child),
            ),
          )
        : line(KhataPaint.rule, child);
  }
}

/// The names of the columns on their own, to stay in view over a page that
/// scrolls. Give it the width of the page.
class KhataHead extends StatelessWidget {
  const KhataHead({super.key, required this.page, required this.words});

  final KhataPage page;
  final KhataWords words;

  static double heightOf(BuildContext context) =>
      _Columns.headFor(MediaQuery.textScalerOf(context).scale(100) / 100);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = _Columns.of(context, box.maxWidth, page, words);
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        child: ColoredBox(
          color: KhataPaint.paper,
          child: columns.stacked
              ? _Head(columns: columns, words: words)
              : CustomPaint(
                  painter: _PaperPainter(columns.edges),
                  child: _Head(columns: columns, words: words),
                ),
        ),
      );
    },
  );
}

class _Head extends StatelessWidget {
  const _Head({required this.columns, required this.words});

  final _Columns columns;
  final KhataWords words;

  @override
  Widget build(BuildContext context) {
    Widget name(String text) => SizedBox(
      width: columns.amount,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: KhataPaint.quiet,
            ),
          ),
        ),
      ),
    );
    return ExcludeSemantics(
      child: Container(
        height: columns.head,
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: KhataPaint.margin)),
        ),
        child: columns.ruled(
          Row(
            children: [
              if (!columns.stacked) const Spacer(),
              name(words.gave),
              name(words.got),
              name(words.left),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.columns,
    required this.title,
    required this.spoken,
    this.detail = '',
    this.gave = '',
    this.got = '',
    this.left = '',
    this.below = false,
    this.struck = false,
    this.quiet = false,
    this.closes = false,
    this.icon,
    this.onTap,
  });

  final _Columns columns;
  final String title;
  final String detail;
  final String gave;
  final String got;
  final String left;

  /// The balance is theirs, not ours.
  final bool below;
  final bool struck;
  final bool quiet;

  /// Both agreed on it: a double line under it.
  final bool closes;
  final IconData? icon;
  final VoidCallback? onTap;
  final String spoken;

  TextStyle _strike(TextStyle style) => struck
      ? style.copyWith(
          color: KhataPaint.quiet,
          decoration: TextDecoration.lineThrough,
          decorationColor: KhataPaint.cross,
          decorationThickness: 2,
        )
      : style;

  Widget _figure(String text, Color color) => SizedBox(
    width: columns.amount,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: text.isEmpty
          ? null
          : FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                text,
                style: _strike(
                  TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTheme.tabular,
                    color: color,
                  ),
                ),
              ),
            ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final says = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: _strike(
            TextStyle(
              fontSize: 14,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: quiet ? KhataPaint.quiet : KhataPaint.ink,
            ),
          ),
        ),
        if (detail.isNotEmpty)
          Text.rich(
            TextSpan(
              children: [
                if (icon != null)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(icon, size: 13, color: KhataPaint.quiet),
                    ),
                  ),
                TextSpan(text: detail),
              ],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              height: 1.3,
              color: KhataPaint.quiet,
            ),
          ),
      ],
    );
    final figures = [
      _figure(gave, KhataPaint.pen),
      _figure(got, KhataPaint.got),
      _figure(
        left.isEmpty
            ? ''
            : below
            ? '- $left'
            : left,
        below ? KhataPaint.got : KhataPaint.ink,
      ),
    ];
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: columns.rowHeight),
      child: columns.stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
                  child: says,
                ),
                columns.ruled(
                  Padding(
                    padding: const EdgeInsets.only(top: 3, bottom: 6),
                    child: Row(children: figures),
                  ),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 5, 4, 5),
                    child: says,
                  ),
                ),
                ...figures,
              ],
            ),
    );
    return Semantics(
      label: spoken,
      button: onTap != null,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        splashColor: KhataPaint.stitch.withValues(alpha: .25),
        highlightColor: KhataPaint.stitch.withValues(alpha: .15),
        child: _Rule(closes: closes, child: row),
      ),
    );
  }
}

class _Foot extends StatelessWidget {
  const _Foot({required this.number, required this.pages, this.onTurn});

  static double heightFor(int pages, void Function(int by)? onTurn) =>
      pages <= 1 || onTurn == null ? 14 : 48;

  final int number;
  final int pages;
  final void Function(int by)? onTurn;

  @override
  Widget build(BuildContext context) {
    if (pages <= 1 || onTurn == null) return const SizedBox(height: 14);
    Widget turn(String words, int by, IconData icon, {required bool before}) =>
        TextButton(
          onPressed: () => onTurn!(by),
          style: TextButton.styleFrom(
            foregroundColor: KhataPaint.pen,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 2,
            children: [
              if (before) Icon(icon, size: 18),
              Text(words, style: const TextStyle(fontSize: 13)),
              if (!before) Icon(icon, size: 18),
            ],
          ),
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        number > 1
            ? turn(
                'Page ${number - 1}',
                -1,
                Icons.chevron_left_rounded,
                before: true,
              )
            : const SizedBox(width: 64),
        Text(
          '$number',
          style: const TextStyle(fontSize: 12, color: KhataPaint.quiet),
        ),
        number < pages
            ? turn(
                'Page ${number + 1}',
                1,
                Icons.chevron_right_rounded,
                before: false,
              )
            : const SizedBox(width: 64),
      ],
    );
  }
}

enum KhataStamp {
  none,

  /// It is there when the page opens.
  dry,

  /// It has just been pressed.
  now,
}

/// The rubber stamp on a khata that is paid in full.
class ClearStamp extends StatelessWidget {
  const ClearStamp({super.key, required this.pressed});

  /// It comes down now. Else it has been there for a while.

  final bool pressed;

  @override
  Widget build(BuildContext context) {
    final mark = Transform.rotate(
      angle: -.16,
      child: Opacity(
        opacity: .82,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 5),
          decoration: BoxDecoration(
            border: Border.all(color: KhataPaint.stamp, width: 3),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'CLEAR',
                textScaler: TextScaler.noScaling,
                style: AppTheme.display(24, color: KhataPaint.stamp, height: 1),
              ),
              const Text(
                'चुकता',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: KhataPaint.stamp,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Semantics(
      label: 'All clear',
      excludeSemantics: true,
      child: !pressed || reduceMotion(context)
          ? mark
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeInCubic,
              builder: (_, t, child) => Opacity(
                opacity: math.min(1, t * 2),
                child: Transform.scale(scale: 2.2 - 1.2 * t, child: child),
              ),
              child: mark,
            ),
    );
  }
}
