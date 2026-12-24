import 'package:flutter/material.dart';

import '../../../config/feature_map.dart';
import '../../../config/home_actions.dart';
import '../../../config/motion.dart';
import '../../../config/need_guides.dart';
import '../../../config/shop_options.dart';
import '../../../config/theme.dart';
import '../../../services/home_look.dart';
import '../../../services/shop_settings.dart';
import '../../../utils/currency.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../billing/widgets/bill_preview.dart';
import '../scenes/option_scenes.dart';
import '../scenes/scene_kit.dart';

/// The shop as the pictures show it: its own name and things.
SceneShop sceneShopOf(ShopSettings s) => SceneShop.of(
  kind: s.settings.shopType,
  name: s.bill.businessName,
  own: [for (final p in s.pricedProducts(3)) (p.name, p.sellingPrice)],
  symbol: Money.symbolOrFallback(s.bill.currencySymbol),
);

/// The picture that goes with [option]: a scene, or the shop's own next bill.
/// Null when it has none.
Widget? pictureOf(
  ShopOption option,
  ShopSettings s, {
  ScenePlay play = ScenePlay.loop,
}) {
  if (option.picture == OptionPicture.bill) {
    return BillPreview(
      settings: s.bill,
      products: s.pricedProducts(2),
      // Something this kind of shop sells.
      sample: sceneShopOf(s).items.first,
    );
  }
  final scene = sceneFor(option);
  if (scene == null) return null;
  return SceneStage(
    scene: scene,
    shop: sceneShopOf(s),
    label: option is NeedOption ? option.guide.what : option.title,
    play: play,
  );
}

/// Where a screen is, as a tiny phone with the way lit up, and in words.
class WhereLine extends StatelessWidget {
  const WhereLine(this.where, {super.key, this.lead = 'Where it is'});

