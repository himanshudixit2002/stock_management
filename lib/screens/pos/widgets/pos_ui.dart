import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../utils/currency.dart';

/// Widths the counter changes shape at. Measured on the space it is given, not
/// on the screen, so a split window gets the layout that fits it.
class PosLayout {
  const PosLayout._();

  /// Below this the bill does not fit beside the products.
  static const double twoPane = 700;

  /// From here the categories get a column of their own.
  static const double withRail = 1100;
}

/// Money as the counter shows it: whole rupees without the empty decimals.
String shortMoney(String symbol, double value) => Money.withSymbol(
  symbol,
  value,
  decimals: (value - value.roundToDouble()).abs() < 0.005 ? 0 : 2,
);

String fullMoney(String symbol, double value) =>
    Money.withSymbol(symbol, value);

/// Trims `12.50` to `12.5` and `12.00` to `12`, for putting in a text field.
String plainNumber(double value) {
  final text = value.toStringAsFixed(2);
  return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
}

/// A tall number that never changes width as its digits change.
const posFigures = TextStyle(
  fontFeatures: AppTheme.tabular,
  fontWeight: FontWeight.w700,
);

/// Holds hints back for a moment. A cashier passes over these buttons all day,
/// and a hint that opens at once covers the next row down.
class PosCalmHints extends StatelessWidget {
  const PosCalmHints({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TooltipTheme(
    data: TooltipTheme.of(
      context,
    ).copyWith(waitDuration: const Duration(milliseconds: 900)),
    child: child,
  );
}

/// Opens [builder] as a sheet on a phone and as a dialog where there is room.
Future<T?> showPosPanel<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double maxWidth = 480,
}) {
  final size = MediaQuery.sizeOf(context);
  if (size.width < PosLayout.twoPane) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: double.infinity),
      backgroundColor: AppTheme.surface(context),
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: PosCalmHints(child: Builder(builder: builder)),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: AppTheme.surface(context),
      insetPadding: const EdgeInsets.all(20),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: PosCalmHints(child: Builder(builder: builder)),
      ),
    ),
  );
}

/// Title, scrolling body and a footer that stays put.
class PosPanel extends StatelessWidget {
  const PosPanel({
    super.key,
    required this.title,
    required this.child,
    this.footer,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(20, 4, 20, 20),
    this.scrolls = true,
  });

  final String title;
  final Widget child;
  final Widget? footer;
  final Widget? trailing;
  final EdgeInsets padding;

  /// False when [child] scrolls by itself, as a long list does.
  final bool scrolls;

  @override
  Widget build(BuildContext context) {
    final footer = this.footer;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
              ),
              ?trailing,
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        Flexible(
          child: scrolls
              ? SingleChildScrollView(padding: padding, child: child)
              : Padding(padding: padding, child: child),
        ),
        if (footer != null)
          Container(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: AppTheme.dividerC(context)),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: SafeArea(top: false, child: footer),
          ),
      ],
    );
  }
}

enum PosTone { info, success, warning, danger }

/// A message where the cashier is looking, inside the panel it is about.
///
/// Errors used to be snack bars, which open underneath a sheet: a sale could
/// fail with nothing on screen to say so.
class PosNotice extends StatelessWidget {
  const PosNotice(
    this.message, {
    super.key,
    this.tone = PosTone.info,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final PosTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (tone) {
      PosTone.info => (AppTheme.info(context), Icons.info_outline_rounded),
      PosTone.success => (
        AppTheme.success(context),
        Icons.check_circle_outline_rounded,
      ),
      PosTone.warning => (
        AppTheme.warning(context),
        Icons.warning_amber_rounded,
      ),
      PosTone.danger => (AppTheme.danger(context), Icons.error_outline_rounded),
    };
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: AppTheme.tint(context, color),
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 18, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  if (actionLabel != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 40),
                        foregroundColor: color,
                      ),
                      onPressed: onAction,
                      child: Text(actionLabel!),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Minus, count, plus. Each button is a full 44 px target.
class PosStepper extends StatelessWidget {
  const PosStepper({
    super.key,
    required this.label,
    required this.itemName,
    required this.quantity,
    required this.onChange,
    this.onTapCount,
  });

  /// The count as shown: `3`, or `1 box 2 pcs`.
  final String label;
  final String itemName;
  final int quantity;
  final ValueChanged<int> onChange;
  final VoidCallback? onTapCount;

  @override
  Widget build(BuildContext context) {
    final last = quantity <= 1;
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.primaryTint(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _button(
            context,
            icon: last ? Icons.delete_outline_rounded : Icons.remove_rounded,
            tooltip: last ? 'Remove $itemName' : 'One less $itemName',
            onPressed: () => onChange(-1),
          ),
          Semantics(
            button: onTapCount != null,
            label: '$label of $itemName',
            excludeSemantics: true,
            child: InkWell(
              onTap: onTapCount,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                constraints: const BoxConstraints(minWidth: 26, minHeight: 44),
                alignment: Alignment.center,
                child: Text(
                  label,
                  style: posFigures.copyWith(
                    fontSize: 15,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
            ),
          ),
          _button(
            context,
            icon: Icons.add_rounded,
            tooltip: 'One more $itemName',
            onPressed: () => onChange(1),
          ),
        ],
      ),
    );
  }

  Widget _button(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) => SizedBox.square(
    dimension: 44,
    child: IconButton(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      icon: Icon(icon, size: 20, color: AppTheme.primaryText(context)),
    ),
  );
}

/// One of a few choices, easy to hit and clear about which is on.
class PosChoice extends StatelessWidget {
  const PosChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final ink = selected
        ? AppTheme.primaryText(context)
        : AppTheme.textSec(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? AppTheme.primaryTint(context)
            : AppTheme.card(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          side: BorderSide(
            color: selected
                ? AppTheme.primary(context)
                : AppTheme.dividerStrongC(context),
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: ink),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: ink,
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

/// A label on the left and a figure on the right.
class PosAmountRow extends StatelessWidget {
  const PosAmountRow({
    super.key,
    required this.label,
    required this.value,
    this.color,
    this.strong = false,
    this.onTap,
  });

  final String label;
  final String value;
  final Color? color;
  final bool strong;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: strong ? 15 : 13.5,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
                color:
                    color ??
                    (strong
                        ? AppTheme.textPri(context)
                        : AppTheme.textSec(context)),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: posFigures.copyWith(
              fontSize: strong ? 17 : 13.5,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              color: color ?? AppTheme.textPri(context),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Center(child: row),
      ),
    );
  }
}
