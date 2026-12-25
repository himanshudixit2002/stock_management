import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/khata_model.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/khata_provider.dart' show KhataView;
import '../../providers/vendor_provider.dart';
import '../../services/khata_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/khata.dart';
import '../../utils/khata_words.dart';
import '../../utils/money_input.dart';
import '../../utils/responsive.dart';
import '../animations.dart';
import '../app_list_row.dart';
import '../brand/toy_block.dart';
import '../searchable_picker.dart';
import '../show_sheet.dart';
import 'khata_data.dart';
import 'khata_share.dart';
import 'khata_slip.dart';
import 'take_money_sheet.dart';

Future<T?> _sheet<T>(BuildContext context, WidgetBuilder builder) =>
    showSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: Colors.transparent,
      builder: builder,
    );

/// Room for the keyboard under a sheet with fields.
EdgeInsets _room(BuildContext context) => EdgeInsets.fromLTRB(
  20,
  8,
  20,
  16 + MediaQuery.viewInsetsOf(context).bottom,
);

// --- An old slip, looked at again ------------------------------------------------

/// Shows the slip of [receipt], and lets those who may say that it was wrong.
Future<void> showSlip(
  BuildContext context,
  ReceiptModel receipt, {
  bool isWaiting = false,
}) => _sheet<void>(
  context,
  (_) => _SlipSheet(receipt: receipt, isWaiting: isWaiting),
);

class _SlipSheet extends StatefulWidget {
  const _SlipSheet({required this.receipt, required this.isWaiting});

  final ReceiptModel receipt;
  final bool isWaiting;

  @override
  State<_SlipSheet> createState() => _SlipSheetState();
}

class _SlipSheetState extends State<_SlipSheet> {
  bool _asking = false;
  bool _busy = false;