  final WhereItIs where;
  final String lead;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$lead: ${where.said}',
    excludeSemantics: true,
    child: Row(
      children: [
        _TinyPhone(where),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                lead,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textSec(context),
                ),
              ),
              const SizedBox(height: 2),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final (i, step) in where.path.indexed) ...[
                    if (i > 0)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: AppTheme.iconMute(context),
                      ),
                    Text(
                      step,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.4,
                        fontWeight: i == where.path.length - 1
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// A phone the size of a thumb: the tab at the bottom, then the tile above.
class _TinyPhone extends StatelessWidget {
  const _TinyPhone(this.where);

  final WhereItIs where;

  @override
  Widget build(BuildContext context) {
    final lit = AppTheme.primary(context);
    final quiet = AppTheme.dividerStrongC(context);
    Widget phone(double t) {
      // The tab first, then the thing itself.
      final tab = (t * 2).clamp(0.0, 1.0);
      final tile = (t * 2 - 1).clamp(0.0, 1.0);
      return Container(
        width: 40,
        height: 62,
        padding: const EdgeInsets.fromLTRB(5, 7, 5, 5),
        decoration: BoxDecoration(
          color: AppTheme.surface(context),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: quiet, width: 1.6),
        ),
        child: Column(
          children: [
            for (var row = 0; row < 3; row++)
              Expanded(
                child: Row(
                  children: [
                    for (var col = 0; col < 2; col++)
                      Expanded(
                        child: Container(
                          margin: const EdgeInsets.all(1.5),
                          decoration: BoxDecoration(
                            color: row == 1 && col == 0
                                ? Color.lerp(AppTheme.well(context), lit, tile)
                                : AppTheme.well(context),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final place in AppTab.values)
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: place == where.tab
                          ? Color.lerp(quiet, lit, tab)
                          : quiet,
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    if (reduceMotion(context)) return phone(1);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1100),
      builder: (context, t, _) => phone(t),
    );
  }
}

/// The shop's own Home, small, growing as things are turned on.
///
/// This is the part owners understand at once: every "yes" puts a button on
/// the phone in front of them.
class HomePreview extends StatelessWidget {
  const HomePreview({
    super.key,
    required this.look,
    required this.sells,
    required this.shop,
    this.width = 220,
  });

  final HomeLook look;

  /// Whether bills are made here, and so there is a day's sale to show.
  final bool sells;
  final SceneShop shop;
  final double width;

  static const Size _size = Size(240, 470);

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    final actions = look.shortcuts;
    final tools = look.tools;
    Widget arrive(String key, Widget child) => AnimatedSwitcher(
      duration: still ? Duration.zero : const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, t) => FadeTransition(
        opacity: t.drive(CurveTween(curve: const Interval(0, 0.6))),
        child: ScaleTransition(
          scale: Tween(begin: 0.8, end: 1.0).animate(t),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(key), child: child),
    );

    return Semantics(
      image: true,
      label:
          'Your Home: ${[for (final a in actions) a.label, for (final t in tools) t.label].join(', ')}',
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          child: AspectRatio(
            aspectRatio: _size.aspectRatio,
            child: FittedBox(
              child: SizedBox.fromSize(
                size: _size,
                child: MediaQuery.withNoTextScaling(
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: AppTheme.bg(context),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: AppTheme.isDark(context)
                            ? AppTheme.dividerStrongC(context)
                            : AppTheme.primaryDark,
                        width: 5,
                      ),
                    ),
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        words(
                          context,
                          shop.name,
                          size: 15,
                          weight: FontWeight.w800,
                        ),
                        const SizedBox(height: 8),
                        if (sells)
                          MiniCard(
                            child: Row(
                              children: [
                                words(
                                  context,
                                  'Sold today',
                                  color: AppTheme.textSec(context),
                                ),
                                const Spacer(),
                                words(
                                  context,
                                  shop.money(0),
                                  size: 15,
                                  weight: FontWeight.w800,
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 8),
                        for (var row = 0; row < 2; row++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              children: [
                                for (var col = 0; col < 3; col++)
                                  Expanded(
                                    child: SizedBox(
                                      height: 64,
                                      child: () {
                                        final i = row * 3 + col;
                                        if (i >= actions.length) {
                                          return const SizedBox.shrink();
                                        }
                                        return arrive(
                                          actions[i].id,
                                          _Shortcut(actions[i]),
                                        );
                                      }(),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 6),
                        words(
                          context,
                          'Your tools',
                          size: 12,
                          color: AppTheme.textSec(context),
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: ClipRect(
                            child: SingleChildScrollView(
                              physics: const NeverScrollableScrollPhysics(),
                              child: Column(
                                spacing: 4,
                                children: [
                                  // Five of them fill the space to the line.
                                  for (final (i, tool) in tools.take(5).indexed)
                                    SizedBox(
                                      height: 31,
                                      child: arrive(
                                        i == 4 && tools.length > 5
                                            ? 'more'
                                            : tool.id,
                                        MiniCard(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 5,
                                          ),
                                          child: i == 4 && tools.length > 5
                                              ? MiniRow(
                                                  icon: Icons.apps_rounded,
                                                  title:
                                                      'and ${tools.length - 4}'
                                                      ' more',
                                                )
                                              : MiniRow(
                                                  icon: tool.icon,
                                                  color:
                                                      FeatureMap.categoryColor(
                                                        tool.category,
                                                        context,
                                                      ),
                                                  title: tool.label,
                                                ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            for (final (i, icon) in const [
                              Icons.home_rounded,
                              Icons.inventory_2_outlined,
                              Icons.bar_chart_rounded,
                              Icons.settings_outlined,
                            ].indexed)
                              Icon(
                                icon,
                                size: 19,
                                color: i == 0
                                    ? AppTheme.primary(context)
                                    : AppTheme.textTer(context),
                              ),
                          ],
                        ),
                      ],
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
}

class _Shortcut extends StatelessWidget {
  const _Shortcut(this.action);

  final HomeAction action;

  /// As on the real Home: a painted block standing on a board.
  @override
  Widget build(BuildContext context) => Column(
    children: [
      ToyBlock(
        icon: action.icon,
        color: action.gradient.colors.first,
        size: 38,
      ),
      Container(height: 6, color: AppTheme.dividerStrongC(context)),
      const SizedBox(height: 3),
      words(context, action.label, size: 9.5, align: TextAlign.center),
    ],
  );
}
