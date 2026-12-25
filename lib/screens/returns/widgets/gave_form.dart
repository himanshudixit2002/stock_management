import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/khata_model.dart';
import '../../../models/return_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../utils/currency.dart';
import '../../../utils/default_location.dart';
import '../../../utils/back_rights.dart';
import '../../../utils/khata_words.dart';
import '../../../utils/money_input.dart';
import '../../../widgets/khata/khata_data.dart';

/// What a supplier gives for goods they take back, as it is being filled in.
class GaveAnswer {
  const GaveAnswer({
    required this.gave,
    this.typed,
    this.method = 'cash',
    this.place = '',
  });

  final Gave gave;

  /// The amount somebody wrote. Null takes what the goods are worth.
  final double? typed;
  final String method;
  final String place;

  double amount(double worth) => typed ?? worth;

  bool get isMoney => gave == Gave.less || gave == Gave.money;

  GaveAnswer copyWith({
    Gave? gave,
    double? typed,
    String? method,
    String? place,
  }) => GaveAnswer(
    gave: gave ?? this.gave,
    typed: typed ?? this.typed,
    method: method ?? this.method,
    place: place ?? this.place,
  );

  /// The usual answer of this person: a supplier takes it off what is owed. Who
  /// may not say anything about money leaves that open.
  static GaveAnswer usual(BackRights rights, {bool later = true}) => GaveAnswer(
    gave: rights.money
        ? Gave.less
        : later
        ? Gave.open
        : Gave.goods,
  );
}

/// "What do they give for it?": less to pay, money, or new ones. And what is owed
/// after that, so that both see the same number.
class GaveForm extends StatefulWidget {
  const GaveForm({
    super.key,
    required this.supplierId,
    required this.worth,
    required this.answer,
    required this.onChanged,
    this.later = true,
  });

  final String supplierId;

  /// What the chosen goods cost.
  final double worth;
  final GaveAnswer answer;
  final ValueChanged<GaveAnswer> onChanged;

  /// It can be said another day as well.
  final bool later;

  @override
  State<GaveForm> createState() => _GaveFormState();
}

class _GaveFormState extends State<GaveForm> {
  late final _amount = TextEditingController(text: _plain(widget.worth));

  static String _plain(double amount) => amount <= 0
      ? ''
      : amount.toStringAsFixed(amount == amount.roundToDouble() ? 0 : 2);

  @override
  void didUpdateWidget(GaveForm old) {
    super.didUpdateWidget(old);
    // Until somebody types an amount it goes with what is ticked.
    if (widget.answer.typed == null && old.worth != widget.worth) {
      _amount.text = _plain(widget.worth);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _say(Gave gave) => widget.onChanged(widget.answer.copyWith(gave: gave));

  @override
  Widget build(BuildContext context) {
    final rights = BackRights.of(context);
    final answer = widget.answer;
    final quiet = TextStyle(
      fontSize: 13.5,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    final choices = [
      if (rights.money) ...[(Gave.less, 'Less to pay'), (Gave.money, 'Money')],
      (Gave.goods, 'New ones'),
      if (widget.later) (Gave.open, 'Not yet'),
      if (rights.loss) (Gave.nothing, 'Nothing'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'What do they give for it?',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (gave, label) in choices)
              ChoiceChip(
                label: Text(label),
                selected: answer.gave == gave,
                onSelected: (_) => _say(gave),
              ),
          ],
        ),
        const SizedBox(height: 14),
        switch (answer.gave) {
          Gave.less || Gave.money => _money(context, rights, quiet),
          Gave.goods => _newOnes(context, quiet),
          Gave.open => Text(
            rights.money
                ? 'They still owe you for it. Write it down here when they give '
                      'something.'
                : '${context.watch<AuthProvider>().askOwner} to write down what '
                      'they give, when you know it.',
            style: quiet,
          ),
          Gave.nothing => Text(
            'Then it is your loss, and the reports count it. This cannot be '
            'taken back.',
            style: quiet.copyWith(color: AppTheme.danger(context)),
          ),
        },
      ],
    );
  }

  Widget _money(BuildContext context, BackRights rights, TextStyle quiet) {
    final symbol = Money.symbolOf(context);
    final amount = widget.answer.amount(widget.worth);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('gave-amount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: const [AmountInput()],
          style: AppTheme.display(26, color: AppTheme.textPri(context)),
          decoration: InputDecoration(
            labelText: widget.answer.gave == Gave.less
                ? 'How much less?'
                : 'How much did they give?',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            hintText: '0',
            prefixText: '$symbol ',
            helperText: widget.worth > 0
                ? 'You paid ${Money.short(symbol, widget.worth)} for it'
                : 'Nobody wrote down what it cost',
          ),
          onChanged: (text) => widget.onChanged(
            widget.answer.copyWith(typed: readAmount(text) ?? 0),
          ),
        ),
        if (widget.answer.gave == Gave.money) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final way in const ['cash', 'upi', 'bank'])
                ChoiceChip(
                  label: Text(wayName(way)),
                  selected: widget.answer.method == way,
                  onSelected: (_) =>
                      widget.onChanged(widget.answer.copyWith(method: way)),
                ),
            ],
          ),
        ],
        if (rights.hasBills && KhataRights.of(context).see) ...[
          const SizedBox(height: 10),
          Text(_owedAfter(context, symbol, amount), style: quiet),
        ],
      ],
    );
  }

  /// `You owe them ₹3,354. After this ₹3,324.`
  String _owedAfter(BuildContext context, String symbol, double amount) {
    final owed = khataView(
      context,
      widget.supplierId,
      side: KhataSide.supplier,
    ).owed;
    String say(double left) => left > 0.004
        ? 'you owe them ${Money.short(symbol, left)}'
        : left < -0.004
        ? 'they owe you ${Money.short(symbol, -left)}'
        : 'nobody owes anything';
    final now = say(owed);
    final sentence = '${now[0].toUpperCase()}${now.substring(1)}.';
    return widget.answer.gave == Gave.money
        ? '$sentence That stays as it is.'
        : '$sentence After this ${say(owed - amount)}.';
  }

  Widget _newOnes(BuildContext context, TextStyle quiet) {
    final settings = context.watch<SettingsProvider>();
    final places = settings.locations;
    final chosen = widget.answer.place.isEmpty
        ? defaultStockLocation(settings)
        : widget.answer.place;
    if (places.length < 2) {
      return Text('They go on the shelf again.', style: quiet);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Where do they go?', style: quiet),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final place in places)
              ChoiceChip(
                label: Text(place),
                selected: place == chosen,
                onSelected: (_) =>
                    widget.onChanged(widget.answer.copyWith(place: place)),
              ),
          ],
        ),
      ],
    );
  }
}

/// What was given, in one line: `₹30 less to pay`, `3 new ones`.
String gaveWords(
  ReturnModel visit, {
  required String symbol,
  required bool seesCosts,
}) {
  final amount = seesCosts && visit.refundAmount > 0
      ? '${Money.short(symbol, visit.refundAmount)} '
      : '';
  return switch (visit.gave) {
    // One from before said only how much the bill went down, or nothing.
    Gave.open when visit.status == ReturnStatus.processed =>
      amount.isEmpty ? 'Nobody wrote what they gave' : '${amount}less to pay',
    Gave.open => 'They still owe you for it',
    Gave.less => amount.isEmpty ? 'Less to pay' : '${amount}less to pay',
    Gave.money => amount.isEmpty ? 'They gave money' : '${amount}in money',
    Gave.goods => visit.pieces == 1 ? 'A new one' : '${visit.pieces} new ones',
    Gave.nothing => 'They gave nothing',
  };
}
