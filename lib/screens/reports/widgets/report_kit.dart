import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../utils/currency.dart';
import '../../../utils/desk.dart';
import '../../../utils/hidden_amounts.dart';
import '../../../utils/report_range.dart';
import '../../../utils/responsive.dart';
import '../../../utils/shop_clock.dart';
import '../../../widgets/form_sides.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/page_scaffold.dart';
import '../../../widgets/truncated_data_banner.dart';
import '../report_data.dart';

/// Rebuilds when other days are chosen, when amounts are hidden or shown, and when
/// a new day begins.
class ReportScope extends StatelessWidget {
  const ReportScope({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ReportDays.instance,
      HiddenAmounts.instance,
      ShopClock.instance,
    ]),
    builder: (context, _) => builder(context),
  );
}

/// An amount in whole rupees, or dots while amounts are hidden.
String reportMoney(String symbol, num value) => HiddenAmounts.instance.value
    ? '$symbol ${HiddenAmounts.dots}'
    : Money.short(symbol, value.round());

/// `₹1.2L`, for a sum that only says how big it is.
String compactReportMoney(String symbol, num value) =>
    HiddenAmounts.instance.value
    ? '$symbol ${HiddenAmounts.dots}'
    : Money.compactWithSymbol(symbol, value);

/// The same to the paisa, for a page where figures must add up.
String exactMoney(String symbol, num value) => HiddenAmounts.instance.value
    ? '$symbol ${HiddenAmounts.dots}'
    : Money.short(symbol, value);

/// The price of one piece, where the paise matter.
String reportPrice(String symbol, num value) => exactMoney(symbol, value);

/// `cash` is Cash and `bank_transfer` is Bank, however the bill spelled it.
String paymentName(String method) {
  final m = method.toLowerCase();
  if (m.contains('upi')) return 'UPI';
  if (m.contains('card')) return 'Card';
  if (m.contains('bank') || m.contains('neft') || m.contains('transfer')) {
    return 'Bank';
  }
  if (m.contains('cheque') || m.contains('check')) return 'Cheque';
  if (m.isEmpty || m.contains('cash')) return 'Cash';
  return 'Other';
}

/// A way of paying keeps its colour whatever the others came to.
Color paymentColor(BuildContext context, String name) {
  final ramp = AppTheme.chartRamp(context);
  return ramp[switch (name) {
    'UPI' => 0,
    'Cash' => 2,
    'Card' => 4,
    'Bank' => 1,
    'Cheque' => 3,
    _ => 11,
  }];
}

IconData paymentIcon(String name) => switch (name) {
  'UPI' => Icons.qr_code_2_rounded,
  'Card' => Icons.credit_card_rounded,
  'Bank' => Icons.account_balance_rounded,
  'Cheque' => Icons.edit_note_rounded,
  'Cash' => Icons.payments_rounded,
  _ => Icons.more_horiz_rounded,
};

/// Adds up money by the name shown, biggest first.
List<MapEntry<String, double>> paymentsByName(Map<String, double> byMethod) {
  final out = <String, double>{};
  byMethod.forEach((method, amount) {
    final name = paymentName(method);
    out[name] = (out[name] ?? 0) + amount;
  });
  return out.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
}

/// Which days: one tap for the usual ones, and dates for the rest.
class ReportRangeBar extends StatefulWidget {
  const ReportRangeBar({
    super.key,
    this.maxWidth = double.infinity,
    this.inHead = false,
  });

  /// The width of the cards below, so the first button starts where they do.
  final double maxWidth;

  /// Under the title of a page on a computer, which is in line with the cards
  /// already.
  final bool inHead;

  @override
  State<ReportRangeBar> createState() => _ReportRangeBarState();
}

class _ReportRangeBarState extends State<ReportRangeBar> {
  final Map<ReportPreset, GlobalKey> _keys = {
    for (final p in ReportPreset.values) p: GlobalKey(),
  };

