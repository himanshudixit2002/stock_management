import 'package:flutter/material.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import 'toy_block.dart';
import 'toy_pen.dart';

/// Somebody's key: their own block as its head, on a brass shaft with six teeth.
///
/// The teeth are their digits. 0 hardly cuts, 9 cuts deepest, so no two keys look
/// alike and new digits make a new key. A digit that is not there yet leaves the
/// place blank, as on a key that is still to be cut.
class ToyKey extends StatelessWidget {
  const ToyKey({
    super.key,
    required this.name,
    this.digits = '',
    this.showDigits = true,
    this.ink = AppTheme.cream,
  });

  final String name;

  /// Up to six. What is missing is not cut yet.
  final String digits;

  /// Stand under the teeth they made.
  final bool showDigits;

  /// The colour of the digits, for the ground the key lies on.
  final Color ink;

  static const int teeth = 6;

  // The drawing: a head of 84, then six teeth 40 apart.
  static const double _width = 344;
  static const double _keyHeight = 104;
  static const double _digitsHeight = 44;
  static const double _firstTooth = 122;
  static const double _step = 39;

  @override
  Widget build(BuildContext context) {
    final height = _keyHeight + (showDigits ? _digitsHeight : 0);
    return Semantics(
      image: true,
      label: showDigits && digits.length == teeth
          ? 'The key of $name. The digits are ${digits.split('').join(', ')}'
          : 'The key of $name',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: AspectRatio(
          aspectRatio: _width / height,
          // Drawn in its own measures and then made to fit. (A LayoutBuilder
          // cannot stand on the pages around sign-in, which ask how high a
          // thing would like to be.)
          child: FittedBox(
            child: SizedBox(
              width: _width,
              height: height,
              child: Stack(
                children: [
                  for (var i = 0; i < teeth; i++)
                    // Each tooth grows by itself, so a digit that is typed is
                    // seen.
                    _Tooth(
                      at: i,
                      digit: i < digits.length ? int.parse(digits[i]) : null,
                    ),
                  const Positioned.fill(
                    child: CustomPaint(painter: _ShaftPainter()),
                  ),
                  Positioned(
                    left: 0,
                    top: 8,
                    // The ring keeps the head apart from any ground, also from
                    // one of its own colour.
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: AppTheme.cream,
                        borderRadius: BorderRadius.circular(26),
                      ),
                      child: LetterBlock(name, size: 80),
                    ),
                  ),
                  if (showDigits)
                    for (final (i, digit) in digits.split('').indexed)
                      if (digit.isNotEmpty)
                        Positioned(
                          left: _firstTooth + i * _step - _step / 2,
                          width: _step,
                          top: _keyHeight,
                          height: _digitsHeight,
                          child: FittedBox(
                            child: Text(
                              digit,
                              textScaler: TextScaler.noScaling,
                              style: AppTheme.display(
                                38,
                                color: ink,
                                height: 1.15,
                              ),
                            ),
                          ),
                        ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tooth extends StatelessWidget {
  const _Tooth({required this.at, required this.digit});

  final int at;
  final int? digit;

  @override
  Widget build(BuildContext context) => AnimatedPositioned(
    duration: reduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 220),
    curve: Curves.easeOutBack,
    left: ToyKey._firstTooth + at * ToyKey._step - 13,
    width: 26,
    top: 58,
    height: digit == null ? 0 : 20 + digit! * 2.7,
    child: const DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.marigoldDeep,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(5)),
      ),
    ),
  );
}

class _ShaftPainter extends CustomPainter {
  const _ShaftPainter();

  @override
  void paint(Canvas canvas, Size size) => ToyPen(canvas)
    // The darker foot first, as under everything that is made of wood.
    ..rect(70, 40, 270, 27, AppTheme.marigoldDeep, 12)
    ..rect(70, 36, 270, 25, AppTheme.marigold, 12)
    ..rect(86, 28, 14, 46, AppTheme.marigoldDeep, 5)
    ..rect(86, 26, 14, 43, AppTheme.marigold, 5)
    // A line of light along it.
    ..rect(110, 42, 218, 4, const Color(0xFFFFD27F), 2);

  @override
  bool shouldRepaint(_ShaftPainter old) => false;
}

/// A cream tag with a name on it, hanging on a string.
class KeyTagBoard extends StatelessWidget {
  const KeyTagBoard({super.key, required this.name, this.line = ''});

  final String name;

  /// What they do, or whose shop it is.
  final String line;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: const _StringPainter(),
    child: Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Container(
        padding: const EdgeInsets.fromLTRB(40, 10, 18, 11),
        decoration: BoxDecoration(
          color: AppTheme.cream,
          borderRadius: BorderRadius.circular(14),
          border: const Border(
            bottom: BorderSide(color: AppTheme.creamShade, width: 4),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.display(25, color: AppTheme.toyInk, height: 1.15),
            ),
            if (line.isNotEmpty)
              Text(
                line,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF4C6A72),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// From the hole in the tag down to the head of the key.
class _StringPainter extends CustomPainter {
  const _StringPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final hole = Offset(22, (size.height - 18) / 2);
    ToyPen(canvas)
      ..dot(hole.dx, hole.dy, 7, AppTheme.marigoldDeep)
      ..dot(hole.dx, hole.dy, 4, AppTheme.peacock)
      ..line(
        'M${hole.dx} ${hole.dy}C${hole.dx - 22} ${hole.dy + 30} '
        '${hole.dx + 16} ${size.height - 22} ${hole.dx + 18} ${size.height + 11}',
        AppTheme.rani,
        3.5,
      );
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_StringPainter old) => false;
}
