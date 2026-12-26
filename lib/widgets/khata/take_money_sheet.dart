import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../models/khata_model.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/khata_provider.dart';
import '../../services/khata_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/khata.dart';
import '../../utils/khata_words.dart';
import '../../utils/money_input.dart';
import '../../utils/owe_round.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_clock.dart';
import '../../utils/upi_payment_helper.dart';
import '../animations.dart';
import '../brand/toy_elephant.dart';
import '../show_sheet.dart';
import '../upi_qr_view.dart';
import 'khata_data.dart';
import 'khata_paper.dart';
import 'khata_share.dart';
import 'khata_slip.dart';

/// Takes money from [party], or pays a supplier. Returns the slip once there is
/// one.
///
/// One amount is typed, and it runs down the debts by itself: nobody has to
/// choose, tick or settle a bill. [first] is a bill they name, or
/// [Debt.oldBalance]. [instead] is a slip that was struck through because of its
/// amount: everything on it is filled in again, and its day stays.
Future<ReceiptModel?> showTakeMoney(
  BuildContext context,
  KhataParty party, {
  String first = '',
  ReceiptModel? instead,
}) => showSheet<ReceiptModel>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: Responsive.sheetConstraints(context),
  backgroundColor: Colors.transparent,
  builder: (_) => TakeMoneySheet(party: party, first: first, instead: instead),
);

class TakeMoneySheet extends StatefulWidget {
  const TakeMoneySheet({
    super.key,
    required this.party,
    this.first = '',
    this.instead,
  });

  final KhataParty party;
  final String first;
  final ReceiptModel? instead;

  @override
  State<TakeMoneySheet> createState() => _TakeMoneySheetState();
}

class _TakeMoneySheetState extends State<TakeMoneySheet> {
  /// One slip for this sheet, however often the button is pressed.
  late final String _receiptId = khatasOf(context, listen: false).newId();

  late final _amount = TextEditingController(
    text: _typed(widget.instead?.amount ?? 0),
  );
  late final _other = TextEditingController(
    text: _typed(widget.instead?.ways.elementAtOrNull(1)?.amount ?? 0),
  );
  late final _reference = TextEditingController(
    text: widget.instead?.ways
        .map((way) => way.reference)
        .where((words) => words.isNotEmpty)
        .firstOrNull,
  );
  late final _note = TextEditingController(text: widget.instead?.note);
  final _amountFocus = FocusNode();
  final _otherFocus = FocusNode();

  late String _method = widget.instead?.ways.firstOrNull?.method ?? 'cash';

  /// The second way, when they pay in two.
  late String? _second = widget.instead?.ways.elementAtOrNull(1)?.method;
  late String _first = widget.first;
  bool _letGo = false;

  /// What to do with too much. Not chosen yet: change for cash, kept for the rest.
  bool? _keep;

  /// The day it was given, when that is not today.
  late DateTime? _day = switch (widget.instead?.date) {
    final day? when !DateUtils.isSameDay(day, DateTime.now()) => day,
    _ => null,
  };
  late bool _more = _day != null || (widget.instead?.note ?? '').isNotEmpty;
  bool _saving = false;
  String? _problem;
  TakenMoney? _taken;

  static const _methods = ['cash', 'upi', 'card', 'bank', 'cheque'];

  static String _typed(double v) => v <= 0
      ? ''
      : v == v.roundToDouble()
      ? '${v.round()}'
      : v.toStringAsFixed(2);

  bool get _customer => widget.party.side == KhataSide.customer;

