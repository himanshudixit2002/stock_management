import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../utils/currency.dart';
import '../../../widgets/count_stepper.dart';
import '../../../widgets/show_sheet.dart';

/// Widths the counter changes shape at. Measured on the space it is given, not
/// on the screen, so a split window gets the layout that fits it.
class PosLayout {
  const PosLayout._();

  /// Below this the bill does not fit beside the products.
  static const double twoPane = 700;

  /// From here the categories get a column of their own.
  static const double withRail = 1100;

  /// From a window this wide on, goods and words are bigger. Measured on the
  /// window: such a screen stands further away.
  static const double big = 1920;

  static bool isBig(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= big;

  /// Everything in [child] in letters that can be read from further away, on a
  /// big screen.
  static Widget readable(BuildContext context, Widget child) {
    if (!isBig(context)) return child;
    final set = MediaQuery.textScalerOf(context).scale(100) / 100;
    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(set * 1.15)),
      child: child,
    );
  }
}

/// Money as the counter shows it: whole rupees without the empty decimals.
String shortMoney(String symbol, double value) => Money.short(symbol, value);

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
  fontWeight: FontWeight.w600,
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
    builder: (context) => SheetInMiddle(
      child: Dialog(
        backgroundColor: AppTheme.surface(context),
        insetPadding: const EdgeInsets.all(20),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: PosCalmHints(child: Builder(builder: builder)),
        ),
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
        SheetHead(title, trailing: trailing),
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
          color: AppTheme.noteFill(context, color),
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
                      fontSize: 14,
                      height: 1.4,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  if (actionLabel != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 44),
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

/// Minus, count, plus, and a bin for the last one.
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
  Widget build(BuildContext context) => CountStepper(
    label: label,
    name: itemName,
    takesOut: quantity <= 1,
    onLess: () => onChange(-1),
    onMore: () => onChange(1),
    onType: onTapCount,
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
  Widget build(BuildContext context) => ChoiceChip(
    avatar: icon == null
        ? null
        : Icon(
            icon,
            size: 18,
            color: selected
                ? Theme.of(context).colorScheme.onPrimary
                : AppTheme.textPri(context),
          ),
    label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    selected: selected,
    onSelected: (_) => onTap(),
  );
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
                fontSize: strong ? 15 : 14,
                fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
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
              fontSize: strong ? 17 : 14,
              fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
              color: color ?? AppTheme.textPri(context),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusXS),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Center(child: row),
      ),
    );
  }
}
