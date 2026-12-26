import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../config/theme.dart';
import '../utils/desk.dart';
import '../utils/responsive.dart';
import 'desk/record_pane.dart';
import 'record_list.dart';

/// One column of [Records] on a computer.
class RecordColumn<T> {
  const RecordColumn(
    this.title, {
    required this.cell,
    this.width,
    this.flex = 2,
    this.end = false,
    this.by,
    this.from = 0,
  });

  /// One or two words over the column. Empty for a column of buttons.
  final String title;
  final Widget Function(BuildContext context, T record) cell;

  /// Fixed, for what is always about as long: a date, an amount, a state. Null
  /// shares what is left, by [flex].
  final double? width;
  final int flex;

  /// Figures stand on the right, one under the other.
  final bool end;

  /// What to sort by when the heading is clicked. Null is a column that cannot
  /// be sorted. A null value goes to the end, whichever way round.
  final Comparable<Object?>? Function(T record)? by;

  /// How wide the table must be for this column to show. What matters least goes
  /// first when a record is open beside it.
  final double from;
}

/// Records of one kind: cards on a phone, a table on a computer.
///
/// In a table names stand under names and amounts under amounts, so they can be
/// compared, and a click on a heading puts them in order. Three phone cards side
/// by side could do neither.
class Records<T> extends StatefulWidget {
  const Records({
    super.key,
    required this.records,
    required this.columns,
    required this.card,
    required this.idOf,
    this.onOpen,
    this.head,
    this.foot,
    this.controller,
    this.top = 8,
    this.bottom = 96,
    this.rowHeight = 50,
    this.groupOf,
    this.opensFirst = false,
    this.offers,
  });

  final List<T> records;
  final List<RecordColumn<T>> columns;

  /// The same record on a phone, with a tap of its own.
  final Widget Function(BuildContext context, T record) card;

  /// A name for the record that no other has: marks the one that is open, and
  /// keeps a row the same row when the list changes.
  final String Function(T record) idOf;

  /// A click on a row. Mostly [openRecord] with the same [idOf].
  final void Function(T record)? onOpen;

  /// Scrolls away with the records: their totals, a note.
  final Widget? head;

  /// After the last one: "Show more".
  final Widget? foot;
  final ScrollController? controller;
  final double top;

  /// Room at the end for the round button of a phone.
  final double bottom;
  final double rowHeight;

  /// A heading between records that belong together: a day, a place. Only while
  /// they stand in their own order.
  final String Function(T record)? groupOf;

  /// Whether the first record stands open beside the list on a big screen. For
  /// records that are pages to read, and not for forms.
  final bool opensFirst;

  /// Which record may be the one that [opensFirst]. Not one that opens somewhere
  /// else than beside the list, such as a bill that is still being written. Without
  /// it, any.
  final bool Function(T record)? offers;

  /// From this width a table has room for what people look for.
  static const double tableFrom = 560;

  /// Whether the table around a cell is at least [width] wide. For a cell that
  /// says in a second line what a column says when there is room for it.
  static bool roomFor(BuildContext context, double width) =>
      (context.dependOnInheritedWidgetOfExactType<_TableWidth>()?.width ?? 0) >=
      width;

  @override
  State<Records<T>> createState() => _RecordsState<T>();
}

class _RecordsState<T> extends State<Records<T>> {
  /// The heading that was clicked. Null keeps the order they came in.
  String? _by;
  bool _down = false;

  void _sort(RecordColumn<T> column) => setState(() {
    if (_by != column.title) {
      _by = column.title;
      // The biggest amount, the latest day: what one wants to see of figures.
      _down = column.end;
    } else if (_down == column.end) {
      _down = !_down;
    } else {
      // The third click gives back the order they came in.
      _by = null;
    }
  });