  Future<void> _strike({bool bounced = false, bool again = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final khatas = khatasOf(context, listen: false);
    final slip = widget.receipt;
    final problem = await khatas.takeBack(
      slip,
      view: _khataOf(context, slip, listen: false),
      bounced: bounced,
      why: bounced
          ? 'The cheque came back'
          : again
          ? 'Wrong amount, or not paid like that'
          : 'Wrong person',
    );
    if (!mounted) return;
    if (problem != null) {
      setState(() => _busy = false);
      showErrorSnackBar(context, problem);
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    final navigator = Navigator.of(context);
    final host = navigator.context;
    navigator.pop();
    if (!host.mounted) return;
    showSuccessSnackBar(host, 'Struck through. It does not count any more.');
    if (bounced) return;
    final party = again ? KhataParty.ofSlip(slip) : await _askWhose(host, slip);
    if (party == null || !host.mounted) return;
    await showTakeMoney(host, party, instead: slip);
  }

  static KhataView _khataOf(
    BuildContext context,
    ReceiptModel slip, {
    bool listen = true,
  }) => khataView(
    context,
    slip.partyId.isEmpty ? slip.partyName.trim() : slip.partyId,
    side: slip.side,
    listen: listen,
  );

  /// Whose khata it belongs in, when it stood in the wrong one. Null when they do
  /// not know yet.
  static Future<KhataParty?> _askWhose(
    BuildContext context,
    ReceiptModel slip,
  ) async {
    final customer = slip.side == KhataSide.customer;
    final people = {
      if (customer)
        for (final c in context.read<CustomerProvider>().customers)
          if (c.id != slip.partyId) c.id: KhataParty.ofCustomer(c),
      if (!customer)
        for (final v in context.read<VendorProvider>().vendors)
          if (v.id != slip.partyId)
            v.id: KhataParty(
              id: v.id,
              name: v.name.trim(),
              phone: v.phone,
              side: KhataSide.supplier,
            ),
    };
    if (people.isEmpty) return null;
    final id = await showSearchablePicker(
      context: context,
      items: [
        for (final p in people.values)
          PickerItem(
            value: p.id,
            label: p.name,
            subtitle: p.phone,
            leading: LetterBlock(p.name, size: 36),
          ),
      ],
      title: customer ? 'Who gave it?' : 'Who got it?',
    );
    return people[id];
  }

  @override
  Widget build(BuildContext context) {
    final bs = context.watch<BillingSettingsProvider>().settings;
    final rights = KhataRights.of(context);
    // It may be struck through on another phone while it is looked at.
    final slip =
        khatasOf(context).receiptById(widget.receipt.id) ?? widget.receipt;
    final symbol = Money.symbolOrFallback(bs.currencySymbol);
    return SlideUpSheet(
      child: SingleChildScrollView(
        padding: _room(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KhataSlip(
              receipt: slip,
              symbol: symbol,
              shop: bs.businessName,
              isWaiting: widget.isWaiting,
              showWhere: true,
            ),
            const SizedBox(height: 16),
            if (_asking)
              ..._reasons(context, slip, symbol)
            else ...[
              Row(
                spacing: 10,
                children: [
                  if (slip.side == KhataSide.customer && slip.stands)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => sendSlip(context, slip),
                        icon: const Icon(Icons.chat_rounded, size: 18),
                        label: const Text('Send'),
                      ),
                    ),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => printSlip(context, slip),
                      icon: const Icon(Icons.print_rounded, size: 18),
                      label: const Text('Print'),
                    ),
                  ),
                ],
              ),
              if (slip.stands && !widget.isWaiting) ...[
                const SizedBox(height: 6),
                if (rights.correct)
                  TextButton(
                    key: const Key('slip-wrong'),
                    onPressed: () => setState(() => _asking = true),
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.danger(context),
                      minimumSize: const Size(0, 46),
                    ),
                    child: const Text('This was wrong'),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Is it wrong? ${askOwner(context)} to strike it through.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _reasons(
    BuildContext context,
    ReceiptModel slip,
    String symbol,
  ) {
    final cheque = slip.ways.any((w) => w.method == 'cheque');
    final view = _khataOf(context, slip);
    final out = slip.kind == ReceiptKind.givenBack;
    final then =
        view.owed +
        (out ? -slip.amount : slip.amount - slip.rounding + slip.letGo);
    final plan = planUndo(
      receipt: slip,
      bills: view.bills,
      used: view.used.toList(),
      khata: view.khata,
    );
    if (plan.problem case final problem?) {
      return [
        Text(
          'This cannot be struck through',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(
          problem,
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => setState(() => _asking = false),
          child: const Text('Back'),
        ),
      ];
    }
    // Also those that were paid with what was kept of it.
    final bills = [
      if (plan.oldLeft > toPaise(view.khata?.oldLeft ?? 0)) 'the old balance',
      if (plan.bills.length > 4)
        '${plan.bills.length} bills'
      else
        for (final b in plan.bills) 'bill ${b.bill.invoiceNumber}',
    ];
    return [
      Text('What was wrong?', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 4),
      Text(
        [
          if (bills.isNotEmpty)
            '${_upper(_list(bills))} ${bills.length == 1 && plan.bills.length < 2 ? 'opens' : 'open'} again.',
          if (then > 0)
            slip.side == KhataSide.customer
                ? '${slip.partyName} then owes ${Money.short(symbol, then)}.'
                : 'You then owe ${slip.partyName} ${Money.short(symbol, then)}.',
        ].join(' '),
        style: TextStyle(
          fontSize: 14,
          height: 1.4,
          color: AppTheme.textSec(context),
        ),
      ),
      const SizedBox(height: 12),
      if (_busy)
        const Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: CircularProgressIndicator()),
        )
      else
        RowPanel(
          children: [
            AppListRow(
              icon: Icons.edit_rounded,
              accent: AppTheme.primaryColor,
              title: 'The amount, or how it was paid',
              subtitle: 'Strike it through and write it again',
              onTap: () => _strike(again: true),
            ),
            AppListRow(
              icon: Icons.person_off_rounded,
              accent: AppTheme.violetColor,
              title: 'The person',
              subtitle: 'Strike it through and write it in the right khata',
              onTap: () => _strike(),
            ),
            if (cheque)
              AppListRow(
                icon: Icons.undo_rounded,
                accent: AppTheme.dangerColor,
                title: 'The cheque came back',
                subtitle: 'The bank did not pay it',
                onTap: () => _strike(bounced: true),
              ),
          ],
        ),
      const SizedBox(height: 6),
      TextButton(
        onPressed: _busy ? null : () => setState(() => _asking = false),
        child: const Text('No, it is right'),
      ),
    ];
  }
}

String _list(List<String> words) => words.length < 2
    ? words.join()
    : '${words.take(words.length - 1).join(', ')} and ${words.last}';

String _upper(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

// --- The old book ------------------------------------------------------------------

/// Asks for the balance of the paper book, once, and writes it down.
Future<void> showOldBalance(
  BuildContext context,
  KhataParty party, {
  double? amount,
  String note = '',
}) => _sheet<void>(
  context,
  (_) => _OldBalanceSheet(party: party, amount: amount, note: note),
);

class _OldBalanceSheet extends StatefulWidget {
  const _OldBalanceSheet({required this.party, this.amount, this.note = ''});

  final KhataParty party;
  final double? amount;
  final String note;

  @override
  State<_OldBalanceSheet> createState() => _OldBalanceSheetState();
}

class _OldBalanceSheetState extends State<_OldBalanceSheet> {
  late final KhataModel? _was = khatasOf(
    context,
    listen: false,
  ).khataOf(widget.party.id);
  late final _amount = TextEditingController(text: _text());
  late final _note = TextEditingController(
    text: (_was?.oldNote ?? '').isEmpty ? widget.note : _was!.oldNote,
  );
  late bool _theyOwe =
      ((_was?.old ?? 0) >= 0) == (widget.party.side == KhataSide.customer);
  late DateTime? _day = _was?.oldDate;
  bool _busy = false;
  String? _problem;

  String _text() {
    final v = widget.amount ?? _was?.old ?? 0;
    if (v == 0) return '';
    final a = v.abs();
    return a == a.roundToDouble() ? '${a.round()}' : a.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = readAmount(_amount.text) ?? 0;
    if (_busy || (amount == 0 && !(_was?.hasOld ?? false))) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final customer = widget.party.side == KhataSide.customer;
    final problem = await khatasOf(context, listen: false).setOldBalance(
      widget.party,
      _theyOwe == customer ? amount : -amount,
      day: _day,
      note: _note.text.trim(),
    );
    if (!mounted) return;
    if (problem != null) {
      setState(() {
        _busy = false;
        _problem = problem;
      });
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    final customer = widget.party.side == KhataSide.customer;
    final amount = readAmount(_amount.text) ?? 0;
    return SlideUpSheet(
      title: 'Old balance',
      subtitle: widget.party.name,
      child: SingleChildScrollView(
        padding: _room(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('old-amount'),
              controller: _amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: const [AmountInput()],
              style: AppTheme.display(30, color: AppTheme.textPri(context)),
              decoration: InputDecoration(
                labelText: 'How much stood in the paper book?',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                hintText: '0',
                prefixText: '$symbol ',
              ),
              onChanged: (_) => setState(() => _problem = null),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final theyOwe in [customer, !customer])
                  ChoiceChip(
                    label: Text(theyOwe ? 'They owe me' : 'I owe them'),
                    selected: _theyOwe == theyOwe,
                    onSelected: (_) => setState(() => _theyOwe = theyOwe),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                final now = DateTime.now();
                final day = await showDatePicker(
                  context: context,
                  initialDate: _day ?? now,
                  firstDate: DateTime(now.year - 10),
                  lastDate: now,
                );
                if (day != null && mounted) setState(() => _day = day);
              },
              icon: const Icon(Icons.event_rounded, size: 18),
              label: Text(
                _day == null
                    ? 'From which day? You can leave it'
                    : AppDates.day.format(_day!),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Where it stands',
                hintText: 'Red book, page 14',
                counterText: '',
              ),
            ),
            if (_problem != null) ...[
              const SizedBox(height: 10),
              Text(
                _problem!,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppTheme.danger(context),
                ),
              ),
            ],
            const SizedBox(height: 16),
            ShimmerButton(
              label: _busy
                  ? 'Saving'
                  : amount == 0 && (_was?.hasOld ?? false)
                  ? 'Take the old balance out'
                  : 'Write it in the khata',
              onPressed: _busy || (amount == 0 && !(_was?.hasOld ?? false))
                  ? null
                  : _save,
            ),
          ],
        ),
      ),
    );
  }
}

// --- Money that is kept -------------------------------------------------------------

/// Hands back money that was kept for [party].
Future<void> showGiveBack(
  BuildContext context,
  KhataParty party,
  double kept,
) => _sheet<void>(context, (_) => _GiveBackSheet(party: party, kept: kept));

class _GiveBackSheet extends StatefulWidget {
  const _GiveBackSheet({required this.party, required this.kept});