  final _qrKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    for (final field in [_amountFocus, _otherFocus]) {
      field.addListener(() {
        if (!_amountFocus.hasFocus && !_otherFocus.hasFocus) _showQr();
      });
    }
  }

  /// All of it in view, once the keyboard has gone: half a QR cannot be scanned.
  void _showQr() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final qr = _qrKey.currentContext;
    if (!mounted || qr == null) return;
    Scrollable.ensureVisible(
      qr,
      alignment: 1,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      duration: reduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
    );
  });

  @override
  void dispose() {
    _amount.dispose();
    _other.dispose();
    _reference.dispose();
    _note.dispose();
    _amountFocus.dispose();
    _otherFocus.dispose();
    super.dispose();
  }

  double get _given => readAmount(_amount.text) ?? 0;
  double get _otherPart => readAmount(_other.text) ?? 0;

  /// The amount by its ways. In two parts the second is typed and the first is
  /// the rest.
  List<MoneyWay> _ways(double total) {
    final second = _second;
    final reference = _reference.text.trim();
    MoneyWay way(String method, double amount) =>
        MoneyWay(method, amount, reference: method == 'cash' ? '' : reference);
    if (second == null) return [if (total > 0) way(_method, total)];
    final part = math.min(_otherPart, total);
    return [
      if (total - part >= 0.005) way(_method, fromPaise(toPaise(total - part))),
      if (part > 0) way(second, part),
    ];
  }

  MoneySpread _spread(KhataView view, {double? given, bool letGo = false}) {
    final amount = given ?? _given;
    MoneySpread at(double mercy) => spreadMoney(
      debts: openDebts(bills: view.open, khata: view.khata, first: _first),
      ways: _ways(amount),
      freeKept: view.khata?.freeKept ?? 0,
      heldKept: view.khata?.keptForSlips ?? 0,
      letGo: mercy,
    );
    final plain = at(0);
    return letGo ? at(fromPaise(plain.open)) : plain;
  }

  String get _symbol => Money.symbolOf(context, listen: false);
  String _money(int paise) => Money.short(_symbol, fromPaise(paise));

  /// Whether what is too much stays here. Cash is change, unless there was nothing
  /// to pay: then they came to leave it. Nothing can be kept for somebody the shop
  /// does not know.
  bool _keepsRest(MoneySpread spread) =>
      widget.party.id.isNotEmpty &&
      (_keep ??
          (spread.lines.isEmpty || (_method != 'cash' && _second == null)));

  /// The till it went into. Money of another day is not in the drawer that is
  /// open now, or its count would miss it in the evening.
  String _shift() {
    final day = _day;
    if (day == null) return openShiftOf(context);
    final was = widget.instead;
    return was != null && was.date == day ? was.registerSessionId : '';
  }

  Future<void> _take(KhataView view) async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    final typed = _spread(view);
    final over = typed.keptNow;
    final change = over > 0 && !_keepsRest(typed) ? over : 0;
    final amount = fromPaise(toPaise(_given) - change);
    final khatas = khatasOf(context, listen: false);
    setState(() {
      _saving = true;
      _problem = null;
    });
    final ask = TakeMoney(
      receiptId: _receiptId,
      party: widget.party,
      ways: _ways(amount),
      openBillIds: [for (final b in view.open) b.id],
      letGo: _letGo ? fromPaise(typed.open) : 0,
      first: _first,
      owedOnScreen: view.owed,
      takenBy: khatas.actor,
      at: _day ?? DateTime.now(),
      registerSessionId: _shift(),
      note: _note.text.trim(),
    );
    try {
      final taken = await khatas.take(
        ask,
        invoices: allBills(context, listen: false),
      );
      if (!mounted) return;
      unawaited(
        taken.receipt.owedAfter.abs() < 0.005
            ? HapticFeedback.heavyImpact()
            : HapticFeedback.mediumImpact(),
      );
      setState(() {
        _saving = false;
        _taken = taken;
      });
    } on KhataException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _problem = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final taken = _taken;
    return SlideUpSheet(
      title: taken == null
          ? 'Money ${_customer ? 'from' : 'for'} ${_short(widget.party.name)}'
          : null,
      showCloseButton: taken == null,
      child: AnimatedSwitcher(
        duration: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 260),
        child: taken == null ? _form(context) : _done(context, taken),
      ),
    );
  }

  /// The khata behind the sheet has the whole name.
  static String _short(String name) {
    final n = name.trim();
    return n.length <= 26 ? n : '${n.substring(0, 24).trimRight()}…';
  }

  // --- Typing -------------------------------------------------------------------

  Widget _form(BuildContext context) {
    final view = viewToPay(context, widget.party, billId: widget.first);
    final rights = KhataRights.of(context);
    final spread = _spread(view, letGo: _letGo);
    final debts = [for (final line in spread.lines) line.debt.left];
    final owed =
        debts.fold(0, (a, b) => a + b) - toPaise(view.khata?.freeKept ?? 0);
    final given = toPaise(_given);
    final can = given > 0 || (_letGo && spread.letGo > 0);
    final inset = MediaQuery.viewInsetsOf(context).bottom;

    return Column(
      key: const ValueKey('form'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: ListView(
            shrinkWrap: true,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
            children: [
              _amountField(view),
              const SizedBox(height: 10),
              _quick(owed),
              const SizedBox(height: 14),
              if (spread.lines.isNotEmpty)
                _DebtList(
                  spread: spread,
                  words: KhataWords(widget.party.side, _symbol),
                  onFirst: (debt) {
                    HapticFeedback.selectionClick();
                    setState(() => _first = _first == debt.key ? '' : debt.key);
                  },
                ),
              if (spread.usedKept > 0)
                _Quiet(
                  _customer
                      ? '${_money(spread.usedKept)} that you hold for them is used '
                            'first.'
                      : '${_money(spread.usedKept)} that they hold for you is used '
                            'first.',
                ),
              ..._afterwards(spread, rights),
              const SizedBox(height: 14),
              _how(),
              if (_more) ..._moreFields(),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            6,
            20,
            (inset > 0 ? inset - MediaQuery.paddingOf(context).bottom : 0) + 14,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_problem != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _problem!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.danger(context),
                      ),
                    ),
                  ),
                ),
              if (_says(spread, given) case final words when words.isNotEmpty)
                _Outcome(text: words),
              ShimmerButton(
                key: const Key('take-money'),
                label: _saving
                    ? 'Saving'
                    : given == 0 && _letGo
                    ? 'Let ${_money(spread.letGo)} go'
                    : _button(spread, given),
                onPressed: can && !_saving && _partsFit && !_partMissing
                    ? () => _take(view)
                    : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// In two parts, the second cannot be more than all of it.
  bool get _partsFit => _second == null || _otherPart <= _given;

  /// Whoever chose two ways and typed no second part has forgotten it. The slip
  /// would say that all of it was cash.
  bool get _partMissing => _second != null && _otherPart <= 0 && _given > 0;

  String _button(MoneySpread spread, int given) {
    final verb = _customer ? 'Take' : 'Pay';
    if (given == 0) return _customer ? 'Take money' : 'Pay';
    final change = spread.keptNow > 0 && !_keepsRest(spread)
        ? spread.keptNow
        : 0;
    return '$verb ${_money(given - change)}';
  }

  /// The one sentence that matters: what is left after this.
  String _says(MoneySpread spread, int given) {
    if (_partMissing) return 'How much of it was by ${wayName(_second!)}?';
    if (given == 0 && !_letGo) {
      return spread.lines.isEmpty
          ? (_customer
                ? 'Nothing is left to pay. What they give now is kept for later.'
                : 'Nothing is left to pay. What you give now is for later.')
          : spread.lines.length > 1
          ? 'Oldest first. Tap a line to pay that one first.'
          : '';
    }
    if (spread.keptNow > 0) {
      final over = _money(spread.keptNow);
      if (spread.lines.isEmpty && _keepsRest(spread)) {
        return _customer
            ? 'You keep $over for them.'
            : 'They keep $over for you.';
      }
      return _keepsRest(spread)
          ? 'All clear, and $over is kept for the next bill.'
          : _customer
          ? 'All clear. Give $over back.'
          : 'All clear. Take $over back.';
    }
    if (spread.open == 0) {
      return spread.letGo >= 100
          ? 'All clear. ${_money(spread.letGo)} is let go.'
          : 'All clear!';
    }
    return '${_money(spread.open)} will be left.';
  }

  Widget _amountField(KhataView view) => TextField(
    key: const Key('take-amount'),
    controller: _amount,
    focusNode: _amountFocus,
    autofocus: true,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: const [AmountInput()],
    textInputAction: TextInputAction.done,
    style: AppTheme.display(44, color: AppTheme.textPri(context)),
    decoration: InputDecoration(
      hintText: '0',
      hintStyle: AppTheme.display(44, color: AppTheme.textMute(context)),
      prefixText: '$_symbol ',
      prefixStyle: AppTheme.display(28, color: AppTheme.textTer(context)),
      labelText: _customer ? 'How much did they give?' : 'How much do you pay?',
      floatingLabelBehavior: FloatingLabelBehavior.always,
      contentPadding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
    ),
    onChanged: (_) => setState(() {
      _problem = null;
      _letGo = false;
    }),
    onSubmitted: (_) {
      if (Desk.of(context) && _given > 0 && _partsFit && !_partMissing) {
        unawaited(_take(view));
      }
    },
  );

  /// All of it, and the notes people hand over.
  Widget _quick(int owed) {
    final notes = [
      for (final note in const [100, 200, 500, 1000, 2000, 5000])
        if (note * 100 != owed && (owed <= 0 || note * 100 < owed * 2)) note,
    ];
    final shown = notes.length > 4 ? notes.sublist(notes.length - 4) : notes;
    void put(double amount) {
      HapticFeedback.selectionClick();
      final text = amount == amount.roundToDouble()
          ? '${amount.round()}'
          : amount.toStringAsFixed(2);
      setState(() {
        _amount.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
        _letGo = false;
        _problem = null;
      });
    }

    return Wrap(
      spacing: 8,
      children: [
        if (owed > 0)
          ActionChip(
            label: Text('All ${_money(owed)}'),
            onPressed: () => put(fromPaise(owed)),
          ),
        for (final note in shown)
          ActionChip(
            label: Text(Money.short(_symbol, note)),
            onPressed: () => put(note.toDouble()),
          ),
      ],
    );
  }

  // --- A little missing, or too much ------------------------------------------------

  List<Widget> _afterwards(MoneySpread spread, KhataRights rights) {
    final open = _letGo ? spread.letGo : spread.open;
    if (spread.keptNow > 0 && spread.lines.isNotEmpty) {
      final over = _money(spread.keptNow);
      return [
        const SizedBox(height: 12),
        Text(
          '$over more than the khata',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPri(context),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: Text(_customer ? 'Give $over back' : 'Take $over back'),
              selected: !_keepsRest(spread),
              onSelected: (_) => setState(() => _keep = false),
            ),
            if (widget.party.id.isNotEmpty)
              ChoiceChip(
                label: const Text('Keep it for the next bill'),
                selected: _keepsRest(spread),
                onSelected: (_) => setState(() => _keep = true),
              ),
          ],
        ),
      ];
    }
    // Only the last bit is worth the question, not half of the debt.
    final given = toPaise(_given);
    final worth = _letGo || (given > 0 && open >= 100 && open * 5 <= given);
    if (!worth || open <= 0 || !_customer) return const [];
    final allowed = rights.correct || open <= toPaise(KhataRights.mostToLetGo);
    return [
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: FilterChip(
          key: const Key('let-go'),
          label: Text(
            _letGo
                ? '${_money(open)} is let go'
                : 'Let the last ${_money(open)} go?',
          ),
          selected: _letGo,
          onSelected: (on) {
            if (on && !allowed) {
              setState(
                () => _problem =
                    'You can let '
                    '${Money.short(_symbol, KhataRights.mostToLetGo)} go. '
                    '${askOwner(context)} for more.',
              );
              return;
            }
            HapticFeedback.selectionClick();
            setState(() => _letGo = on);
          },
        ),
      ),
    ];
  }

  // --- How it is paid ----------------------------------------------------------------

  static final _link = TextButton.styleFrom(
    minimumSize: const Size(0, 44),
    padding: const EdgeInsets.symmetric(horizontal: 4),
  );

  Widget _how() {
    final second = _second;
    Widget chips(String chosen, ValueChanged<String> choose, {String? not}) =>
        Wrap(
          spacing: 8,
          children: [
            for (final method in _methods)
              if (method != not)
                ChoiceChip(
                  label: Text(wayName(method)),
                  selected: chosen == method,
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    setState(() => choose(method));
                    if (method != 'upi' || _otherFocus.hasFocus) return;
                    FocusScope.of(context).unfocus();
                    _showQr();
                  },
                ),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        chips(_method, (m) {
          _method = m;
          if (_second == m) _second = null;
        }),
        const SizedBox(height: 8),
        Wrap(
          spacing: 14,
          children: [
            if (second == null)
              TextButton(
                style: _link,
                onPressed: _given <= 0
                    ? null
                    : () {
                        setState(() {
                          _second = _method == 'cash' ? 'upi' : 'cash';
                          _other.clear();
                        });
                        _otherFocus.requestFocus();
                      },
                child: const Text('In two ways'),
              ),
            if (!_more)
              TextButton(
                style: _link,
                onPressed: () => setState(() => _more = true),
                child: const Text('Another day, or a note'),
              ),
          ],
        ),
        if (second != null) ...[
          Text(
            'And the other part',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSec(context),
            ),
          ),
          const SizedBox(height: 6),
          chips(second, (m) => _second = m, not: _method),
          const SizedBox(height: 10),
          // Its own node for a screen reader. Melted into one with the words around
          // it, the browser emptied the field whenever those words changed.
          Semantics(
            container: true,
            child: TextField(
              key: const Key('take-other'),
              controller: _other,
              focusNode: _otherFocus,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: const [AmountInput()],
              decoration: InputDecoration(
                labelText: 'By ${wayName(second)}',
                prefixText: '$_symbol ',
                helperText: _partsFit
                    ? '${_money(toPaise(_given) - toPaise(_otherPart))} '
                          'by ${wayName(_method)}'
                    : null,
                errorText: _partsFit ? null : 'This is more than all of it',
                suffixIcon: IconButton(
                  tooltip: 'Not in two ways',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() => _second = null),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
        ],
        if (_method == 'upi' || second == 'upi') _qr(),
        if (_method == 'cheque' || second == 'cheque')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              container: true,
              child: TextField(
                controller: _reference,
                decoration: const InputDecoration(
                  labelText: 'Cheque number, if you want',
                ),
              ),
            ),
          ),
        if (_method == 'cash' && toPaise(_given) >= 200000 * 100)
          const _Quiet(
            'The law does not allow 2 lakh or more in cash from one person in a '
            'day.',
          ),
      ],
    );
  }

  /// With exactly this amount in it, to be held out to them.
  Widget _qr() {
    if (!_customer) return const SizedBox.shrink();
    final bs = context.watch<BillingSettingsProvider>().settings;
    if (!UpiPaymentHelper.isValidVpa(bs.upiId)) {
      return const _Quiet(
        'Write your UPI ID in Settings, and a QR shows here.',
      );
    }
    final part = switch (_second) {
      null => _given,
      'upi' => _otherPart,
      _ => _given - _otherPart,
    };
    final code = UpiPaymentHelper.payloadForCustomerDue(
      settings: bs,
      amount: part,
      transactionNote: widget.party.name,
    );
    return Padding(
      key: _qrKey,
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          // Its place is there before the amount is. Coming with the first figure
          // it pushed the sheet up under the finger, and with a screen reader on,
          // the browser lost what was typed.
          if (code.isEmpty)
            Container(
              width: 166,
              height: 166,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.well(context),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Type how much, and the QR is here',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: AppTheme.textSec(context),
                ),
              ),
            )
          else
            UpiQrView(data: code, size: 150),
          const SizedBox(height: 6),
          Text(
            code.isEmpty
                ? bs.upiId
                : '${Money.short(_symbol, part)} to ${bs.upiId}',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
          ),
        ],
      ),
    );
  }

  List<Widget> _moreFields() => [
    const SizedBox(height: 8),
    OutlinedButton.icon(
      onPressed: () async {
        final now = DateTime.now();
        final day = await showDatePicker(
          context: context,
          initialDate: _day ?? now,
          firstDate: DateTime(now.year - 2),
          lastDate: now,
        );
        if (day == null || !mounted) return;
        setState(
          () => _day = DateUtils.isSameDay(day, now)
              ? null
              // Noon: after the bills of that morning, before the evening count.
              : DateTime(day.year, day.month, day.day, 12),
        );
      },
      icon: const Icon(Icons.event_rounded, size: 18),
      label: Text(_day == null ? 'Today' : AppDates.day.format(_day!)),
    ),
    const SizedBox(height: 10),
    TextField(
      controller: _note,
      maxLength: 120,
      decoration: const InputDecoration(labelText: 'Note', counterText: ''),
    ),
  ];

  // --- Done -------------------------------------------------------------------------

  /// All that came in today, and who is next.
  Widget _soFar(BuildContext context, ReceiptModel slip) {
    final slips = khatasOf(context).receipts;
    final now = ShopClock.now();
    final today = cameInOn(now, [
      ...slips,
      // The list of slips can be a moment behind.
      if (!slips.any((r) => r.id == slip.id)) slip,
    ]);
    final toAsk = roundOf(
      oweBook(context),
      now: now,
    ).where((row) => row.isTurn && row.owed.partyId != widget.party.id).length;
    return Text(
      cameInWords(Money.short(_symbol, today), toAsk),
      key: const Key('came-in-today'),
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 14,
        height: 1.4,
        fontWeight: FontWeight.w600,
        color: AppTheme.textPri(context),
      ),
    );
  }

  Widget _done(BuildContext context, TakenMoney taken) {
    final bs = context.watch<BillingSettingsProvider>().settings;
    final slip = taken.receipt;
    final clear = slip.owedAfter.abs() < 0.005;
    return SingleChildScrollView(
      key: const ValueKey('done'),
      padding: EdgeInsets.fromLTRB(
        20,
        8,
        20,
        14 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (clear && _customer) ...[
            const Center(
              child: ToyElephant(
                width: 104,
                load: ElephantLoad.box,
                happy: true,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${widget.party.name} has paid everything',
              textAlign: TextAlign.center,
              style: AppTheme.display(20, color: AppTheme.textPri(context)),
            ),
            const SizedBox(height: 12),
          ],
          KhataSlip(
            receipt: slip,
            symbol: _symbol,
            shop: bs.businessName,
            isWaiting: taken.isWaiting,
            isNew: true,
          ),
          if (_customer && KhataRights.of(context).seeWhoOwes) ...[
            const SizedBox(height: 12),
            _soFar(context, slip),
          ],
          const SizedBox(height: 16),
          if (_customer) ...[
            ShimmerButton(
              label: 'Send on WhatsApp',
              icon: Icons.chat_rounded,
              onPressed: () => sendSlip(context, slip),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => printSlip(context, slip),
                  icon: const Icon(Icons.print_rounded, size: 18),
                  label: const Text('Print'),
                ),
              ),
              Expanded(
                child: OutlinedButton(
                  key: const Key('slip-done'),
                  onPressed: () => Navigator.pop(context, slip),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        height: 1.4,
        color: AppTheme.textSec(context),
      ),
    ),
  );
}

/// What is left after this, right above the button.
class _Outcome extends StatelessWidget {
  const _Outcome({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      liveRegion: true,
      child: AnimatedSwitcher(
        duration: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        child: Text(
          text,
          key: ValueKey(text),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            height: 1.35,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPri(context),
          ),
        ),
      ),
    ),
  );
}

/// Everything that is open, on the paper of the khata. While the amount is typed a
/// pen runs down it: what is paid is crossed out, the last one in part.
class _DebtList extends StatelessWidget {
  const _DebtList({
    required this.spread,
    required this.words,
    required this.onFirst,
  });

  final MoneySpread spread;
  final KhataWords words;
  final void Function(Debt debt) onFirst;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: ColoredBox(
      color: KhataPaint.paper,
      child: LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, line) in spread.lines.indexed)
              _DebtLine(
                key: ValueKey(line.debt.key),
                line: line,
                words: words,
                delay: i,
                width: box.maxWidth,
                onTap: spread.lines.length < 2
                    ? null
                    : () => onFirst(line.debt),
              ),
          ],
        ),
      ),
    ),
  );
}

