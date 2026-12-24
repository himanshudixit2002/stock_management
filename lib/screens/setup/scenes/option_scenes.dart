import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/shop_options.dart';
import '../../../config/theme.dart';
import 'need_scenes.dart';
import 'scene_kit.dart';

/// The moving picture for a setting, or null when it has none. The bill is not
/// among them: that is the shop's own next bill, not a scene.
SceneBuilder? sceneFor(ShopOption option) => option is NeedOption
    ? needScenes[option.does.id]
    : optionScenes[option.picture];

final Map<OptionPicture, SceneBuilder> optionScenes = {
  OptionPicture.lowStock: _lowStock,
  OptionPicture.units: _units,
  OptionPicture.places: needScenes['locations']!,
  OptionPicture.categories: _categories,
  OptionPicture.alerts: _alerts,
  OptionPicture.textSize: _textSize,
  OptionPicture.theme: _theme,
  OptionPicture.hideAmounts: _hideAmounts,
  OptionPicture.helpers: _helpers,
  OptionPicture.addProducts: _addProducts,
  OptionPicture.discount: _discount,
  OptionPicture.creditDays: _creditDays,
  OptionPicture.roundOff: _roundOff,
};

/// 99.60 on a bill turns into a round 100, and one note pays it.
List<Widget> _roundOff(BuildContext c, Beat b, SceneShop s) {
  final turn = b.at(0.34, 0.52, Curves.easeInOutCubic);
  final paid = b.at(0.66, 0.82, Curves.easeOutBack);
  String money(String amount) => '${s.symbol}$amount';
  return [
    put(
      20,
      14,
      162,
      162,
      MiniPaper(
        children: [
          words(
            c,
            s.name,
            size: 12.5,
            weight: FontWeight.w800,
            align: TextAlign.center,
            color: MiniPaper.ink,
          ),
          const SizedBox(height: 8),
          MiniPaper.line(c, '${s.item(0)} × 2', money('56.00')),
          MiniPaper.line(c, s.item(1), money('43.60')),
          const Spacer(),
          MiniPaper.line(c, 'Rounded', money('0.40'), shown: turn),
          const SizedBox(height: 2),
          SizedBox(
            height: 24,
            child: Stack(
              children: [
                // The old amount goes up and out as the round one comes in.
                for (final (amount, shown, dy) in [
                  ('99.60', 1 - turn, -10 * turn),
                  ('100', turn, 10 * (1 - turn)),
                ])
                  Positioned.fill(
                    child: Transform.translate(
                      offset: Offset(0, dy),
                      child: MiniPaper.line(
                        c,
                        'To pay',
                        money(amount),
                        strong: true,
                        shown: shown,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
    put(
      200,
      54,
      102,
      46,
      pop(
        paid,
        MiniCard(
          color: AppTheme.success(c).withValues(alpha: 0.16),
          edge: AppTheme.success(c),
          child: Center(
            child: words(
              c,
              money('100'),
              size: 17,
              weight: FontWeight.w800,
              color: AppTheme.success(c),
            ),
          ),
        ),
      ),
    ),
    put(192, 112, 118, 26, enter(paid, const MiniTag('No small change'))),
  ];
}

List<Widget> _lowStock(BuildContext c, Beat b, SceneShop s) {
  final left = b.count(24, 10, 0.06, 0.52).round();
  final low = left <= 10;
  return [
    put(
      14,
      18,
      292,
      78,
      MiniCard(
        edge: low ? AppTheme.warning(c) : null,
        child: Column(
          children: [
            MiniRow(
              title: s.item(0),
              end: '$left left',
              endColor: low ? AppTheme.warning(c) : AppTheme.success(c),
            ),
            const Spacer(),
            Stack(
              clipBehavior: Clip.none,
              children: [
                MiniBar(
                  left / 24,
                  height: 9,
                  color: low ? AppTheme.warning(c) : AppTheme.success(c),
                ),
                // The limit.
                Positioned(
                  left: 270 * 10 / 24,
                  top: -4,
                  child: Container(
                    width: 2,
                    height: 17,
                    color: AppTheme.textSec(c),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    ),
    put(
      40,
      116,
      240,
      44,
      enter(
        b.at(0.58, 0.72, Curves.easeOutBack),
        MiniCard(
          child: MiniRow(
            icon: Icons.notifications_active_rounded,
            color: AppTheme.warning(c),
            title: 'Buy more ${s.item(0)}',
          ),
        ),
        from: const Offset(0, 24),
      ),
    ),
  ];
}

List<Widget> _units(BuildContext c, Beat b, SceneShop s) {
  const rows = [
    ('Rice', '25', 'kg', Icons.grain_rounded, 0.06),
    ('Milk', '12', 'pack', Icons.water_drop_rounded, 0.26),
    ('Eggs', '4', 'dozen', Icons.egg_rounded, 0.46),
  ];
  return [
    for (final (i, (name, n, unit, icon, start)) in rows.indexed)
      put(
        14,
        16.0 + i * 54,
        292,
        46,
        MiniCard(
          child: Row(
            children: [
              MiniIcon(icon, size: 26),
              const SizedBox(width: 9),
              Expanded(child: words(c, name, size: 13)),
              words(c, n, size: 17, weight: FontWeight.w800),
              const SizedBox(width: 6),
              SizedBox(
                width: 66,
                child: pop(
                  b.at(start, start + 0.14, Curves.easeOutBack),
                  MiniTag(unit, color: AppTheme.primaryText(c)),
                ),
              ),
            ],
          ),
        ),
      ),
  ];
}

List<Widget> _categories(BuildContext c, Beat b, SceneShop s) {
  final sort = b.at(0.2, 0.6, Curves.easeInOutCubic);
  // Six things lying about, which then go to their own column.
  const from = [
    Offset(30, 30), Offset(150, 84), Offset(236, 24), //
    Offset(84, 110), Offset(196, 122), Offset(262, 92),
  ];
  const group = [0, 1, 2, 1, 0, 2];
  const icons = [
    Icons.cookie_rounded, Icons.local_drink_rounded, Icons.soap_rounded, //
    Icons.coffee_rounded,
    Icons.bakery_dining_rounded,
    Icons.clean_hands_rounded,
  ];
  final colors = [AppTheme.warning(c), AppTheme.info(c), AppTheme.violet(c)];
  const names = ['Snacks', 'Drinks', 'Soap'];
  final seen = [0, 0, 0];
  return [
    for (var g = 0; g < 3; g++)
      put(
        14.0 + g * 98,
        16,
        94,
        158,
        Opacity(
          opacity: b.at(0.24, 0.42),
          child: MiniCard(
            child: Align(
              alignment: Alignment.topCenter,
              child: words(c, names[g], color: colors[g]),
            ),
          ),
        ),
      ),
    for (var i = 0; i < 6; i++)
      () {
        final g = group[i];
        final to = Offset(42.0 + g * 98, 52.0 + seen[g]++ * 54);
        final at = Offset.lerp(from[i], to, sort)!;
        return put(
          at.dx,
          at.dy,
          38,
          38,
          Transform.rotate(
            angle: (1 - sort) * (i.isEven ? 0.2 : -0.2),
            child: MiniIcon(icons[i], size: 38, color: colors[g]),
          ),
        );
      }(),
  ];
}

List<Widget> _alerts(BuildContext c, Beat b, SceneShop s) {
  final down = b.at(0.2, 0.38, Curves.easeOutBack);
  final second = b.at(0.52, 0.7, Curves.easeOutBack);
  return [
    put(
      70,
      16,
      180,
      190,
      DecoratedBox(
        decoration: BoxDecoration(
          color: AppTheme.surface(c),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppTheme.dividerStrongC(c), width: 3),
        ),
        child: Align(
          alignment: const Alignment(0, -0.9),
          child: words(c, '10:42', size: 13, weight: FontWeight.w800),
        ),
      ),
    ),
    put(
      40,
      48,
      240,
      46,
      enter(
        down,
        MiniCard(
          edge: AppTheme.warning(c),
          child: MiniRow(
            icon: Icons.trending_down_rounded,
            color: AppTheme.warning(c),
            title: 'Only 5 ${s.item(0)} left',
          ),
        ),
        from: const Offset(0, -34),
      ),
    ),
    put(
      40,
      102,
      240,
      46,
      enter(
        second,
        MiniCard(
          edge: AppTheme.info(c),
          child: MiniRow(
            icon: Icons.receipt_long_rounded,
            color: AppTheme.info(c),
            title: '${SceneShop.customer}\'s bill is late',
          ),
        ),
        from: const Offset(0, -34),
      ),
    ),
  ];
}

List<Widget> _textSize(BuildContext c, Beat b, SceneShop s) {
  final size = b.count(13, 25, 0.16, 0.8);
  return [
    put(
      20,
      20,
      280,
      110,
      MiniCard(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            words(c, s.item(0), size: size, align: TextAlign.center),
            const SizedBox(height: 4),
            words(
              c,
              s.money(s.price(0)),
              size: size * 1.2,
              weight: FontWeight.w800,
              align: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
    put(
      60,
      146,
      200,
      22,
      Row(
        children: [
          words(c, 'A', size: 12),
          const SizedBox(width: 10),
          Expanded(child: MiniBar((size - 13) / 12)),
          const SizedBox(width: 10),
          words(c, 'A', size: 20, weight: FontWeight.w800),
        ],
      ),
    ),
  ];
}

List<Widget> _theme(BuildContext c, Beat b, SceneShop s) {
  final wipe = b.at(0.2, 0.7, Curves.easeInOut);
  Widget half(
    Color back,
    Color card,
    Color text,
    IconData icon, {
    bool right = false,
  }) => ColoredBox(
    color: back,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        // Each half has its words on its own side.
        crossAxisAlignment: right
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Icon(icon, color: text, size: 26),
          const SizedBox(height: 10),
          for (var i = 0; i < 3; i++)
            Container(
              height: 28,
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: right ? Alignment.centerRight : Alignment.centerLeft,
              decoration: BoxDecoration(
                color: card,
                borderRadius: BorderRadius.circular(8),
              ),
              child: words(c, s.item(i), color: text),
            ),
        ],
      ),
    ),
  );
  return [
    Positioned.fill(
      child: half(
        AppTheme.backgroundColor,
        Colors.white,
        AppTheme.textPrimary,
        Icons.light_mode_rounded,
      ),
    ),
    Positioned.fill(
      child: ClipRect(
        clipper: _RightPart(1 - wipe * 0.5),
        child: half(
          const Color(0xFF0C2830),
          const Color(0xFF17404B),
          const Color(0xFFEAF6F6),
          Icons.dark_mode_rounded,
          right: true,
        ),
      ),
    ),
  ];
}

class _RightPart extends CustomClipper<Rect> {
  const _RightPart(this.from);
  final double from;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(size.width * from, 0, size.width, size.height);

  @override
  bool shouldReclip(_RightPart old) => old.from != from;
}

List<Widget> _hideAmounts(BuildContext c, Beat b, SceneShop s) {
  final hidden = b.past(0.45);
  String show(num v) => hidden ? '•••••' : s.money(v);
  return [
    put(
      14,
      18,
      292,
      96,
      MiniCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                words(c, 'Sold today', color: AppTheme.textSec(c)),
                const Spacer(),
                Icon(
                  hidden
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                  size: 20,
                  color: AppTheme.primary(c),
                ),
              ],
            ),
            words(c, show(8420), size: 26, weight: FontWeight.w800),
            const Spacer(),
            words(c, 'Profit ${show(1300)}', color: AppTheme.textSec(c)),
          ],
        ),
      ),
    ),
    put(266, 24, 32, 32, Finger(tapAt(b, 0.36, 0.52))),
    put(
      40,
      130,
      240,
      36,
      pop(
        b.at(0.6, 0.74),
        const MiniTag(
          'Customers cannot see it',
          icon: Icons.visibility_off_rounded,
        ),
      ),
    ),
  ];
}

List<Widget> _helpers(BuildContext c, Beat b, SceneShop s) {
  Widget may(String what, bool ok, double start) => Opacity(
    opacity: b.at(start, start + 0.1),
    child: Row(
      children: [
        Icon(
          ok ? Icons.check_circle_rounded : Icons.remove_circle_rounded,
          size: 16,
          color: ok ? AppTheme.success(c) : AppTheme.textTer(c),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: words(
            c,
            what,
            color: ok ? AppTheme.textPri(c) : AppTheme.textTer(c),
          ),
        ),
      ],
    ),
  );
  Widget face(String name, String role, Color color) => Column(
    children: [
      CircleAvatar(
        radius: 24,
        backgroundColor: color,
        child: words(
          c,
          name[0],
          size: 20,
          weight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
      const SizedBox(height: 5),
      words(c, name, size: 13),
      words(c, role, size: 11, color: AppTheme.textSec(c)),
    ],
  );
  return [
    put(14, 48, 80, 100, face('You', 'Owner', AppTheme.primaryDark)),
    put(
      94,
      48,
      80,
      100,
      enter(
        b.at(0.08, 0.24, Curves.easeOutBack),
        face('Asha', 'Helper', AppTheme.violetColor),
        from: const Offset(30, 0),
      ),
    ),
    put(
      184,
      22,
      124,
      146,
      Opacity(
        opacity: b.at(0.26, 0.36),
        child: MiniCard(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              may('Sell', true, 0.34),
              may('Add stock', true, 0.46),
              may('See profit', false, 0.58),
              may('Delete bills', false, 0.7),
            ],
          ),
        ),
      ),
    ),
  ];
}

List<Widget> _addProducts(BuildContext c, Beat b, SceneShop s) {
  final pan = b.at(0.04, 0.72, Curves.linear);
  final found = [0.24, 0.44, 0.64];
  return [
    put(
      14,
      16,
      150,
      158,
      ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: ColoredBox(
          color: const Color(0xFF16313A),
          child: Stack(
            children: [
              for (var row = 0; row < 2; row++) ...[
                for (var i = 0; i < 6; i++)
                  Positioned(
                    left: 18.0 + i * 48 - pan * 130,
                    top: 24.0 + row * 62,
                    child: Container(
                      width: 34,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppTheme.chartRampLight[(i + row * 2) % 8],
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 67.0 + row * 62,
                  child: const SizedBox(
                    height: 4,
                    child: ColoredBox(color: Color(0xFF3E5E68)),
                  ),
                ),
              ],
              Positioned(
                right: 8,
                top: 8,
                child: Icon(
                  Icons.fiber_manual_record_rounded,
                  size: 12,
                  color: const Color(0xFFE5484D).withValues(
                    alpha: b.t >= 1 ? 1 : 0.5 + 0.5 * math.sin(b.t * 40).abs(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    for (var i = 0; i < 3; i++)
      put(
        176,
        16.0 + i * 54,
        130,
        48,
        enter(
          b.at(found[i], found[i] + 0.12),
          MiniCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                words(c, s.item(i)),
                words(
                  c,
                  s.money(s.price(i)),
                  size: 11,
                  color: AppTheme.textSec(c),
                ),
              ],
            ),
          ),
          from: const Offset(-24, 0),
        ),
      ),
  ];
}

List<Widget> _discount(BuildContext c, Beat b, SceneShop s) {
  final asked = b.count(0, 15, 0.1, 0.42).round();
  final tooMuch = asked > 10;
  return [
    put(
      14,
      16,
      292,
      44,
      MiniCard(
        child: MiniRow(
          icon: Icons.person_rounded,
          color: AppTheme.violet(c),
          title: 'Asha gives a discount',
          end: '$asked%',
          endColor: tooMuch ? AppTheme.danger(c) : AppTheme.success(c),
        ),
      ),
    ),
    put(
      28,
      78,
      264,
      14,
      MiniBar(
        asked / 20,
        height: 10,
        color: tooMuch ? AppTheme.danger(c) : AppTheme.success(c),
      ),
    ),
    // Her limit.
    put(159, 72, 2, 22, ColoredBox(color: AppTheme.textSec(c))),
    put(
      120,
      94,
      80,
      18,
      words(
        c,
        'limit 10%',
        size: 10.5,
        align: TextAlign.center,
        color: AppTheme.textSec(c),
      ),
    ),
    put(
      40,
      128,
      240,
      42,
      enter(
        b.at(0.56, 0.7, Curves.easeOutBack),
        MiniCard(
          edge: AppTheme.warning(c),
          child: MiniRow(
            icon: Icons.shield_rounded,
            color: AppTheme.warning(c),
            title: 'She has to ask you first',
          ),
        ),
      ),
    ),
  ];
}

List<Widget> _creditDays(BuildContext c, Beat b, SceneShop s) {
  final day = b.count(1, 16, 0.08, 0.68).floor();
  final late = day > 15;
  return [
    put(
      14,
      14,
      180,
      162,
      MiniCard(
        child: Column(
          children: [
            for (var week = 0; week < 3; week++)
              Expanded(
                child: Row(
                  children: [
                    for (var d = 1; d <= 6; d++)
                      () {
                        final n = week * 6 + d;
                        final on = n <= day;
                        return Expanded(
                          child: Center(
                            child: Container(
                              width: 23,
                              height: 23,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: !on
                                    ? null
                                    : n > 15
                                    ? AppTheme.dangerColor
                                    : AppTheme.primary(
                                        c,
                                      ).withValues(alpha: 0.2),
                                border: n == 15
                                    ? Border.all(
                                        color: AppTheme.warning(c),
                                        width: 2,
                                      )
                                    : null,
                              ),
                              child: words(
                                c,
                                '$n',
                                size: 10.5,
                                color: on && n > 15 ? Colors.white : null,
                              ),
                            ),
                          ),
                        );
                      }(),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
    put(
      204,
      36,
      102,
      110,
      MiniCard(
        edge: late ? AppTheme.danger(c) : null,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const MiniIcon(Icons.person_rounded, size: 28),
            const SizedBox(height: 6),
            words(c, SceneShop.customer),
            words(c, s.money(840), size: 16, weight: FontWeight.w800),
            const SizedBox(height: 4),
            words(
              c,
              late ? 'Late' : '${15 - day} days left',
              size: 11,
              color: late ? AppTheme.danger(c) : AppTheme.textSec(c),
            ),
          ],
        ),
      ),
    ),
  ];
}
