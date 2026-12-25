import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/desk.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/goods_table.dart';

/// One sum over a table: its name, how much, and maybe a few words.
class DeskSum {
  const DeskSum(this.name, this.value, {this.note = '', this.color});

  final String name;

  /// Already written out.
  final String value;
  final String note;

  /// For a sum that is good or bad news.
  final Color? color;
}

/// The sums over a table on a computer, side by side in one low panel.
///
/// The two cards of a phone were each half a page wide there, with a small
/// number at the left end.
class DeskSums extends StatelessWidget {
  const DeskSums(this.sums, {super.key, this.end});

  final List<DeskSum> sums;

  /// At the right end: a button that goes with the sums.
  final Widget? end;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(18, 11, 18, 11),
    child: Row(
      children: [
        Expanded(
          child: Row(
            children: [
              for (final (i, sum) in sums.indexed) ...[
                if (i > 0)
                  Container(
                    width: 1,
                    height: 36,
                    margin: const EdgeInsets.symmetric(horizontal: 22),
                    color: AppTheme.dividerC(context),
                  ),
                Flexible(child: _sum(context, sum)),
              ],
            ],
          ),
        ),
        if (end case final end?) ...[const SizedBox(width: 16), end],
      ],
    ),
  );

  Widget _sum(BuildContext context, DeskSum sum) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        sum.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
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
          sum.value,
          style: AppTheme.display(
            21,
            color: sum.color ?? AppTheme.textPri(context),
          ),
        ),
      ),
      if (sum.note.isNotEmpty)
        Text(
          sum.note,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: AppTheme.textSec(context)),
        ),
    ],
  );
}

/// The search box over a table on a computer.
class DeskSearch extends StatefulWidget {
  const DeskSearch({super.key, required this.hint, required this.onChanged});

  final String hint;

  /// Without the spaces around it.
  final ValueChanged<String> onChanged;

  @override
  State<DeskSearch> createState() => _DeskSearchState();
}

class _DeskSearchState extends State<DeskSearch> {
  final _words = TextEditingController();

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _words,
    style: TextStyle(color: AppTheme.textPri(context)),
    decoration: InputDecoration(
      hintText: widget.hint,
      prefixIcon: const Icon(Icons.search, size: 20),
      suffixIcon: _words.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Icons.clear, size: 18),
              onPressed: () {
                setState(_words.clear);
                widget.onChanged('');
              },
            ),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
    ),
    onChanged: (words) {
      setState(() {});
      widget.onChanged(words.trim());
    },
  );
}

/// Whether every word of [typed] is in one of [texts], in any order.
bool deskFinds(String typed, Iterable<String> texts) {
  final all = texts.join(' ').toLowerCase();
  return typed.toLowerCase().split(RegExp(r'\s+')).every(all.contains);
}

/// A month with an arrow on each side.
class MonthSwitch extends StatelessWidget {
  const MonthSwitch({super.key, required this.month, required this.onChanged});

  final DateTime month;
  final ValueChanged<DateTime> onChanged;

  /// In a line of tools, beside a record that is open, there is little room.
  Widget _inLine(BuildContext context, Widget name) =>
      Desk.of(context) ? FittedBox(fit: BoxFit.scaleDown, child: name) : name;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      IconButton(
        onPressed: () => onChanged(DateTime(month.year, month.month - 1)),
        icon: const Icon(Icons.chevron_left_rounded),
        tooltip: 'Previous month',
      ),
      Flexible(
        child: ConstrainedBox(
          // So that the arrows stay under the thumb from month to month,
          // whether its name is long or short.
          constraints: const BoxConstraints(minWidth: 176),
          child: _inLine(
            context,
            Text(
              AppDates.of('MMMM yyyy').format(month),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
      ),
      IconButton(
        onPressed: () => onChanged(DateTime(month.year, month.month + 1)),
        icon: const Icon(Icons.chevron_right_rounded),
        tooltip: 'Next month',
      ),
    ],
  );
}

/// A number in a line of a [GoodsTable] that keeps its own text, for forms that
/// keep the number and not a controller.
class DeskNumber extends StatefulWidget {
  const DeskNumber({
    super.key,
    required this.initial,
    required this.label,
    required this.onChanged,
    this.unit,
    this.decimal = false,
    this.focusNode,
    this.onDone,
  });

  final String initial;
  final String label;
  final ValueChanged<String> onChanged;
  final String? unit;
  final bool decimal;
  final FocusNode? focusNode;
  final VoidCallback? onDone;

  @override
  State<DeskNumber> createState() => _DeskNumberState();
}

class _DeskNumberState extends State<DeskNumber> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GoodsField(
    controller: _text,
    label: widget.label,
    unit: widget.unit,
    decimal: widget.decimal,
    focusNode: widget.focusNode,
    onChanged: widget.onChanged,
    onDone: widget.onDone,
  );
}