class _DebtLine extends StatelessWidget {
  const _DebtLine({
    super.key,
    required this.line,
    required this.words,
    required this.delay,
    required this.width,
    this.onTap,
  });

  final SpreadLine line;
  final KhataWords words;
  final int delay;

  /// Of the whole line.
  final double width;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final debt = line.debt;
    final share = debt.left == 0 ? 0.0 : 1 - line.after / debt.left;
    final name = debt.isOld ? 'Old balance' : 'Bill ${debt.number}';
    final day = debt.day == null ? '' : shortDay(debt.day!);
    final part = share > 0 && !line.isDone;
    final still = reduceMotion(context);
    return Semantics(
      button: onTap != null,
      label:
          '${[name, if (day.isNotEmpty) day].join(' ')}, '
          '${words.money(debt.left)}'
          '${line.isDone
              ? ', paid'
              : part
              ? ', ${words.money(line.after)} left'
              : ''}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: share),
            duration: still
                ? Duration.zero
                : Duration(milliseconds: 220 + math.min(delay, 6) * 35),
            curve: Curves.easeOutCubic,
            builder: (context, t, child) => CustomPaint(
              painter: _PenStroke(t, isDone: line.isDone),
              child: child,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: name,
                          children: [
                            if (day.isNotEmpty)
                              TextSpan(
                                text: '  $day',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                  color: KhataPaint.quiet,
                                ),
                              ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: KhataPaint.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: width * .52),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          part
                              ? '${words.money(debt.left - line.after)} of '
                                    '${words.money(debt.left)}'
                              : words.money(debt.left),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            fontFeatures: AppTheme.tabular,
                            color: line.isDone || part
                                ? KhataPaint.got
                                : KhataPaint.pen,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 24,
                      child: line.isDone
                          ? const Icon(
                              Icons.check_rounded,
                              size: 18,
                              color: KhataPaint.got,
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The line across a debt, as far as the money reaches, and the green of money
/// behind it.
class _PenStroke extends CustomPainter {
  const _PenStroke(this.share, {required this.isDone});

  final double share;

  /// The money reaches all of it. Else it is not crossed out.
  final bool isDone;

  @override
  void paint(Canvas canvas, Size size) {
    if (share > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width * share, size.height),
        Paint()..color = const Color(0xFFD9EFDD),
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - 1, size.width, 1),
      Paint()..color = KhataPaint.rule,
    );
    if (share <= 0 || !isDone) return;
    // Through the name and not through the amount. By hand it is never level.
    final y = size.height / 2;
    final end = 10 + size.width * .44 * share;
    canvas.drawPath(
      Path()
        ..moveTo(10, y + 1.5)
        ..quadraticBezierTo((10 + end) / 2, y - 2, end, y - .5),
      Paint()
        ..color = KhataPaint.got.withValues(alpha: .7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_PenStroke old) =>
      old.share != share || old.isDone != isDone;
}