  final KhataParty party;
  final double kept;

  @override
  State<_GiveBackSheet> createState() => _GiveBackSheetState();
}

class _GiveBackSheetState extends State<_GiveBackSheet> {
  late final String _id = khatasOf(context, listen: false).newId();
  late final _amount = TextEditingController(
    text: widget.kept == widget.kept.roundToDouble()
        ? '${widget.kept.round()}'
        : widget.kept.toStringAsFixed(2),
  );
  String _method = 'cash';
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _give(double amount) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final problem = await khatasOf(context, listen: false).giveBackKept(
      widget.party,
      receiptId: _id,
      amount: amount,
      method: _method,
      registerSessionId: openShiftOf(context),
    );
    if (!mounted) return;
    if (problem != null) {
      setState(() {
        _busy = false;
        _problem = problem;
      });
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    final amount = readAmount(_amount.text) ?? 0;
    final fits = toPaise(amount) <= toPaise(widget.kept);
    final customer = widget.party.side == KhataSide.customer;
    return SlideUpSheet(
      title: customer ? 'Give money back' : 'Money they give back',
      subtitle:
          '${Money.short(symbol, widget.kept)} is kept '
          '${customer ? 'for' : 'by'} ${widget.party.name}',
      child: SingleChildScrollView(
        padding: _room(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: const [AmountInput()],
              style: AppTheme.display(30, color: AppTheme.textPri(context)),
              decoration: InputDecoration(
                labelText: 'How much?',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                prefixText: '$symbol ',
                errorText: fits ? null : 'This is more than is kept',
              ),
              onChanged: (_) => setState(() => _problem = null),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final method in const ['cash', 'upi', 'bank'])
                  ChoiceChip(
                    label: Text(wayName(method)),
                    selected: _method == method,
                    onSelected: (_) => setState(() => _method = method),
                  ),
              ],
            ),
            if (_problem != null) ...[
              const SizedBox(height: 10),
              Text(
                _problem!,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppTheme.danger(context),
                ),
              ),
            ],
            const SizedBox(height: 16),
            ShimmerButton(
              label: _busy
                  ? 'Saving'
                  : '${customer ? 'Give back' : 'Take back'} '
                        '${Money.short(symbol, amount)}',
              onPressed: _busy || amount <= 0 || !fits
                  ? null
                  : () => _give(amount),
            ),
          ],
        ),
      ),
    );
  }
}
