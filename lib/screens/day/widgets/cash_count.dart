import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../services/cash_drawer.dart';
import '../../../services/cash_gap.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/money_input.dart';
import '../../../widgets/glass_panel.dart';
import 'drawer_paper.dart';
import 'notes_pad.dart';

/// What somebody has counted and answered so far.
class CountDraft extends ChangeNotifier {
  double? _counted;
  Map<int, int> _pad = const {};
  final Map<String, bool> _told = {};
  String _why = '';
  double? _start;

  /// What lies in the drawer, or null while it is not counted.
  double? get counted => _counted;

  /// How many of each note. Empty when somebody wrote only the sum.
  Map<int, int> get pad => _pad;

  /// Which money was in this drawer, and which was not.
  Map<String, bool> get told => Map.unmodifiable(_told);

  /// What the difference was, when nobody could put it right.
  String get why => _why;

  /// What was in the drawer in the morning, at the very first count.
  double? get start => _start;

  void count(double value, Map<int, int> pad, {double? start}) {
    _counted = value;
    _pad = pad;
    _start = start ?? _start;
    _why = '';
    notifyListeners();
  }

  void again() {
    _counted = null;
    _why = '';
    notifyListeners();
  }

  void tell(String moneyId, {required bool isHere}) {
    _told[moneyId] = isHere;
    notifyListeners();
  }

  void say(String why) {
    _why = why;
    notifyListeners();
  }
}

/// Counting the drawer: first what is in it, and only then what there should be.
class CashCount extends StatefulWidget {
  const CashCount({
    super.key,
    required this.draft,
    required this.drawer,
    required this.symbol,
    this.startLabel = 'At the start',
    this.onLine,
    this.below,
  });

  final CountDraft draft;
  final CashDrawer drawer;
  final String symbol;
  final String startLabel;
  final void Function(DrawerLine line)? onLine;

  /// Under the paper, once it is counted: what a difference could be.
  final Widget? below;

  @override
  State<CashCount> createState() => _CashCountState();
}

class _CashCountState extends State<CashCount> {
  final _amount = TextEditingController();
  final _start = TextEditingController();
  late Map<int, int> _pad = {...widget.draft.pad};
  late bool _byNotes = _pad.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (widget.draft.counted case final counted?) {
      _amount.text = _plain(counted);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _start.dispose();
    super.dispose();
  }

  static String _plain(double v) =>
      v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);

  void _check() {
    final value = readAmount(_amount.text);
    if (value == null) {
      showErrorSnackBar(context, 'Not counted yet. Write how much there is.');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.lightImpact();
    widget.draft.count(
      value,
      // Typed over by hand, the notes are not what was counted.
      (padTotal(_pad) - value).abs() < .005 ? _pad : const {},
      start: readAmount(_start.text),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.draft,
    builder: (context, _) =>
        widget.draft.counted == null ? _asking(context) : _counted(context),
  );

  Widget _asking(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Count the drawer', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          'Notes and coins. Then you see how much there should be.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('drawer-count'),
          controller: _amount,
          inputFormatters: amountInput,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _check(),
          style: AppTheme.display(30, color: AppTheme.textPri(context)),
          decoration: InputDecoration(
            labelText: 'Money in the drawer',
            prefixText: '${widget.symbol} ',
          ),
        ),
        if (_byNotes) ...[
          const SizedBox(height: 12),
          NotesPad(
            symbol: widget.symbol,
            pad: _pad,
            onChanged: (pad) {
              _pad = pad;
              _amount.text = pad.isEmpty ? '' : _plain(padTotal(pad));
            },
          ),
        ],
        if (widget.drawer.start == null) ...[
          const SizedBox(height: 14),
          TextField(
            key: const Key('drawer-start'),
            controller: _start,
            inputFormatters: amountInput,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'In it this morning, if you know',
              prefixText: '${widget.symbol} ',
            ),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextButton(
                key: const Key('by-notes'),
                style: TextButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                onPressed: () => setState(() => _byNotes = !_byNotes),
                child: Text(_byNotes ? 'Only the sum' : 'Count note by note'),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const Key('drawer-check'),
              onPressed: _check,
              child: const Text('Check'),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _counted(BuildContext context) {
    final draft = widget.draft;
    final drawer = widget.drawer;
    final counted = draft.counted!;
    final shouldBe = drawer.shouldBe;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DrawerPaper(
          symbol: widget.symbol,
          start: drawer.start,
          startLabel: widget.startLabel,
          lines: drawer.lines,
          shouldBe: shouldBe,
          counted: counted,
          onLine: widget.onLine,
        ),
        if (shouldBe == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
              'This is the first count. From the next one on, the app can say '
              'how much there should be.',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          )
        else if (!isRight(counted - shouldBe))
          ?widget.below,
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: AppTheme.flushText,
            onPressed: draft.again,
            child: const Text('Count again'),
          ),
        ),
      ],
    );
  }
}
