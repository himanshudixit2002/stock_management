import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../utils/currency.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/product_visuals.dart';

/// Writes counts as the shop writes its money: `1,25,000` in rupees, `125,000`
/// in any other currency.
String Function(int count) countFormat(BuildContext context) {
  final symbol = Money.symbolOf(context);
  return (count) => Money.number(count, symbol: symbol, decimals: 0);
}

/// A white panel of the Dashboard: a heading, a line under it, and what belongs
/// to them.
class DashboardPanel extends StatelessWidget {
  const DashboardPanel({
    super.key,
    required this.title,
    required this.child,
    this.hint,
    this.trailing,
  });

  final String title;
  final Widget? hint;

  /// A button beside the heading.
  final Widget? trailing;
  final Widget child;

  static TextStyle quiet(BuildContext context) =>
      TextStyle(fontSize: 13, height: 1.45, color: AppTheme.textSec(context));

  /// For a panel with nothing in it: [words], or an empty place while [loading].
  static Widget nothing(
    BuildContext context,
    String words, {
    bool loading = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 4),
    child: loading
        ? Container(
            height: 150,
            decoration: BoxDecoration(
              color: AppTheme.well(context),
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            ),
          )
        : Text(words, style: quiet(context).copyWith(fontSize: 14)),
  );

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    // A button is taller than the heading. With it the heading still stands
    // where it does in the panel beside this one.
    padding: EdgeInsets.fromLTRB(16, trailing == null ? 15 : 4, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                container: true,
                header: true,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
        if (hint case final hint?) ...[const SizedBox(height: 2), hint],
        child,
      ],
    ),
  );
}

/// A product and what there is to say about it: a line under its name, and on
/// the right a figure with a word or two under it. Rows share a panel, with a
/// [line] between them.
class DashboardRow extends StatelessWidget {
  const DashboardRow({
    super.key,
    required this.look,
    required this.name,
    required this.facts,
    required this.words,
    this.figure,
    this.color,
    this.onTap,
  });

  final ProductLook look;
  final String name;

  /// In one line of plain words: "5:12 PM, Main Store, Asha".
  final List<String> facts;
  final String? figure;

  /// Of the [figure].
  final Color? color;
  final String words;
  final VoidCallback? onTap;

  /// From where the words begin, past the picture.
  static const Widget line = Divider(indent: 52);

  @override
  Widget build(BuildContext context) {
    final quiet = TextStyle(
      fontSize: 12.5,
      height: 1.35,
      color: AppTheme.textSec(context),
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              ProductAvatar(look: look, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      facts.join(', '),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: quiet,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                // The name is what people look for, so it gets the most.
                constraints: BoxConstraints(
                  maxWidth: (box.maxWidth * .36).clamp(84, 150),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (figure case final figure?)
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          figure,
                          style: AppTheme.display(
                            16,
                            weight: FontWeight.w700,
                            height: 1.25,
                            color: color ?? AppTheme.textPri(context),
                          ),
                        ),
                      ),
                    Text(
                      words,
                      maxLines: 2,
                      textAlign: TextAlign.end,
                      overflow: TextOverflow.ellipsis,
                      style: quiet.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
