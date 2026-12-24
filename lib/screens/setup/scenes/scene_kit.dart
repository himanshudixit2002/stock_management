import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../utils/currency.dart';

/// The parts every preview is drawn with.
///
/// A preview shows what a feature is to somebody who has never used the app:
/// a few seconds of it, small, with their own products in it. They are drawn in
/// code rather than filmed, so they follow the theme, stay sharp, weigh nothing
/// and never show an old screen.
///
/// Every scene is laid out on the same [SceneStage.size] and scaled to fit.

/// What the shop in a preview is called and sells.
class SceneShop {
  const SceneShop({
    required this.name,
    required this.items,
    this.symbol = Money.fallbackSymbol,
  });

  final String name;

  /// Three things it sells, with their prices.
  final List<(String, double)> items;
  final String symbol;

  /// A customer, the same one all through.
  static const customer = 'Ravi';

  String item(int i) => items[i % items.length].$1;
  double price(int i) => items[i % items.length].$2;
  String money(num value) =>
      Money.withSymbol(symbol, value.round(), decimals: 0);

  /// [own] products first, then things a shop of [kind] usually sells.
  factory SceneShop.of({
    required String kind,
    required String name,
    List<(String, double)> own = const [],
    String symbol = Money.fallbackSymbol,
  }) {
    final seen = <String>{};
    // Many a shop has its own Tata Salt, and calls it "Tata Salt 1kg".
    bool isNew(String item) {
      final name = item.trim().toLowerCase();
      if (seen.any((s) => s.startsWith(name) || name.startsWith(s))) {
        return false;
      }
      return seen.add(name);
    }

    return SceneShop(
      name: name.trim().isEmpty ? 'Your shop' : name.trim(),
      items: [
        ...own.where((item) => seen.add(item.$1.trim().toLowerCase())),
        for (final item in [...?_usual[kind], ..._usual['other']!])
          if (isNew(item.$1)) item,
      ].take(3).toList(),
      symbol: symbol,
    );
  }

  static const Map<String, List<(String, double)>> _usual = {
    'kirana': [('Tata Salt', 28), ('Parle-G', 10), ('Amul Milk', 34)],
    'pharmacy': [('Crocin', 30), ('Cough syrup', 95), ('Bandage', 45)],
    'hardware': [('Cement bag', 380), ('PVC pipe', 210), ('Wall paint', 640)],
    'general_retail': [
      ('Water bottle', 120),
      ('Torch', 150),
      ('Umbrella', 280),
    ],
    'electronics': [('Phone cover', 199), ('Charger', 450), ('Earphones', 699)],
    'garments': [('Cotton shirt', 650), ('Jeans', 1200), ('Kurta', 890)],
    'food': [('Veg thali', 140), ('Masala chai', 20), ('Samosa', 15)],
    'wholesale': [
      ('Rice 25 kg', 1350),
      ('Sugar 50 kg', 2100),
      ('Oil 15 L', 1900),
    ],
    'manufacturing': [
      ('Steel rack', 2400),
      ('Side table', 1100),
      ('Shelf', 780),
    ],
    'auto_parts': [
      ('Brake pad', 520),
      ('Engine oil', 480),
      ('Bike tyre', 1450),
    ],
    'repair_service': [('Screen', 1800), ('Battery', 950), ('Charger', 350)],
    'beauty': [('Face cream', 240), ('Lipstick', 320), ('Shampoo', 180)],
    'stationery': [('Notebook', 60), ('Pen pack', 50), ('Story book', 199)],
    'agri': [('Urea bag', 270), ('Wheat seeds', 850), ('Cattle feed', 1150)],
    'jewellery': [('Silver ring', 1200), ('Watch', 2499), ('Earrings', 850)],
    'furniture': [
      ('Office chair', 4200),
      ('Lamp', 950),
      ('Coffee table', 5600),
    ],
    'warehouse': [('Carton A', 400), ('Carton B', 560), ('Pallet', 1200)],
    'online': [('Mobile stand', 249), ('LED light', 399), ('Desk mat', 349)],
    'other': [('Tata Salt', 28), ('Notebook', 60), ('Water bottle', 120)],
  };
}

/// Where a scene is in its few seconds, from 0 to 1.
class Beat {
  const Beat(this.t);

  final double t;

  /// How far something that happens between [from] and [to] has got.
  double at(double from, double to, [Curve curve = Curves.easeOutCubic]) =>
      curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  bool past(double moment) => t >= moment;

  /// A number on its way from [a] to [b].
  double count(num a, num b, double from, double to) =>
      a + (b - a) * at(from, to, Curves.easeInOut);
}

typedef SceneBuilder =
    List<Widget> Function(BuildContext context, Beat beat, SceneShop shop);

enum ScenePlay {
  /// Plays again and again: the one being looked at.
  loop,