  @override
  void initState() {
    super.initState();
    ReportDays.instance.load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _show(Duration.zero));
  }

  /// The chosen one can sit past the edge of a phone.
  void _show(Duration duration) {
    final chip = _keys[ReportDays.instance.preset]?.currentContext;
    if (chip == null || !chip.mounted) return;
    Scrollable.ensureVisible(chip, alignment: 0.5, duration: duration);
  }

  Future<void> _pick(ReportPreset preset) async {
    HapticFeedback.selectionClick();
    final days = ReportDays.instance;
    if (preset != ReportPreset.custom) {
      days.select(preset);
    } else {
      final now = DateTime.now();
      final range = days.range;
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: now,
        helpText: 'Choose the first and the last day',
        saveText: 'Show',
        initialDateRange: DateTimeRange(
          start: range.from ?? DateTime(now.year, now.month),
          end: range.lastDay.isAfter(now) ? now : range.lastDay,
        ),
      );
      if (picked == null) return;
      days.choose(picked);
    }
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _show(
        reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    return ReportScope(
      builder: (context) {
        final days = ReportDays.instance;
        return LayoutBuilder(
          builder: (context, box) => SizedBox(
            height: 48,
            width: box.maxWidth,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(
                horizontal: widget.inHead
                    ? 0
                    : math.max(side, (box.maxWidth - widget.maxWidth) / 2),
                vertical: 4,
              ),
              child: Row(
                spacing: 8,
                children: [
                  for (final p in ReportPreset.values)
                    _RangeChip(
                      key: _keys[p],
                      label: p == ReportPreset.custom && p == days.preset
                          ? days.range.dates
                          : p.label,
                      icon: p == ReportPreset.custom
                          ? Icons.edit_calendar_rounded
                          : null,
                      selected: p == days.preset,
                      onTap: () => _pick(p),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RangeChip extends StatelessWidget {
  const _RangeChip({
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
        ? (AppTheme.isDark(context) ? const Color(0xFF07222B) : Colors.white)
        : AppTheme.textSec(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppTheme.primary(context) : AppTheme.card(context),
        shape: StadiumBorder(
          side: BorderSide(
            color: selected
                ? AppTheme.primary(context)
                : AppTheme.dividerC(context),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 40,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (icon != null) Icon(icon, size: 16, color: ink),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: ink,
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

/// The frame every report sits in: title, days, and a page that keeps its
/// width on a big screen.
///
/// On a computer a report shows its answer and the list behind it at the same
/// time: [table] takes the room, and [side] stands beside it and stays in view.
class ReportPage extends StatelessWidget {
  const ReportPage({
    super.key,
    required this.title,
    this.children = const [],
    this.actions = const [],
    this.showDays = true,
    this.onlyLoadedStock = false,
    this.maxWidth = 860,
    this.floating,
    this.tools,
    this.table,
    this.side = const [],
  });

  /// For a page with a [table], or with cards beside each other. Wider, a name
  /// and its figure stand too far apart to be read together.
  static const double widest = 1376;

  /// Whether a page may use [tools], [table] and [side]. Not on a phone, and not
  /// in the narrow half beside a list.
  static bool onDesk(BuildContext context) =>
      Desk.of(context) && !Desk.inPane(context);

  final String title;
  final List<Widget> children;
  final List<Widget> actions;
  final bool showDays;

  /// The page counts stock changes, of which only the newest are loaded.
  final bool onlyLoadedStock;
  final double maxWidth;
  final Widget? floating;

  /// Search and choices, in one line over everything: a `ListTools`.
  final Widget? tools;

  /// The list behind the answer: a `Records`, which scrolls by itself. It is
  /// handed what has to stand under it when there is no room beside it, and it
  /// takes the place of [children].
  final Widget Function(BuildContext context, Widget? foot)? table;

  /// The answer, and what it is made of.
  final List<Widget> side;

  @override
  Widget build(BuildContext context) =>
      Desk.of(context) ? _onDesk(context) : _onPhone(context);

  Widget _onPhone(BuildContext context) => Scaffold(
    backgroundColor: AppTheme.bg(context),
    floatingActionButton: floating,
    appBar: AppBar(
      title: Text(title),
      actions: [...actions, const SizedBox(width: 4)],
      bottom: showDays
          ? PreferredSize(
              preferredSize: const Size.fromHeight(52),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ReportRangeBar(maxWidth: maxWidth),
              ),
            )
          : null,
    ),
    body: DecoratedBox(
      decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
      child: _cards(context, top: 12, gap: 12),
    ),
  );

  Widget _cards(
    BuildContext context, {
    required double top,
    required double gap,
  }) {
    final room = Responsive.horizontalPadding(context);
    return SizedBox.expand(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(room, top, room, 40),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: gap,
              children: [
                if (onlyLoadedStock)
                  const TruncatedDataBanner(padding: EdgeInsets.zero),
                for (final child in children)
                  // What has nothing to say takes no room either.
                  if (!(child is SizedBox && child.height == 0)) child,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _onDesk(BuildContext context) {
    final room = Responsive.horizontalPadding(context);
    final width = maxWidth + 2 * room;
    final table = this.table;
    return PageScaffold(
      maxWidth: width,
      floatingActionButton: floating,
      appBar: AppBar(
        title: Text(title),
        actions: actions,
        bottom: showDays
            ? const PreferredSize(
                preferredSize: Size.fromHeight(56),
                child: Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: ReportRangeBar(inHead: true),
                ),
              )
            : null,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?tools,
              if (table != null && onlyLoadedStock)
                TruncatedDataBanner(
                  padding: EdgeInsets.fromLTRB(room, 0, room, 8),
                ),
              Expanded(
                child: table == null
                    ? _cards(context, top: 4, gap: 16)
                    : _besideEachOther(context, table, room),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _besideEachOther(
    BuildContext context,
    Widget Function(BuildContext context, Widget? foot) table,
    double room,
  ) {
    if (side.isEmpty) return table(context, null);
    if (!FormSides.fitsIn(context)) {
      // A record is open there now. Over the list, the answer would push the
      // rows down just when one of them was clicked.
      return table(
        context,
        Padding(
          padding: EdgeInsets.fromLTRB(room, 0, room, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: side,
          ),
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: table(context, null)),
        SizedBox(
          width: (MediaQuery.sizeOf(context).width < 1360 ? 340 : 380) + room,
          child: ListView(
            primary: false,
            padding: EdgeInsets.fromLTRB(0, 4, room, 32),
            children: [
              for (final (i, card) in side.indexed)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                  child: card,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Cards in columns beside each other on a computer, each column with its
/// [shares] of the room.
class ReportColumns extends StatelessWidget {
  const ReportColumns(this.columns, {super.key, this.shares = const []});

  final List<List<Widget>> columns;
  final List<int> shares;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 16,
    children: [
      for (final (i, column) in columns.indexed)
        Expanded(
          flex: i < shares.length ? shares[i] : 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: column,
          ),
        ),
    ],
  );
}

/// The number a report is about, with what it is made of under it. Stands beside
/// the list on a computer.
class AnswerCard extends StatelessWidget {
  const AnswerCard({
    super.key,
    required this.label,
    required this.value,
    this.color,
    this.words,
    this.wordsColor,
    this.lines = const [],
    this.child,
  });

  final String label;
  final String value;
  final Color? color;

  /// A sentence under the number.
  final String? words;
  final Color? wordsColor;
  final List<AnswerLine> lines;
  final Widget? child;

  @override
  Widget build(BuildContext context) => ReportCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSec(context),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: AppTheme.display(
              34,
              weight: FontWeight.w700,
              height: 1.25,
              color: color ?? AppTheme.textPri(context),
            ),
          ),
        ),
        if (words case final words?)
          Text(
            words,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              fontWeight: wordsColor == null
                  ? FontWeight.w400
                  : FontWeight.w600,
              color: wordsColor ?? AppTheme.textSec(context),
            ),
          ),
        if (lines.isNotEmpty) const SizedBox(height: 8),
        ...lines,
        if (child case final child?) ...[const SizedBox(height: 14), child],
      ],
    ),
  );
}

/// A name with its amount at the other end of the line.
class AnswerLine extends StatelessWidget {
  const AnswerLine(
    this.name,
    this.value, {
    super.key,
    this.color,
    this.strong = false,
  });

  final String name;
  final String value;
  final Color? color;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(
          child: Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              height: 1.35,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        const SizedBox(width: 12),
        AmountText(
          value,
          cap: 170,
          style: TextStyle(
            fontSize: 14,
            fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
            fontFeatures: AppTheme.tabular,
            color: color ?? AppTheme.textPri(context),
          ),
        ),
      ],
    ),
  );
}

/// How much of the whole a row is: a bar in a table, and the percent after it.
class ShareCell extends StatelessWidget {
  const ShareCell(this.share, {super.key, this.text, this.color});

  /// Of the longest bar, from 0 to 1.
  final double share;
  final String? text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: SizedBox(
            height: 6,
            child: ColoredBox(
              color: AppTheme.well(context),
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: share.clamp(0.01, 1),
                child: ColoredBox(color: color ?? AppTheme.primary(context)),
              ),
            ),
          ),
        ),
      ),
      if (text case final text?)
        SizedBox(
          width: 42 * MediaQuery.textScalerOf(context).scale(1),
          child: Text(
            text,
            maxLines: 1,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 13,
              fontFeatures: AppTheme.tabular,
              color: AppTheme.textSec(context),
            ),
          ),
        ),
    ],
  );
}

/// A few lines of figures under their headings, inside a card. A list that
/// scrolls is a `Records`.
class FigureTable extends StatelessWidget {
  const FigureTable({
    super.key,
    required this.heads,
    required this.rows,
    this.total,
    this.totalColor,
  });

  final List<String> heads;

  /// The name first, then its figures.
  final List<List<String>> rows;

  /// The last line, in strong letters.
  final List<String>? total;
  final Color? totalColor;

  @override
  Widget build(BuildContext context) {
    final line = BorderSide(color: AppTheme.dividerC(context));
    TableRow row(List<String> cells, TextStyle style, {bool above = true}) =>
        TableRow(
          decoration: above
              ? BoxDecoration(border: Border(top: line))
              : const BoxDecoration(),
          children: [
            for (final (i, text) in cells.indexed)
              Padding(
                padding: EdgeInsets.fromLTRB(i == 0 ? 0 : 14, 9, 0, 9),
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: i == 0 ? TextAlign.start : TextAlign.end,
                  style: style,
                ),
              ),
          ],
        );
    final plain = TextStyle(
      fontSize: 14,
      fontFeatures: AppTheme.tabular,
      color: AppTheme.textPri(context),
    );
    return Table(
      columnWidths: const {0: FlexColumnWidth()},
      defaultColumnWidth: const IntrinsicColumnWidth(),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        row(
          heads,
          TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: AppTheme.textTer(context),
          ),
          above: false,
        ),
        for (final cells in rows) row(cells, plain),
        if (total case final total?)
          row(
            total,
            plain.copyWith(fontWeight: FontWeight.w700, color: totalColor),
          ),
      ],
    );
  }
}

/// A white card with a quiet title.
class ReportCard extends StatelessWidget {
  const ReportCard({
    super.key,
    required this.child,
    this.title,
    this.hint,
    this.trailing,
    this.onTap,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 16),
  });

  final Widget child;
  final String? title;
  final String? hint;
  final Widget? trailing;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        container: true,
                        header: true,
                        child: Text(
                          title!,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                      ),
                      if (hint != null)
                        Text(
                          hint!,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
          ],
          child,
        ],
      ),
    );
    return GlassPanel(
      useContentVariant: true,
      padding: EdgeInsets.zero,
      child: onTap == null
          ? body
          : Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppTheme.radiusLG),
                onTap: onTap,
                child: body,
              ),
            ),
    );
  }
}

