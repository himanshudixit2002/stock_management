import 'package:flutter/material.dart';

import '../../../config/app_navigation.dart';
import '../../../config/feature_visibility.dart';
import '../../../config/motion.dart';
import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/goods_in.dart';
import '../../../models/product_model.dart';
import '../../../widgets/brand/toy_block.dart';
import '../product_actions.dart';
import 'quick_stock_sheet.dart';

/// What can be done with many products at once.
enum PickAction {
  prices('Change prices', Icons.sell_rounded, AppTheme.warningColor),
  cameIn('Goods came in', Icons.add_box_rounded, AppTheme.successColor),
  labels('Labels', Icons.local_offer_rounded, AppTheme.infoColor),
  together('Change together', Icons.edit_note_rounded, AppTheme.indigoColor),
  share('Share prices', Icons.share_rounded, AppTheme.primaryColor);

  const PickAction(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;

  /// What somebody with these rights may do, the most wanted first.
  static List<PickAction> allowed(
    BuildContext context,
    ProductRights rights,
    List<QuickStockMode> stockModes,
  ) => [
    if (rights.edit &&
        rights.prices &&
        pageIsOpen(context, AppRoutes.changePrices))
      prices,
    if (stockModes.contains(QuickStockMode.came)) cameIn,
    if (rights.labels) labels,
    if (rights.bulk) together,
    if (rights.prices) share,
  ];

  /// Does it with [picked]. True when the ticks have done their work.
  Future<bool> run(BuildContext context, List<ProductModel> picked) async {
    final ids = [for (final p in picked) p.id];
    switch (this) {
      case prices:
        return await context.pushAppRoute(
              AppRoutes.changePrices,
              extra: ids.toSet(),
            ) ==
            true;
      case cameIn:
        await context.pushAppRoute(
          AppRoutes.goodsIn,
          extra: GoodsInStart(productIds: ids),
        );
        return true;
      case labels:
        await context.pushAppRoute(AppRoutes.labelPrint, extra: picked);
        return false;
      case together:
        return await context.pushAppRoute(
              AppRoutes.bulkEdit,
              extra: ids.toSet(),
            ) ==
            true;
      case share:
        sharePrices(context, picked);
        return false;
    }
  }
}

/// The buttons for the picked products, under the thumb. They used to lie at the
/// top, in place of the search, where a hand that holds the phone cannot reach.
class PickBar extends StatelessWidget {
  const PickBar({
    super.key,
    required this.actions,
    required this.picked,
    required this.onRun,
    required this.onOne,
    this.one,
  });

  final List<PickAction> actions;
  final int picked;
  final ValueChanged<PickAction> onRun;

  /// The only one that is picked. "More" can do more with it.
  final ProductModel? one;
  final void Function(ProductModel product, ProductAction action) onOne;

  /// What the list leaves free for it.
  static double heightOf(BuildContext context) =>
      76 + 30 * _letters(context) + 12;

  /// Four buttons have to fit beside each other, whatever the letters.
  static double _letters(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.3);