  /// Plays once and rests on its last picture.
  once,

  /// Only its last picture.
  still,
}

/// A scene, playing or at rest.
///
/// It always ends on the picture that says the most, which is what is shown
/// when it does not play, and to anyone who has turned movement off.
class SceneStage extends StatefulWidget {
  const SceneStage({
    super.key,
    required this.scene,
    required this.shop,
    required this.label,
    this.play = ScenePlay.loop,
    this.radius = AppTheme.radiusMD,
  });

  final SceneBuilder scene;
  final SceneShop shop;

  /// What it shows, for somebody who cannot see it.
  final String label;
  final ScenePlay play;
  final double radius;

  static const Size size = Size(320, 190);

  /// Long enough to follow, and then a rest on the last picture.
  static const Duration length = Duration(milliseconds: 4200);
  static const Duration rest = Duration(milliseconds: 2200);

  @override
  State<SceneStage> createState() => _SceneStageState();
}

class _SceneStageState extends State<SceneStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: SceneStage.length + SceneStage.rest,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) _begin();
  }

  @override
  void didUpdateWidget(SceneStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.play != widget.play || oldWidget.scene != widget.scene) {
      _begin();
    }
  }

  void _begin() {
    _started = true;
    final still = widget.play == ScenePlay.still || reduceMotion(context);
    if (still) {
      _time
        ..stop()
        ..value = 1;
    } else if (widget.play == ScenePlay.loop) {
      _time.repeat();
    } else if (_time.value == 0 || !_time.isAnimating) {
      _time.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: widget.label,
    child: ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.radius),
        child: ColoredBox(
          color: AppTheme.isDark(context)
              ? AppTheme.well(context)
              : AppTheme.primaryTint(context),
          child: AspectRatio(
            aspectRatio: SceneStage.size.aspectRatio,
            child: FittedBox(
              child: SizedBox.fromSize(
                size: SceneStage.size,
                // A picture of words, not words: it keeps its own size.
                child: MediaQuery.withNoTextScaling(
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _time,
                      builder: (context, _) {
                        final whole =
                            _time.value *
                            _time.duration!.inMilliseconds /
                            SceneStage.length.inMilliseconds;
                        return Stack(
                          clipBehavior: Clip.none,
                          children: widget.scene(
                            context,
                            Beat(whole.clamp(0.0, 1.0)),
                            widget.shop,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

// -----------------------------------------------------------------------------
// Props
// -----------------------------------------------------------------------------

/// Puts [child] at a place on the stage.
Widget put(double x, double y, double w, double h, Widget child) =>
    Positioned(left: x, top: y, width: w, height: h, child: child);

/// Comes in from [from], fading, as [amount] goes from 0 to 1.
Widget enter(
  double amount,
  Widget child, {
  Offset from = const Offset(0, 10),
}) => Opacity(
  opacity: amount.clamp(0.0, 1.0),
  child: Transform.translate(offset: from * (1 - amount), child: child),
);

/// Pops up to size as [amount] goes from 0 to 1.
Widget pop(double amount, Widget child) => Opacity(
  opacity: amount.clamp(0.0, 1.0),
  child: Transform.scale(scale: 0.7 + 0.3 * amount, child: child),
);

Text words(
  BuildContext context,
  String text, {
  double size = 11.5,
  FontWeight weight = FontWeight.w600,
  Color? color,
  TextAlign align = TextAlign.left,
  int lines = 1,
}) => Text(
  text,
  maxLines: lines,
  overflow: TextOverflow.ellipsis,
  textAlign: align,
  style: TextStyle(
    fontFamily: AppTheme.fontFamily,
    fontSize: size,
    height: 1.25,
    fontWeight: weight,
    fontFeatures: AppTheme.tabular,
    decoration: TextDecoration.none,
    color: color ?? AppTheme.textPri(context),
  ),
);

/// A piece of the app's own screen.
class MiniCard extends StatelessWidget {
  const MiniCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    this.color,
    this.edge,
    this.radius = 10,
  });

  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final Color? edge;
  final double radius;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color ?? AppTheme.surface(context),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: edge ?? AppTheme.dividerC(context),
        width: edge == null ? 1 : 1.6,
      ),
    ),
    child: Padding(padding: padding, child: child),
  );
}

/// A line: a small picture, a name, and something at the end.
class MiniRow extends StatelessWidget {
  const MiniRow({
    super.key,
    required this.title,
    this.icon = Icons.inventory_2_rounded,
    this.color,
    this.end,
    this.endColor,
    this.endWidget,
  });

  final String title;
  final IconData icon;
  final Color? color;
  final String? end;
  final Color? endColor;
  final Widget? endWidget;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? AppTheme.primary(context);
    return Row(
      children: [
        MiniIcon(icon, color: accent),
        const SizedBox(width: 7),
        Expanded(child: words(context, title)),
        if (end case final end?)
          words(context, end, color: endColor, weight: FontWeight.w700),
        ?endWidget,
      ],
    );
  }
}

class MiniIcon extends StatelessWidget {
  const MiniIcon(this.icon, {super.key, this.color, this.size = 20});

  final IconData icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? AppTheme.primary(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, size: size * 0.62, color: accent),
    );
  }
}

/// A few words on a colour: "Paid", "3 days left".
class MiniTag extends StatelessWidget {
  const MiniTag(this.text, {super.key, this.color, this.icon});

  final String text;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? AppTheme.success(context);
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            accent.withValues(alpha: 0.18),
            AppTheme.surface(context),
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon case final icon?) ...[
              Icon(icon, size: 12, color: accent),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: words(
                context,
                text,
                size: 11,
                weight: FontWeight.w700,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A button of the app. [press] from 0 to 1 and back is a tap on it.
class MiniButton extends StatelessWidget {
  const MiniButton(
    this.text, {
    super.key,
    this.press = 0,
    this.color,
    this.quiet = false,
  });

  final String text;
  final double press;
  final Color? color;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? AppTheme.primary(context);
    return Transform.scale(
      scale: 1 - 0.06 * press,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: quiet
              ? AppTheme.surface(context)
              : Color.lerp(accent, Colors.black, 0.14 * press),
          borderRadius: BorderRadius.circular(9),
          border: quiet ? Border.all(color: AppTheme.dividerC(context)) : null,
        ),
        child: words(
          context,
          text,
          weight: FontWeight.w700,
          color: quiet
              ? AppTheme.textSec(context)
              // The brand colour is light in dark mode; red is not.
              : accent.computeLuminance() > 0.35
              ? AppTheme.bg(context)
              : Colors.white,
        ),
      ),
    );
  }
}