/// `18% more than the 7 days before`, with an arrow so colour is not alone.
class ChangeLine extends StatelessWidget {
  const ChangeLine({super.key, required this.percent, required this.than});

  final double percent;
  final String than;

  @override
  Widget build(BuildContext context) {
    final flat = percent.abs() < 1;
    final up = percent > 0;
    final color = flat
        ? AppTheme.textSec(context)
        : up
        ? AppTheme.success(context)
        : AppTheme.danger(context);
    final shown = percent.abs() >= 1000 ? 'Far' : '${percent.abs().round()}%';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            flat
                ? Icons.trending_flat_rounded
                : up
                ? Icons.trending_up_rounded
                : Icons.trending_down_rounded,
            size: 18,
            color: color,
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: flat
                      ? 'About the same '
                      : '$shown ${up ? 'more' : 'less'} ',
                  style: TextStyle(fontWeight: FontWeight.w700, color: color),
                ),
                TextSpan(
                  text: flat ? than.replaceFirst('than', 'as') : than,
                  style: TextStyle(color: AppTheme.textSec(context)),
                ),
              ],
            ),
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
        ),
      ],
    );
  }
}

/// One number with its name, that opens the page about it.
class FigureTile extends StatelessWidget {
  const FigureTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.hint,
    this.color,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? hint;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ReportCard(
    onTap: onTap,
    padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 17, color: color ?? AppTheme.primary(context)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
            if (onTap != null)
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppTheme.textTer(context),
              ),
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontFamily: AppTheme.displayFamily,
              fontSize: 21,
              fontWeight: FontWeight.w700,
              fontFeatures: AppTheme.tabular,
              color: color ?? AppTheme.textPri(context),
            ),
          ),
        ),
        if (hint != null)
          Text(
            hint!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.35,
              color: AppTheme.textSec(context),
            ),
          ),
      ],
    ),
  );
}