  List<T> _inOrder() {
    final by = widget.columns.where((c) => c.title == _by).firstOrNull?.by;
    if (by == null) return widget.records;
    final keyed = [for (final (i, r) in widget.records.indexed) (by(r), i, r)]
      ..sort((a, b) {
        final (x, i, _) = a;
        final (y, j, _) = b;
        if (x == null || y == null) {
          return x == y
              ? i - j
              : x == null
              ? 1
              : -1;
        }
        final order = x.compareTo(y);
        return order == 0
            ? i - j
            : _down
            ? -order
            : order;
      });
    return [for (final (_, _, record) in keyed) record];
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = Responsive.horizontalPadding(context);
      final width = box.maxWidth - 2 * side;
      return Desk.of(context) && width >= Records.tableFrom
          ? _table(context, side, width)
          : _cards(context);
    },
  );

  Widget _cards(BuildContext context) {
    final groupOf = widget.groupOf;
    if (groupOf == null) {
      return RecordList(
        controller: widget.controller,
        head: widget.head,
        foot: widget.foot,
        top: widget.top,
        bottom: Desk.of(context) ? 24 : widget.bottom,
        count: widget.records.length,
        card: (context, i) => widget.card(context, widget.records[i]),
      );
    }
    final side = Responsive.horizontalPadding(context);
    final records = widget.records;
    final first = widget.head == null ? 0 : 1;
    return ListView.builder(
      controller: widget.controller,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        side,
        widget.top,
        side,
        (Desk.of(context) ? 24 : widget.bottom) +
            MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: first + records.length + (widget.foot == null ? 0 : 1),
      itemBuilder: (context, at) {
        if (at < first) return widget.head!;
        final i = at - first;
        if (i == records.length) return widget.foot!;
        final group = groupOf(records[i]);
        final begins = i == 0 || groupOf(records[i - 1]) != group;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (begins) RecordGroupName(group),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: widget.card(context, records[i]),
            ),
          ],
        );
      },
    );
  }

  Widget _table(BuildContext context, double side, double width) {
    final records = _inOrder();
    final columns = _fitting(width, MediaQuery.textScalerOf(context).scale(1));
    final onOpen = widget.onOpen;
    if (onOpen != null) {
      final host = context.findAncestorStateOfType<RecordPaneHostState>()
        ?..inOrder([
          for (final r in records) (widget.idOf(r), () => onOpen(r)),
        ]);
      if (widget.opensFirst) {
        final first = records.where(widget.offers ?? (_) => true).firstOrNull;
        if (first != null) host?.offerFirst(() => onOpen(first));
      }
    }
    final groupOf = _by == null ? widget.groupOf : null;
    final rows = <(T?, String)>[
      for (final (i, r) in records.indexed) ...[
        if (groupOf != null &&
            (i == 0 || groupOf(records[i - 1]) != groupOf(r)))
          (null, groupOf(r)),
        (r, widget.idOf(r)),
      ],
    ];
    final edge = BorderSide(color: AppTheme.dividerC(context));
    final table = CustomScrollView(
      controller: widget.controller,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(padding: EdgeInsets.only(top: widget.top)),
        if (widget.head case final head?)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 0, side, 12),
            sliver: SliverToBoxAdapter(child: head),
          ),
        // The head of a table with nothing in it says nothing.
        if (rows.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              side,
              0,
              side,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            sliver: DecoratedSliver(
              decoration: BoxDecoration(
                color: AppTheme.card(context),
                borderRadius: BorderRadius.circular(AppTheme.radiusLG),
                border: Border.fromBorderSide(edge),
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  PinnedHeaderSliver(
                    child: _Head<T>(
                      columns: columns,
                      by: _by,
                      down: _down,
                      onSort: _sort,
                    ),
                  ),
                  SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final (record, id) = rows[i];
                      if (record == null) return _GroupRow(id);
                      return _Row<T>(
                        key: ValueKey(id),
                        record: record,
                        id: id,
                        columns: columns,
                        height: widget.rowHeight,
                        last: i == rows.length - 1,
                        onOpen: onOpen == null ? null : () => onOpen(record),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        if (widget.foot case final foot?) SliverToBoxAdapter(child: foot),
      ],
    );
    return _TableWidth(width: width, child: table);
  }

  /// The columns there is room for. With big letters, or in a narrow window, the
  /// ones that matter least go until the names have room.
  List<RecordColumn<T>> _fitting(double width, double letters) {
    final shown = [
      for (final c in widget.columns)
        if (width >= c.from) c,
    ];
    while (shown.length > 2) {
      final fixed = shown.fold(0.0, (sum, c) => sum + (c.width ?? 0) * letters);
      final parts = shown.where((c) => c.width == null).length;
      final left = width - 32 - 16 * (shown.length - 1) - fixed;
      if (left >= parts * 150 + 30) break;
      final least = shown
          .skip(1)
          .fold(shown[1], (a, b) => b.from > a.from ? b : a);
      if (least.from == 0) break;
      shown.remove(least);
    }
    return shown;
  }
}

class _TableWidth extends InheritedWidget {
  const _TableWidth({required this.width, required super.child});

  final double width;

  @override
  bool updateShouldNotify(_TableWidth old) => old.width != width;
}