/// The tap of a finger between [from] and [to]: down, and up again.
double tapAt(Beat b, double from, double to) {
  final middle = (from + to) / 2;
  return b.t < middle ? b.at(from, middle) : 1 - b.at(middle, to);
}

/// The ring a finger leaves where it taps.
class Finger extends StatelessWidget {
  const Finger(this.amount, {super.key});

  /// 0 before and after, 1 while it is down.
  final double amount;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: Container(
        width: 26 - 6 * amount,
        height: 26 - 6 * amount,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppTheme.textPri(context).withValues(alpha: 0.22 * amount),
          border: Border.all(
            width: 1.5,
            color: AppTheme.textPri(context).withValues(alpha: 0.45 * amount),
          ),
        ),
      ),
    ),
  );
}

/// A bill on paper. Paper stays paper in dark mode.
class MiniPaper extends StatelessWidget {
  const MiniPaper({super.key, required this.children});

  final List<Widget> children;

  static const Color ink = Color(0xFF1F2933);
  static const Color quiet = Color(0xFF52606D);

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xFFFFFEFB),
      borderRadius: BorderRadius.circular(4),
      boxShadow: const [
        BoxShadow(
          color: Color(0x26000000),
          blurRadius: 10,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  static Widget line(
    BuildContext context,
    String a,
    String b, {
    bool strong = false,
    double shown = 1,
  }) => Opacity(
    opacity: shown.clamp(0.0, 1.0),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.6),
      child: Row(
        children: [
          Expanded(
            child: words(
              context,
              a,
              size: strong ? 12 : 10.5,
              weight: strong ? FontWeight.w800 : FontWeight.w500,
              color: strong ? ink : quiet,
            ),
          ),
          words(
            context,
            b,
            size: strong ? 12 : 10.5,
            weight: strong ? FontWeight.w800 : FontWeight.w600,
            color: ink,
          ),
        ],
      ),
    ),
  );
}

/// A bar that fills up.
class MiniBar extends StatelessWidget {
  const MiniBar(this.amount, {super.key, this.color, this.height = 7});

  final double amount;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(height),
    child: SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: AppTheme.dividerC(context)),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: amount.clamp(0.0, 1.0),
            child: ColoredBox(color: color ?? AppTheme.primary(context)),
          ),
        ],
      ),
    ),
  );
}

/// A message on the phone.
class MiniBubble extends StatelessWidget {
  const MiniBubble(this.text, {super.key, this.color, this.mine = false});

  final String text;
  final Color? color;
  final bool mine;

  @override
  Widget build(BuildContext context) => Align(
    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color ?? AppTheme.surface(context),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(12),
          topRight: const Radius.circular(12),
          bottomLeft: Radius.circular(mine ? 12 : 3),
          bottomRight: Radius.circular(mine ? 3 : 12),
        ),
        border: Border.all(color: AppTheme.dividerC(context)),
      ),
      child: words(context, text, lines: 2),
    ),
  );
}
