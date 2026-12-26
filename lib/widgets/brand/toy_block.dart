import 'package:flutter/material.dart';

import '../../config/theme.dart';

/// An icon on a painted wooden block with a darker foot.
///
/// This is how the app draws "a thing you can open". It took the place of thin
/// line icons in pale circles, which every app has and nobody can tell apart at
/// arm's length across a counter: here the colour is most of the picture.
class ToyBlock extends StatelessWidget {
  const ToyBlock({
    super.key,
    required this.icon,
    required this.color,
    this.size = 40,
  });

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final paint = paintFor(color);
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.only(bottom: size * .07),
      decoration: BoxDecoration(
        color: Color.lerp(paint, Colors.black, .22),
        borderRadius: BorderRadius.circular(size * .28),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: paint,
          borderRadius: BorderRadius.circular(size * .28),
        ),
        child: Center(
          child: Icon(icon, size: size * .54, color: inkOn(paint)),
        ),
      ),
    );
  }

  /// The paint for an accent colour. At night the accents are lifted for thin
  /// text; on a whole block those pastels glow, so they go back to the paint.
  static Color paintFor(Color accent) => _paints[accent] ?? accent;

  static final Map<Color, Color> _paints = {
    AppTheme.primaryColor: AppTheme.peacock,
    AppTheme.primaryLight: AppTheme.peacockLit,
    AppTheme.warningColor: AppTheme.marigoldDeep,
    const Color(0xFFFFB27A): AppTheme.marigoldDeep,
    AppTheme.successColor: AppTheme.leaf,
    const Color(0xFF71DDAA): AppTheme.leaf,
    AppTheme.dangerColor: AppTheme.rani,
    const Color(0xFFFF9DA8): AppTheme.rani,
    AppTheme.pinkColor: AppTheme.rani,
    const Color(0xFFFFA6C2): AppTheme.rani,
    const Color(0xFFA5E0E8): AppTheme.accentColor,
    const Color(0xFF90CDEC): AppTheme.infoColor,
    const Color(0xFFC6B0E6): AppTheme.indigoColor,
    const Color(0xFFE0AEDB): AppTheme.violetColor,
    const Color(0xFF86D9E4): AppTheme.cyanColor,
  };

  /// Cream on dark paint, ink on light paint.
  static Color inkOn(Color paint) =>
      paint.computeLuminance() > .3 ? AppTheme.toyInk : AppTheme.cream;
}

/// The first letter of a name on a painted block, as on a child's alphabet
/// blocks. For customers, suppliers, helpers, and products whose name says
/// nothing.
class LetterBlock extends StatelessWidget {
  const LetterBlock(this.name, {super.key, this.size = 40, this.paint});

  final String name;
  final double size;

  /// Without one, each name gets its own colour and keeps it.
  final Color? paint;

  @override
  Widget build(BuildContext context) {
    final trimmed = name.trim();
    final color = ToyBlock.paintFor(paint ?? paintOf(trimmed));
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.only(bottom: size * .07),
        decoration: BoxDecoration(
          color: Color.lerp(color, Colors.black, .22),
          borderRadius: BorderRadius.circular(size * .28),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(size * .28),
          ),
          child: Center(
            child: Text(
              trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase(),
              textScaler: TextScaler.noScaling,
              style: AppTheme.display(
                size * .5,
                color: ToyBlock.inkOn(color),
                height: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _colors = [
    AppTheme.peacock,
    // Leaf and rani, a step darker: a cream letter on them was too weak.
    Color(0xFF17805A),
    Color(0xFFCC2F53),
    AppTheme.indigoColor,
    AppTheme.marigoldDeep,
    AppTheme.violetColor,
    AppTheme.infoColor,
  ];

  /// The same colour for the same name, on every phone and every run.
  static Color paintOf(String name) =>
      _colors[name.toLowerCase().codeUnits.fold(
            7,
            (h, c) => (h * 31 + c) & 0x3fffffff,
          ) %
          _colors.length];
}
