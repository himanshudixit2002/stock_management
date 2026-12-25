import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/day_closing_model.dart';
import '../../../models/register_session_model.dart';
import '../../../services/cash_gap.dart';
import '../../../services/day_end.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/sheet_fields.dart';
import '../../../widgets/show_sheet.dart';
import 'drawer_paper.dart';

/// One day as a page of the diary: what was sold, what was paid, whether the cash
/// was right, and the one line somebody wrote about it.
///
/// Days from before the diary, and days nobody closed, look like any other: the
/// bills fill them in.
class DiaryCard extends StatelessWidget {
  const DiaryCard({
    super.key,
    required this.paper,
    required this.symbol,
    required this.isToday,
    this.shifts = const [],
    this.lastYear,
    this.lastYearNote = '',
    this.onWrite,
    this.onClose,
    this.hide = false,
  });

  /// With the facts of the day in it, closed or not.
  final DayClosing paper;
  final String symbol;
  final bool isToday;

  /// Shifts that ended on this day, or run now.
  final List<RegisterSessionModel> shifts;

  /// What was sold on the same day a year ago. Null when that is not known.
  final double? lastYear;
  final String lastYearNote;

  /// Writes the line about the day. Null for whoever may not.
  final VoidCallback? onWrite;

  /// Opens "Close the day". Null for another day, or whoever may not.
  final VoidCallback? onClose;

  /// Somebody looks over the shoulder: no amounts.
  final bool hide;

  String _veiled(String line) =>
      hide ? line.replaceAll(RegExp(r'\d[\d,.]*\d|\d'), '•••') : line;

  @override
  Widget build(BuildContext context) {
    final lines = [
      for (final line in dayCard(paper, symbol: symbol, isToday: isToday))
        if (line != paper.note) line,
    ];
    final gap = paper.gap;
    const quiet = TextStyle(fontSize: 13, height: 1.45, color: SlipPaint.quiet);
    final facts = [
      if (paper.isClosed)
        'Closed at ${AppDates.time.format(paper.closedAt!)}'
            '${paper.closedByName.isEmpty ? '' : ' by ${paper.closedByName}'}'
      else if (!isToday && paper.bills > 0 && shifts.isEmpty)
        'Cash not counted',
      for (final count in paper.earlier)
        'Counted at ${AppDates.time.format(count.at)}'
            '${count.by.isEmpty ? '' : ' by ${count.by}'} too: '
            '${_veiled(Money.short(symbol, count.counted))}',
    ];
    return TornPaper(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, line) in lines.indexed)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 5),
              child: Text(
                _veiled(line),
                style: i == 0
                    ? AppTheme.display(22, color: SlipPaint.ink, height: 1.2)
                    : const TextStyle(
                        fontSize: 14.5,
                        height: 1.4,
                        color: SlipPaint.ink,
                      ),
              ),
            ),
          // The count of the day was the count of its one shift.
          if (shifts.length > 1 || !paper.isCounted)
            for (final shift in shifts) _shift(context, shift),
          if (paper.note.isNotEmpty)
            InkWell(
              onTap: onWrite,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  paper.note,
                  style: const TextStyle(
                    fontSize: 16.5,
                    height: 1.3,
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w600,
                    color: SlipPaint.pen,
                  ),
                ),
              ),
            ),
          if (facts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(facts.join('\n'), style: quiet),
            ),
          if (lastYear case final lastYear? when lastYear > .5)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                [
                  'Last year on this day '
                      '${_veiled(Money.short(symbol, lastYear.round()))}',
                  if (lastYearNote.isNotEmpty) lastYearNote,
                ].join(', '),
                style: quiet.copyWith(
                  fontWeight: FontWeight.w600,
                  color: SlipPaint.ink,
                ),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  children: [
                    if (onClose != null)
                      _button(
                        const Key('diary-close'),
                        Icons.nights_stay_rounded,
                        paper.isClosed ? 'Open the card' : 'Close the day',
                        onClose!,
                      ),
                    if (paper.lines.isNotEmpty && !hide)
                      _button(
                        const Key('diary-count'),
                        Icons.receipt_long_rounded,
                        'See the count',
                        () => _showCount(context),
                      ),
                    if (onWrite != null && paper.note.isEmpty)
                      _button(
                        const Key('diary-write'),
                        Icons.edit_rounded,
                        'Write a line',
                        onWrite!,
                      ),
                  ],
                ),
              ),
              if (gap != null && isRight(gap)) const RightStamp(),
            ],
          ),
        ],
      ),
    );
  }

  /// What there should have been in the drawer, line by line.
  void _showCount(BuildContext context) => showSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: Responsive.sheetConstraints(context),
    backgroundColor: Colors.transparent,
    builder: (_) => SlideUpSheet(
      title: 'The count',
      subtitle: AppDates.of('EEEE, d MMMM').format(paper.day),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
        child: DrawerPaper(
          symbol: symbol,
          start: paper.start,
          lines: paper.lines,
          shouldBe: paper.shouldBe,
          counted: paper.counted,
        ),
      ),
    ),
  );

  static Widget _button(
    Key key,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) => TextButton.icon(
    key: key,
    style: TextButton.styleFrom(
      foregroundColor: SlipPaint.pen,
      padding: const EdgeInsets.fromLTRB(2, 8, 10, 8),
      minimumSize: const Size(44, 44),
    ),
    onPressed: onTap,
    icon: Icon(icon, size: 18),
    label: Text(label),
  );

  Widget _shift(BuildContext context, RegisterSessionModel shift) => InkWell(
    onTap: () => Navigator.pushNamed(
      context,
      AppRoutes.registerSessionDetail,
      arguments: shift.id,
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Expanded(
            child: Text(
              shift.registerName,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: SlipPaint.ink,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            shift.isOpen
                ? 'Open'
                : isRight(shift.variance)
                ? 'Right'
                : _veiled(gapWords(symbol, shift.variance)),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: shift.isOpen
                  ? SlipPaint.quiet
                  : isRight(shift.variance)
                  ? SlipPaint.right
                  : SlipPaint.apart,
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: SlipPaint.quiet,
          ),
        ],
      ),
    ),
  );
}

/// Asks for the one line about a day. Null when nothing was changed.
Future<String?> askDayNote(BuildContext context, String before) async {
  final controller = TextEditingController(text: before);
  final said = await showSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: Responsive.sheetConstraints(context),
    backgroundColor: Colors.transparent,
    builder: (context) => SheetFields(
      controllers: [controller],
      child: SlideUpSheet(
        title: 'One line about the day',
        subtitle: 'You read it again next year.',
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            MediaQuery.viewInsetsOf(context).bottom + 20,
          ),
          child: Column(
            children: [
              TextField(
                key: const Key('day-note'),
                controller: controller,
                autofocus: true,
                inputFormatters: [LengthLimitingTextInputFormatter(80)],
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (text) => Navigator.pop(context, text),
                decoration: const InputDecoration(
                  labelText: 'What was it like?',
                  hintText: 'Rain, fair, wedding season',
                ),
              ),
              const SizedBox(height: 18),
              ShimmerButton(
                label: 'Save',
                onPressed: () => Navigator.pop(context, controller.text),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  final text = said?.trim();
  return text == null || text == before.trim() ? null : text;
}