/// The heading of records that belong together, over their cards.
class RecordGroupName extends StatelessWidget {
  const RecordGroupName(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 10, 2, 8),
    child: Text(
      text,
      style: AppTheme.display(15, color: AppTheme.textPri(context)),
    ),
  );
}

const _sides = EdgeInsets.symmetric(horizontal: 16);

/// The cells of one line, each as wide as its column.
class _Cells<T> extends StatelessWidget {
  const _Cells({required this.columns, required this.cell});

  final List<RecordColumn<T>> columns;
  final Widget Function(RecordColumn<T> column) cell;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (i, c) in columns.indexed) ...[
        if (i > 0) const SizedBox(width: 16),
        if (c.width case final width?)
          SizedBox(
            // Big letters need more room for the same date.
            width: width * MediaQuery.textScalerOf(context).scale(1),
            child: _placed(c),
          )
        else
          Expanded(flex: c.flex, child: _placed(c)),
      ],
    ],
  );

  Widget _placed(RecordColumn<T> column) => Align(
    alignment: column.end ? Alignment.centerRight : Alignment.centerLeft,
    child: cell(column),
  );
}

class _Head<T> extends StatelessWidget {
  const _Head({
    required this.columns,
    required this.by,
    required this.down,
    required this.onSort,
  });

  final List<RecordColumn<T>> columns;
  final String? by;
  final bool down;
  final ValueChanged<RecordColumn<T>> onSort;

  @override
  Widget build(BuildContext context) => Container(
    height: 42,
    padding: _sides,
    decoration: BoxDecoration(
      color: AppTheme.surface(context),
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppTheme.radiusLG),
      ),
      border: Border.all(color: AppTheme.dividerC(context)),
    ),
    child: _Cells<T>(columns: columns, cell: (c) => _heading(context, c)),
  );

  Widget _heading(BuildContext context, RecordColumn<T> column) {
    final active = by == column.title && column.by != null;
    final color = active
        ? AppTheme.primaryText(context)
        : AppTheme.textTer(context);
    final words = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            column.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: color,
            ),
          ),
        ),
        if (active)
          Icon(
            down ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
            size: 18,
            color: color,
          ),
      ],
    );
    if (column.by == null) return words;
    return Tooltip(
      message: 'Sort',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: 'Sort by ${column.title}',
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => onSort(column),
            borderRadius: BorderRadius.circular(AppTheme.radiusXS),
            child: SizedBox(
              height: 36,
              child: Align(
                widthFactor: 1,
                alignment: column.end
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: words,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
    decoration: BoxDecoration(
      color: AppTheme.surface(context),
      border: Border(bottom: BorderSide(color: AppTheme.dividerC(context))),
    ),
    child: Text(
      text,
      style: AppTheme.display(14, color: AppTheme.textPri(context)),
    ),
  );
}

class _Row<T> extends StatefulWidget {
  const _Row({
    super.key,
    required this.record,
    required this.id,
    required this.columns,
    required this.height,
    required this.last,
    required this.onOpen,
  });

  final T record;
  final String id;
  final List<RecordColumn<T>> columns;
  final double height;
  final bool last;
  final VoidCallback? onOpen;

  @override
  State<_Row<T>> createState() => _RowState<T>();
}

class _RowState<T> extends State<_Row<T>> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final open = isOpenBeside(context, widget.id);
    final end = widget.last
        ? const BorderRadius.vertical(
            bottom: Radius.circular(AppTheme.radiusLG - 1),
          )
        : BorderRadius.zero;
    // Only when it opens. After that whoever scrolls is not pulled back.
    if (open && !_open) _comeIntoView(context);
    _open = open;
    return Semantics(
      button: widget.onOpen != null,
      selected: open,
      child: Material(
        color: open ? AppTheme.primaryTint(context) : Colors.transparent,
        borderRadius: end,
        child: InkWell(
          onTap: widget.onOpen,
          borderRadius: end,
          hoverColor: AppTheme.hoverTint(context),
          child: Container(
            constraints: BoxConstraints(minHeight: widget.height),
            padding: _sides + const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              border: Border(
                bottom: widget.last
                    ? BorderSide.none
                    : BorderSide(color: AppTheme.dividerC(context)),
              ),
            ),
            child: _Cells<T>(
              columns: widget.columns,
              cell: (c) => c.cell(context, widget.record),
            ),
          ),
        ),
      ),
    );
  }

  /// With the arrow keys the open record can walk out of the window.
  static void _comeIntoView(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      final row = context.findRenderObject();
      final scroll = Scrollable.maybeOf(context)?.position;
      if (row == null || scroll == null || !row.attached) return;
      final list = RenderAbstractViewport.maybeOf(row);
      if (list == null) return;
      // 42 of the top are under the headings.
      final highest = list.getOffsetToReveal(row, 1).offset;
      final lowest = list.getOffsetToReveal(row, 0).offset - 44;
      final to = scroll.pixels < highest
          ? highest
          : scroll.pixels > lowest
          ? lowest
          : null;
      if (to != null) {
        scroll.jumpTo(to.clamp(scroll.minScrollExtent, scroll.maxScrollExtent));
      }
    });
  }
}