  @override
  Widget build(BuildContext context) {
    final one = this.one;
    final rights = ProductRights.watch(context);
    final forOne = [
      if (rights.edit) ProductAction.edit,
      if (rights.add) ProductAction.copy,
      ProductAction.favourite,
      if (rights.delete) ProductAction.delete,
    ];
    // Four at most. A menu for a single thing would be a detour.
    final fits = actions.length <= (one == null ? 4 : 3);
    final shown = fits ? actions : actions.take(3).toList();
    final more = fits ? const <PickAction>[] : actions.skip(3).toList();
    final quiet = picked == 0;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppTheme.card(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusXL),
          border: Border.all(color: AppTheme.glassBorderCont(context)),
          boxShadow: AppTheme.neuShadow(context, level: 2),
        ),
        child: AnimatedOpacity(
          opacity: quiet ? .45 : 1,
          duration: kPressDuration,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final action in shown)
                  Expanded(
                    child: _PickButton(
                      icon: action.icon,
                      color: action.color,
                      label: action.label,
                      onTap: quiet ? null : () => onRun(action),
                    ),
                  ),
                if (more.isNotEmpty || one != null)
                  Expanded(
                    child: PopupMenuButton<Object>(
                      tooltip: '',
                      enabled: !quiet,
                      onSelected: (chosen) => switch (chosen) {
                        final PickAction action => onRun(action),
                        final ProductAction action => onOne(one!, action),
                        _ => null,
                      },
                      itemBuilder: (context) => [
                        ...pickMenu(context, more),
                        if (one != null) ...[
                          if (more.isNotEmpty) const PopupMenuDivider(),
                          ...productMenuItems(context, one, forOne),
                        ],
                      ],
                      child: const _PickButton(
                        icon: Icons.more_horiz_rounded,
                        color: AppTheme.violetColor,
                        label: 'More',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lines for the actions that have no button of their own.
List<PopupMenuEntry<PickAction>> pickMenu(
  BuildContext context,
  List<PickAction> actions,
) => [
  for (final action in actions)
    PopupMenuItem(
      value: action,
      child: Row(
        children: [
          Icon(action.icon, size: 20, color: AppTheme.textSec(context)),
          const SizedBox(width: 12),
          Flexible(child: Text(action.label)),
        ],
      ),
    ),
];

class _PickButton extends StatelessWidget {
  const _PickButton({
    required this.icon,
    required this.color,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;

  /// Null also inside a menu button, which takes the tap itself.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final button = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ToyBlock(icon: icon, color: color, size: 40),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.15,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPri(context),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return button;
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          onTap: onTap,
          child: button,
        ),
      ),
    );
  }
}

/// The same on a computer, in the head of the page beside "3 picked".
class PickButtons extends StatelessWidget {
  const PickButtons({
    super.key,
    required this.actions,
    required this.picked,
    required this.onRun,
  });

  final List<PickAction> actions;
  final int picked;
  final ValueChanged<PickAction> onRun;

  static const _gap = 8.0;

  /// The buttons there is room for, and at least one. The rest is behind the
  /// dots, which want room themselves.
  List<PickAction> _thatFit(BuildContext context, double width) {
    final style = Theme.of(context).textTheme.labelLarge;
    final letters = MediaQuery.textScalerOf(context);
    final widths = [
      for (final action in actions)
        _textWidth(action.label, style, letters) + _aroundText + _gap,
    ];
    double sum(int many) => widths.take(many).fold(0, (a, b) => a + b);
    if (sum(actions.length) - _gap <= width) return actions;
    var many = actions.length - 1;
    while (many > 1 && sum(many) + kMinInteractiveDimension > width) {
      many--;
    }
    return actions.take(many).toList();
  }

  /// Icon, the space behind it and the button's own sides.
  static const _aroundText = 19.0 + 8 + 16 + 24;

  static double _textWidth(String text, TextStyle? style, TextScaler letters) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: letters,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width.ceilToDouble();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final shown = _thatFit(context, box.maxWidth);
      final more = actions.skip(shown.length).toList();
      final quiet = picked == 0;
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        spacing: _gap,
        children: [
          for (final (i, action) in shown.indexed)
            i == 0
                ? FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      backgroundColor: AppTheme.marigold,
                      foregroundColor: AppTheme.toyInk,
                    ),
                    onPressed: quiet ? null : () => onRun(action),
                    icon: Icon(action.icon, size: 20),
                    label: Text(action.label),
                  )
                : OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      backgroundColor: AppTheme.card(context),
                    ),
                    onPressed: quiet ? null : () => onRun(action),
                    icon: Icon(action.icon, size: 20),
                    label: Text(action.label),
                  ),
          if (more.isNotEmpty)
            PopupMenuButton<PickAction>(
              tooltip: 'More for these',
              enabled: !quiet,
              onSelected: onRun,
              icon: const Icon(Icons.more_horiz_rounded),
              itemBuilder: (context) => pickMenu(context, more),
            ),
        ],
      );
    },
  );
}