/// Tiles side by side, as many as fit, all of one height in a row.
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.tiles, this.minWidth = 160});

  final List<Widget> tiles;
  final double minWidth;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 10.0;
      final fit = math.max(
        1,
        ((box.maxWidth + gap) / (minWidth + gap)).floor(),
      );
      var across = math.min(fit, tiles.length);
      // Four in two rows of two, not three and a lonely one.
      if (tiles.length == 4 && across == 3) across = 2;
      return Column(
        spacing: gap,
        children: [
          for (var i = 0; i < tiles.length; i += across)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: gap,
                children: [
                  // A last row that is not full stretches instead of leaving a hole.
                  for (var j = i; j < math.min(i + across, tiles.length); j++)
                    Expanded(child: tiles[j]),
                ],
              ),
            ),
        ],
      );
    },
  );
}

/// One bar of [BarStrip].
class BarDatum {
  const BarDatum({
    required this.label,
    required this.name,
    required this.value,
    this.hint = '',
  });

  final String label;
  final String name;
  final double value;
  final String hint;
}

/// Bars to run a finger or the mouse over. The one touched is told in words
/// above them, so nobody has to read a height off an axis.
class BarStrip extends StatefulWidget {
  const BarStrip({
    super.key,
    required this.bars,
    required this.symbol,
    this.height = 96,
    this.resting = '',
    this.strong,
    this.onOpen,
  });