/// Who or what the record is, for the first column: a picture, the name, and a
/// line under it.
class NameCell extends StatelessWidget {
  const NameCell(this.name, {super.key, this.picture, this.line});

  final String name;

  /// `LetterBlock`, `ProductAvatar` or `ToyBlock`, 36 wide.
  final Widget? picture;
  final String? line;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (picture case final picture?) ...[picture, const SizedBox(width: 12)],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPri(context),
              ),
            ),
            if (line case final line? when line.isNotEmpty)
              Text(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.3,
                  color: AppTheme.textTer(context),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

/// Plain words or a date in a cell. A dash for nothing, so that an empty cell
/// does not look like one that did not load.
class TextCell extends StatelessWidget {
  const TextCell(this.text, {super.key, this.color, this.strong = false});

  final String text;
  final Color? color;
  final bool strong;

  @override
  Widget build(BuildContext context) => Text(
    text.trim().isEmpty ? '–' : text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: 14,
      fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
      fontFeatures: AppTheme.tabular,
      color: text.trim().isEmpty
          ? AppTheme.textMute(context)
          : color ?? AppTheme.textSec(context),
    ),
  );
}

/// An amount or a count. The one people look for is [strong].
class FigureCell extends StatelessWidget {
  const FigureCell(this.text, {super.key, this.color, this.strong = true});

  final String? text;
  final Color? color;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final text = this.text;
    if (text == null) return const TextCell('');
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(
          fontSize: 14,
          fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
          fontFeatures: AppTheme.tabular,
          color: color ?? AppTheme.textPri(context),
        ),
      ),
    );
  }
}

/// What stands over a list: the search box, the choices beside it, and maybe
/// something at the end. One line on a computer, one under the other on a phone.
class ListTools extends StatelessWidget {
  const ListTools({
    super.key,
    this.search,
    this.chips = const [],
    this.end,
    this.searchWidth = 320,
  });

  final Widget? search;
  final List<Widget> chips;
  final Widget? end;
  final double searchWidth;

  @override
  Widget build(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    final search = this.search;
    final end = this.end;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = Desk.of(context) && box.maxWidth >= Records.tableFrom;
        final choices = chips.isEmpty
            ? null
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: wide
                    ? EdgeInsets.zero
                    : EdgeInsets.symmetric(horizontal: side),
                child: Row(spacing: 8, children: chips),
              );
        if (wide) {
          return Padding(
            padding: EdgeInsets.fromLTRB(side, 4, side, 8),
            child: Row(
              spacing: 14,
              children: [
                if (search != null)
                  SizedBox(
                    width: (box.maxWidth * .32).clamp(200, searchWidth),
                    child: search,
                  ),
                if (choices != null)
                  Expanded(child: choices)
                else
                  const Spacer(),
                ?end,
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (search != null)
              Padding(
                padding: EdgeInsets.fromLTRB(side, 8, side, 8),
                child: search,
              ),
            if (choices != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: choices,
              ),
            if (end != null)
              Padding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 8),
                child: end,
              ),
          ],
        );
      },
    );
  }
}

/// What a list of choices is set to, with an arrow that says it opens. The
/// `child` of a `PopupMenuButton`.
class MenuChoice extends StatelessWidget {
  const MenuChoice(this.label, {super.key, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(minHeight: Desk.of(context) ? 40 : 44),
    padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
    decoration: BoxDecoration(
      color: AppTheme.card(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      border: Border.all(color: AppTheme.inputBorder(context)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon case final icon?) ...[
          Icon(icon, size: 18, color: AppTheme.textSec(context)),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Icon(
          Icons.expand_more_rounded,
          size: 20,
          color: AppTheme.iconMute(context),
        ),
      ],
    ),
  );
}
