import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../utils/desk.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/desk/record_pane.dart';
import '../../../widgets/form_sides.dart';
import '../../../widgets/records.dart';

/// The body of a page, on a computer as wide as the head over it.
class DeskBody extends StatelessWidget {
  const DeskBody({super.key, this.maxWidth, required this.child});

  /// The same as the `maxWidth` of its `PageScaffold`.
  final double? maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) => Desk.of(context)
      ? Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxWidth ?? Responsive.contentMaxWidth(context),
            ),
            child: child,
          ),
        )
      : child;
}

/// Opens what belongs to the record on this page, a bill of a customer: beside
/// it on a big screen, over it where the page would lose its second half.
void openFromPage(
  BuildContext context,
  String route, {
  required Object arguments,
  required String id,
}) {
  final host = context.findAncestorStateOfType<RecordPaneHostState>();
  final width = host?.context.size?.width ?? 0;
  if (!Desk.inPane(context) &&
      width - Desk.paneWidth(width) >= FormSides.fits) {
    openRecord(context, route, arguments: arguments, id: id);
  } else {
    Navigator.of(context).pushNamed(route, arguments: arguments);
  }
}

/// A table among other things on a page: the bills of one customer, the goods of
/// one supplier. [Records] is a whole page and scrolls by itself; this one is as
/// long as its rows, and stands in a panel that has a name.
class PanelTable<T> extends StatefulWidget {
  const PanelTable({
    super.key,
    required this.records,
    required this.columns,
    required this.idOf,
    this.onOpen,
    this.first = 12,
  });

  final List<T> records;
  final List<RecordColumn<T>> columns;
  final String Function(T record) idOf;
  final void Function(T record)? onOpen;

  /// So many are shown until somebody asks for all.
  final int first;

  @override
  State<PanelTable<T>> createState() => _PanelTableState<T>();
}

class _PanelTableState<T> extends State<PanelTable<T>> {
  static const double _gap = 14;

  String? _by;
  bool _down = false;
  bool _all = false;

  /// As in [Records]: once, the other way round, and back to the old order.
  void _sort(RecordColumn<T> column) => setState(() {
    if (_by != column.title) {
      _by = column.title;
      _down = column.end;
    } else if (_down == column.end) {
      _down = !_down;
    } else {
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
      final columns = [
        for (final c in widget.columns)
          if (box.maxWidth >= c.from) c,
      ];
      // Big letters need more room for the same date, as long as the names keep
      // enough of it.
      final fixed = columns.fold(0.0, (sum, c) => sum + (c.width ?? 0));
      final names = columns.where((c) => c.width == null).length;
      final scale = math.min(
        MediaQuery.textScalerOf(context).scale(1),
        (box.maxWidth - _gap * (columns.length - 1) - 110 * names) /
            math.max(1, fixed),
      );
      final records = _inOrder();
      final line = BorderSide(color: AppTheme.dividerC(context));
      final onOpen = widget.onOpen;
      return Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(border: Border(bottom: line)),
              child: SizedBox(
                height: 36 * MediaQuery.textScalerOf(context).scale(1),
                child: _cells(columns, scale, (c) => _heading(context, c)),
              ),
            ),
            for (final record in _all ? records : records.take(widget.first))
              InkWell(
                key: ValueKey(widget.idOf(record)),
                onTap: onOpen == null ? null : () => onOpen(record),
                hoverColor: AppTheme.hoverTint(context),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: isOpenBeside(context, widget.idOf(record))
                        ? AppTheme.primaryTint(context)
                        : null,
                    border: Border(bottom: line),
                  ),
                  child: _cells(columns, scale, (c) => c.cell(context, record)),
                ),
              ),
            if (records.length > widget.first)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _all = !_all),
                    child: Text(
                      _all ? 'Show less' : 'Show all ${records.length}',
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _cells(
    List<RecordColumn<T>> columns,
    double scale,
    Widget Function(RecordColumn<T> column) cell,
  ) => Row(
    children: [
      for (final (i, c) in columns.indexed) ...[
        if (i > 0) const SizedBox(width: _gap),
        if (c.width case final width?)
          SizedBox(width: width * scale, child: _placed(c, cell(c)))
        else
          Expanded(flex: c.flex, child: _placed(c, cell(c))),
      ],
    ],
  );

  Widget _placed(RecordColumn<T> column, Widget child) => Align(
    alignment: column.end ? Alignment.centerRight : Alignment.centerLeft,
    // Without it a cell in a row of its own height fills all there is.
    heightFactor: 1,
    child: child,
  );

  Widget _heading(BuildContext context, RecordColumn<T> column) {
    final active = _by == column.title && column.by != null;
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
            _down ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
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
        child: InkWell(
          onTap: () => _sort(column),
          borderRadius: BorderRadius.circular(AppTheme.radiusXS),
          child: SizedBox(
            height: 32,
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
    );
  }
}
