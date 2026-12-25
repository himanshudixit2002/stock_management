import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/khata_model.dart' show MoneyWay;
import '../../../models/name_slip.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/billing_provider.dart';
import '../../../providers/khata_provider.dart';
import '../../../services/khata_service.dart';
import '../../../utils/currency.dart';
import '../../../utils/slip_words.dart' show calledShort;
import '../../../widgets/animations.dart';
import '../../../widgets/khata/khata_data.dart' show KhataRights, openShiftOf;
import '../../orders/widgets/order_kit.dart';
import '../../pos/widgets/pos_ui.dart' hide plainNumber;
import 'ask_amount.dart';

/// Writes down money that [party] gives for name slip [slipId]. Null when that is
/// done, else why it is not.
///
/// Every try of the same money has the same [receiptId], so it counts once.
Future<String?> takeForSlip(
  BuildContext context, {
  required KhataParty party,
  required String slipId,
  required String receiptId,
  required double amount,
  required String way,
}) async {
  final user = context.read<AuthProvider>().currentUser!;
  try {
    await context.read<KhataProvider>().take(
      TakeMoney(
        receiptId: receiptId,
        party: party,
        ways: [MoneyWay(way, amount)],
        openBillIds: const [],
        keepFor: slipId,
        takenBy: KhataActor(userId: user.uid, userName: user.name),
        at: DateTime.now(),
        registerSessionId: openShiftOf(context),
        note: 'For slip ${NameSlip.codeOf(slipId)}',
      ),
      invoices: context.read<BillingProvider>().invoices,
    );
    return null;
  } on KhataException catch (e) {
    return e.message;
  }
}

/// How much they give, and how. The usual sums need no typing.
class MoneyNow extends StatelessWidget {
  const MoneyNow({
    super.key,
    required this.given,
    required this.way,
    required this.onGiven,
    required this.onWay,
    this.sums = const [0, 100, 500, 1000],
    this.all,
  });

  final double given;
  final String way;
  final ValueChanged<double> onGiven;
  final ValueChanged<String> onWay;
  final List<double> sums;

  /// What is left to pay for all of it, when that can be paid too.
  final double? all;

  Future<void> _another(BuildContext context) async {
    final amount = await askAmount(
      context,
      title: 'How much do they give now?',
      label: 'Amount',
      amount: given,
    );
    if (amount != null) onGiven(amount);
  }

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    final known = given == 0 || sums.contains(given) || given == all;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final sum in sums)
              PosChoice(
                label: sum == 0 ? 'No' : Money.short(symbol, sum),
                selected: given == sum,
                onTap: () => onGiven(sum),
              ),
            if (all case final all?)
              PosChoice(
                label: 'All of it, ${Money.short(symbol, all)}',
                selected: given == all,
                onTap: () => onGiven(all),
              ),
            PosChoice(
              label: known ? 'Another sum' : Money.short(symbol, given),
              selected: !known,
              onTap: () => _another(context),
            ),
          ],
        ),
        if (given > 0)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (key, words) in const [
                ('cash', 'Cash'),
                ('upi', 'UPI'),
                ('card', 'Card'),
              ])
                PosChoice(
                  label: words,
                  selected: way == key,
                  onTap: () => onWay(key),
                ),
            ],
          ),
      ],
    );
  }
}

/// Asks what [slip]'s person gives for it today. Some pay in parts, and some give
/// nothing on the day it is tied up. Gives how much it was, or null.
Future<double?> askMoneyForSlip(
  BuildContext context,
  NameSlip slip, {
  double? left,
}) => showPosPanel<double>(
  context,
  maxWidth: 440,
  builder: (_) => _MoneyForSlip(slip, left: left),
);

class _MoneyForSlip extends StatefulWidget {
  const _MoneyForSlip(this.slip, {this.left});

  final NameSlip slip;

  /// Null when nobody can say it: a price is missing.
  final double? left;

  @override
  State<_MoneyForSlip> createState() => _MoneyForSlipState();
}

class _MoneyForSlipState extends State<_MoneyForSlip> {
  late final String _receiptId = context.read<KhataProvider>().newId();
  late final List<double> _sums = [
    for (final sum in const [100.0, 500.0, 1000.0])
      if (sum < (widget.left ?? double.infinity)) sum,
  ];

  /// Nothing yet: a sum that nobody chose is soon taken by mistake.
  double _given = 0;
  String _way = 'cash';
  bool _busy = false;
  String? _problem;