  final List<BarDatum> bars;
  final String symbol;
  final double height;

  /// What the line above says while no bar is touched.
  final String resting;

  /// The bar in full colour while none is touched: the newest, or the best.
  final int? strong;

  /// Opens the day behind a bar.
  final void Function(int index)? onOpen;

  @override
  State<BarStrip> createState() => _BarStripState();
}

class _BarStripState extends State<BarStrip> {
  int? _at;

  @override
  void didUpdateWidget(BarStrip old) {
    super.didUpdateWidget(old);
    if (old.bars.length != widget.bars.length) _at = null;
  }

  void _touch(double x, double width) {
    if (widget.bars.isEmpty || width <= 0) return;
    final i = (x / width * widget.bars.length).floor().clamp(
      0,
      widget.bars.length - 1,
    );
    if (i == _at) return;
    HapticFeedback.selectionClick();
    setState(() => _at = i);
  }

  @override
  Widget build(BuildContext context) {
    final bars = widget.bars;
    final top = bars.fold(0.0, (m, b) => math.max(m, b.value));
    final at = _at != null && _at! < bars.length ? _at : null;
    final touched = at == null ? null : bars[at];
    final color = AppTheme.primary(context);
    // As many labels as can be read, always the first and the last.
    final every = bars.length <= 8 ? 1 : (bars.length / 6).ceil();
    final line = touched == null
        ? widget.resting
        : '${touched.name}: ${reportMoney(widget.symbol, touched.value)}'
              '${touched.hint.isEmpty ? '' : ', ${touched.hint}'}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 22,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: touched == null
                        ? FontWeight.w500
                        : FontWeight.w700,
                    color: touched == null
                        ? AppTheme.textSec(context)
                        : AppTheme.textPri(context),
                  ),
                ),
              ),
              if (at != null && widget.onOpen != null && bars[at].value != 0)
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => widget.onOpen!(at),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      'Open',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryText(context),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Semantics(
          label: [
            for (final b in bars)
              if (b.value != 0)
                '${b.name} ${reportMoney(widget.symbol, b.value)}',
          ].take(31).join(', '),
          excludeSemantics: true,
          child: LayoutBuilder(
            builder: (context, box) => MouseRegion(
              onHover: (e) => _touch(e.localPosition.dx, box.maxWidth),
              onExit: (_) => setState(() => _at = null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (e) => _touch(e.localPosition.dx, box.maxWidth),
                onHorizontalDragUpdate: (e) =>
                    _touch(e.localPosition.dx, box.maxWidth),
                child: Column(
                  children: [
                    SizedBox(
                      height: widget.height,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final (i, b) in bars.indexed)
                            Expanded(
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: AnimatedContainer(
                                  duration: reduceMotion(context)
                                      ? Duration.zero
                                      : const Duration(milliseconds: 420),
                                  curve: Curves.easeOutCubic,
                                  constraints: const BoxConstraints(
                                    maxWidth: 34,
                                  ),
                                  margin: EdgeInsets.symmetric(
                                    horizontal: bars.length > 16 ? 1 : 3,
                                  ),
                                  height: top <= 0 || b.value <= 0
                                      ? 3
                                      : 3 + (widget.height - 3) * b.value / top,
                                  decoration: BoxDecoration(
                                    color: b.value <= 0
                                        ? AppTheme.dividerC(context)
                                        : i == (at ?? widget.strong)
                                        ? color
                                        : color.withValues(alpha: 0.38),
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(4),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Container(height: 1, color: AppTheme.dividerC(context)),
                    const SizedBox(height: 5),
                    SizedBox(
                      height: 16,
                      child: Row(
                        children: [
                          for (final (i, b) in bars.indexed)
                            Expanded(
                              child:
                                  i % every == 0 &&
                                      (i == 0 ||
                                          bars.length - i > every ~/ 2 ||
                                          i == bars.length - 1)
                                  ? OverflowBox(
                                      minWidth: 0,
                                      maxWidth: math.max(
                                        60,
                                        box.maxWidth / bars.length,
                                      ),
                                      child: Text(
                                        b.label,
                                        textAlign: TextAlign.center,
                                        textScaler: TextScaler.noScaling,
                                        maxLines: 1,
                                        softWrap: false,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: i == at
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: i == at
                                              ? AppTheme.textPri(context)
                                              : AppTheme.textTer(context),
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Parts of a whole on one line, then each by name with its amount.
class SplitBar extends StatelessWidget {
  const SplitBar({super.key, required this.parts, required this.symbol});

  final List<({String name, double value, Color color, IconData icon})> parts;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final total = parts.fold(0.0, (a, p) => a + math.max(0, p.value));
    if (total <= 0) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              height: 14,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 2,
                children: [
                  for (final p in parts)
                    if (p.value > 0)
                      Expanded(
                        flex: math.max(1, (p.value / total * 1000).round()),
                        child: ColoredBox(color: p.color),
                      ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (final p in parts)
          if (p.value > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Icon(p.icon, size: 18, color: p.color),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      p.name,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                  Text(
                    '${(p.value / total * 100).round()}%',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                  // One width for all, so the percentages stand in a line too.
                  SizedBox(
                    width: math.min(
                      112,
                      MediaQuery.sizeOf(context).width * 0.28,
                    ),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: AmountText(
                        reportMoney(symbol, p.value),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppTheme.tabular,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

/// An amount beside a name. Lakhs in large letters get smaller before they push
/// the name off the row.
class AmountText extends StatelessWidget {
  const AmountText(
    this.text, {
    super.key,
    required this.style,
    this.most = 0.55,
    this.cap = 260,
  });

  final String text;
  final TextStyle style;

  /// How much of the screen it may take, and never more than [cap]: on a wide
  /// screen the card is much narrower than the screen.
  final double most;
  final double cap;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: math.min(cap, MediaQuery.sizeOf(context).width * most),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Text(text, maxLines: 1, style: style),
    ),
  );
}

/// The eye that hides and shows amounts.
class HideAmountsButton extends StatelessWidget {
  const HideAmountsButton({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: HiddenAmounts.instance,
    builder: (context, hidden, _) => IconButton(
      key: const Key('hide-amounts'),
      tooltip: hidden ? 'Show amounts' : 'Hide amounts',
      iconSize: size,
      visualDensity: VisualDensity.compact,
      color: AppTheme.textSec(context),
      icon: Icon(
        hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded,
      ),
      onPressed: () {
        HapticFeedback.selectionClick();
        HiddenAmounts.instance.toggle();
      },
    ),
  );
}

/// Said when there is nothing in the chosen days, with a way out.
class NothingHere extends StatelessWidget {
  const NothingHere({
    super.key,
    required this.text,
    this.icon = Icons.receipt_long_rounded,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Column(
      children: [
        Icon(icon, size: 36, color: AppTheme.textTer(context)),
        const SizedBox(height: 10),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.45,
            color: AppTheme.textSec(context),
          ),
        ),
        if (actionLabel != null) ...[
          const SizedBox(height: 10),
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ],
    ),
  );
}