  Future<void> _take() async {
    final money = Money.short(
      Money.symbolOf(context, listen: false),
      widget.left ?? 0,
    );
    final problem = _given <= 0
        ? 'How much do they give?'
        : _given > (widget.left ?? _given) + .005
        ? 'Only $money is left to pay.'
        : null;
    if (problem != null) return setState(() => _problem = problem);
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final slip = widget.slip;
    final why = await takeForSlip(
      context,
      party: KhataParty(
        id: slip.customerId,
        name: slip.name,
        phone: slip.phone,
      ),
      slipId: slip.id,
      receiptId: _receiptId,
      amount: _given,
      way: _way,
    );
    if (!mounted) return;
    if (why == null) return Navigator.pop(context, _given);
    setState(() {
      _busy = false;
      _problem = why;
    });
  }

  void _change(VoidCallback what) => setState(() {
    what();
    _problem = null;
  });

  @override
  Widget build(BuildContext context) => PosPanel(
    title: 'What does ${calledShort(widget.slip.name)} give?',
    footer: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (_problem case final problem?)
          PosNotice(problem, tone: PosTone.warning),
        ShimmerButton(
          key: const Key('slip-take-money'),
          label: _busy
              ? 'One moment…'
              : _given > 0
              ? 'Take ${Money.short(Money.symbolOf(context), _given)}'
              : 'Take the money',
          onPressed: _busy ? null : _take,
        ),
      ],
    ),
    child: MoneyNow(
      given: _given,
      way: _way,
      sums: _sums,
      all: widget.left,
      onGiven: (sum) => _change(() => _given = sum),
      onWay: (way) => _change(() => _way = way),
    ),
  );
}

/// Money that somebody gave for goods they do not take: is it given back, or does
/// it stay for their next bill? It is asked each time, and nothing happens to it
/// by itself.
///
/// With a [slipId] it lies there for that slip, else it is free already. Gives what
/// happened, to say it once more, and null while nothing did.
Future<MoneyEnd?> askAboutMoney(
  BuildContext context, {
  required KhataParty party,
  required double amount,
  String slipId = '',
  required String why,
  required String button,
}) => showPosPanel<MoneyEnd>(
  context,
  maxWidth: 440,
  builder: (_) => _AboutTheMoney(
    party: party,
    amount: amount,
    slipId: slipId,
    why: why,
    button: button,
  ),
);

/// What became of money that was given before.
enum MoneyEnd {
  givenBack,
  kept;

  /// "₹500 is given back."
  String words(String money) => switch (this) {
    givenBack => '$money is given back.',
    kept => '$money stays for their next bill.',
  };
}

class _AboutTheMoney extends StatefulWidget {
  const _AboutTheMoney({
    required this.party,
    required this.amount,
    required this.slipId,
    required this.why,
    required this.button,
  });

  final KhataParty party;
  final double amount;
  final String slipId;
  final String why;
  final String button;

  @override
  State<_AboutTheMoney> createState() => _AboutTheMoneyState();
}

class _AboutTheMoneyState extends State<_AboutTheMoney> {
  /// Made once, so that a second press gives it back once.
  late final String _receiptId = context.read<KhataProvider>().newId();

  /// Empty is "keep it". Null while nothing is chosen.
  String? _way;
  bool _busy = false;
  String? _problem;

  Future<void> _done() async {
    final way = _way;
    if (way == null) {
      setState(() => _problem = 'Choose what happens with the money.');
      return;
    }
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final khata = context.read<KhataProvider>();
    final problem = way.isNotEmpty
        ? await khata.giveBackKept(
            widget.party,
            receiptId: _receiptId,
            amount: widget.amount,
            method: way,
            keepFor: widget.slipId,
            registerSessionId: openShiftOf(context),
          )
        : widget.slipId.isEmpty
        ? null
        : await khata.keepForNextBill(widget.party, keepFor: widget.slipId);
    if (!mounted) return;
    if (problem != null) {
      setState(() {
        _busy = false;
        _problem = problem;
      });
      return;
    }
    Navigator.pop(context, way.isEmpty ? MoneyEnd.kept : MoneyEnd.givenBack);
  }

  @override
  Widget build(BuildContext context) {
    final money = Money.short(Money.symbolOf(context), widget.amount);
    final may = KhataRights.of(context).take;
    return PosPanel(
      title: 'What about the $money?',
      footer: !may
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                if (_problem case final problem?)
                  PosNotice(problem, tone: PosTone.warning),
                ShimmerButton(
                  label: _busy ? 'One moment…' : widget.button,
                  onPressed: _busy ? null : _done,
                ),
              ],
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          OrderSmallPrint(widget.why),
          if (!may)
            PosNotice(
              'You may not take or give money. '
              '${context.read<AuthProvider>().askOwner} to do this.',
              tone: PosTone.warning,
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (way, words) in const [
                  ('cash', 'Give it back in cash'),
                  ('upi', 'Give it back by UPI'),
                  ('', 'Keep it for the next bill'),
                ])
                  PosChoice(
                    label: words,
                    selected: _way == way,
                    onTap: () => setState(() => _way = way),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
