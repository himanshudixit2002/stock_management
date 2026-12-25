import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../services/lists/rate_list.dart';
import '../../../services/new_prices.dart' show isByTheGram;
import '../../../utils/product_look.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/show_sheet.dart';
import '../../products/widgets/price_sheet.dart' show priceInput;
import 'check_card.dart';
import 'list_answers.dart';

/// How the prices of one thing are said. What is counted by the gram is priced
/// by the kilo: nobody knows what a gram costs.
class RateWords {
  RateWords(this.line, this._money)
    : _loose = isByTheGram(line.product.baseUnit);

  final RateLine line;
  final String Function(double) _money;
  final bool _loose;

  double get times => _loose ? 1000 : 1;
  String get _each => !_loose
      ? ''
      : line.product.baseUnit.toLowerCase().startsWith('ml')
      ? ' a litre'
      : ' a kilo';

  String money(double price) => _money(price * times);
  String each(double price) => '${money(price)}$_each';

  /// Whoever brings it now, when that is somebody else.
  String get _other {
    final p = line.product;
    return p.lastVendorName.isNotEmpty
        ? p.lastVendorName
        : p.preferredVendorName;
  }

  /// "You sell at ₹150 and keep ₹8, before ₹12."
  String get keeping {
    final l = line;
    if (!l.isTheirs) {
      return _other.isEmpty
          ? 'You buy it from somebody else now.'
          : 'You buy it from $_other now.';
    }
    if (l.sells <= 0) return 'It has no selling price yet.';
    final sells = 'You sell at ${each(l.sells)}';
    if (l.sellsAtMrp && l.mrpNext == null) {
      final keeps = l.keepsWithout;
      return keeps == null || keeps < 0
          ? '$sells, the MRP.'
          : '$sells, the MRP, and keep ${money(keeps)}$_before.';
    }
    final keeps = l.keepsWithout;
    if (keeps == null) return '$sells.';
    if (keeps < -.005) return '$sells and lose ${money(-keeps)} on each.';
    return '$sells and keep ${money(keeps)}$_before.';
  }

  String get _before {
    final (kept, keeps) = (line.kept, line.keepsWithout);
    if (kept == null || keeps == null || samePrice(kept, keeps)) return '';
    return kept < 0
        ? ', before you lost ${money(-kept)}'
        : ', before ${money(kept)}';
  }

  /// What the new packs say, or empty.
  String get printed => switch (line.mrpNext) {
    null => '',
    final next when line.product.mrp > 0 =>
      'MRP ${money(line.product.mrp)} → ${money(next)}',
    final next => 'MRP ${money(next)}',
  };
}

/// "₹138 → ₹142", with an arrow that says which way.
class PriceMove extends StatelessWidget {
  const PriceMove({
    super.key,
    required this.line,
    required this.words,
    this.size = 18,
  });

  final RateLine line;
  final RateWords words;
  final double size;

  @override
  Widget build(BuildContext context) {
    final now = line.now;
    final up = line.move == RateMove.dearer;
    final down = line.move == RateMove.cheaper;
    final color = up
        ? AppTheme.warning(context)
        : down
        ? AppTheme.success(context)
        : AppTheme.textPri(context);
    return Text.rich(
      TextSpan(
        children: [
          if (line.was > 0 && (up || down))
            TextSpan(
              text: '${words.money(line.was)}  ',
              style: TextStyle(
                fontSize: size * .84,
                fontWeight: FontWeight.w500,
                color: AppTheme.textTer(context),
              ),
            ),
          if (up || down)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Icon(
                up ? Icons.north_east_rounded : Icons.south_east_rounded,
                size: size * .95,
                color: color,
                semanticLabel: up ? 'dearer, now' : 'cheaper, now',
              ),
            ),
          TextSpan(
            text: ' ${words.each(now ?? line.was)}',
            style: AppTheme.display(
              size,
              weight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// One thing of a rate list on a phone: what it costs now, what is left of it,
/// and the price tag it gets.
class RateRow extends StatelessWidget {
  const RateRow({
    super.key,
    required this.line,
    required this.money,
    required this.symbol,
    required this.onOpen,
    required this.onChanged,
  });

  final RateLine line;
  final String Function(double) money;
  final String symbol;
  final VoidCallback onOpen;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final words = RateWords(line, money);
    final loses = line.isTheirs && (line.keepsWithout ?? 0) < -.005;
    final quiet = TextStyle(
      fontSize: 14.5,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProductAvatar.of(line.product, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  PriceMove(line: line, words: words),
                  const SizedBox(height: 2),
                  Text(
                    words.keeping,
                    style: loses
                        ? quiet.copyWith(color: AppTheme.danger(context))
                        : quiet,
                  ),
                  if (words.printed.isNotEmpty)
                    Text(words.printed, style: quiet),
                  if (SellAt.fits(line))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: SellAt(
                        line: line,
                        money: money,
                        symbol: symbol,
                        onChanged: onChanged,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The new selling price as a price tag to write on, with a tick before it. White
/// in both themes, as paper is.
class SellAt extends StatefulWidget {
  const SellAt({
    super.key,
    required this.line,
    required this.money,
    required this.symbol,
    required this.onChanged,
    this.bare = false,
  });

  final RateLine line;
  final String Function(double) money;
  final String symbol;
  final VoidCallback onChanged;

  /// In a table, whose head says what it is.
  final bool bare;

  /// There is a price to propose, or none at all yet.
  static bool fits(RateLine line) =>
      line.isTheirs && (line.next != null || line.sells <= 0);

  @override
  State<SellAt> createState() => _SellAtState();
}

class _SellAtState extends State<SellAt> {
  late final _text = TextEditingController(text: _written);
  final _focus = FocusNode();

  RateLine get _line => widget.line;
  double get _times => RateWords(_line, widget.money).times;

  String get _written {
    final next = _line.next;
    if (next == null) return '';
    final said = (next * _times * 100).round() / 100;
    return said == said.roundToDouble()
        ? '${said.round()}'
        : said.toStringAsFixed(2);
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_left);
  }

  @override
  void didUpdateWidget(SellAt old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _text.text != _written) _text.text = _written;
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  /// Coming to it marks the number, so that typing takes its place. Left empty, it
  /// is the proposed one again.
  void _left() {
    if (_focus.hasFocus) {
      _text.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _text.text.length,
      );
    } else if (_text.text != _written) {
      _text.text = _written;
    }
  }

  void _typed(String text) {
    final price = double.tryParse(text.trim());
    _line.sellFor(price == null ? null : price / _times);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final words = RateWords(_line, widget.money);
    final on = _line.takes;
    final wrong = on && _line.isAboveMrp;
    final keeps = _line.keeps;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    final tag = Opacity(
      opacity: on ? 1 : .55,
      child: Container(
        width: (widget.bare ? 100 : 116) * scale,
        height: 42 * scale,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: wrong
                ? AppTheme.danger(context)
                : on
                ? AppTheme.leaf
                : AppTheme.dividerStrong,
            width: on ? 2 : 1.5,
          ),
        ),
        padding: const EdgeInsets.only(left: 8, right: 8),
        child: Row(
          children: [
            // The hole for the string.
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                color: AppTheme.creamShade,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              widget.symbol,
              style: AppTheme.display(
                16,
                weight: FontWeight.w700,
                color: AppTheme.textTertiary,
              ),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: TextField(
                key: Key('sell-${_line.product.id}'),
                controller: _text,
                focusNode: _focus,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  priceInput,
                  LengthLimitingTextInputFormatter(9),
                ],
                onChanged: _typed,
                cursorColor: AppTheme.toyInk,
                style: AppTheme.display(
                  18,
                  weight: FontWeight.w700,
                  color: AppTheme.toyInk,
                ),
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: '0',
                  semanticCounterText: '',
                  hintStyle: AppTheme.display(
                    18,
                    color: AppTheme.dividerStrong,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final box = SizedBox(
      width: 40,
      height: 44,
      child: Checkbox(
        value: on,
        semanticLabel: 'New selling price for ${_line.product.name}',
        onChanged: (yes) {
          HapticFeedback.selectionClick();
          _line.take(yes ?? false);
          widget.onChanged();
        },
      ),
    );
    final note = TextStyle(
      fontSize: 14.5,
      height: 1.3,
      color: AppTheme.textSec(context),
    );
    if (widget.bare) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          ExcludeFocus(child: box),
          Flexible(child: tag),
        ],
      );
    }
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Transform.translate(offset: const Offset(-10, 0), child: box),
            Transform.translate(
              offset: const Offset(-8, 0),
              child: Text(
                'Sell at',
                style: note.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
          ],
        ),
        tag,
        if (wrong)
          Text(
            'The MRP is ${words.money(_line.mrp)}',
            style: note.copyWith(
              color: AppTheme.danger(context),
              fontWeight: FontWeight.w600,
            ),
          )
        else if (on && keeps != null && keeps >= 0)
          Text('you keep ${words.money(keeps)}', style: note),
      ],
    );
  }
}

/// The new packs say more, and old ones are still on the shelf: whoever pays ₹12
/// for a pack with ₹10 on it comes back with it. True: the old ones are sold
/// first. Null when nothing was said.
Future<bool?> askOldPacks(
  BuildContext context,
  List<RateLine> old, {
  required String Function(double) money,
}) => showSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) {
    final one = old.length == 1 ? old.single.product : null;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        SheetInMiddle.isHere(context) ? 24 : 0,
        20,
        24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BigQuestion(
            'What about the old packs?',
            note: one != null
                ? 'You still have ${one.formatQuantity(one.shelfQuantity)} of '
                      '${one.name} with ${money(one.mrp)} on it.'
                : 'Of ${old.length} things you still have packs with the old '
                      'MRP on them.',
          ),
          const SizedBox(height: 18),
          BigAnswer(
            key: const Key('rates-old-first'),
            title: 'Sell them first, at the old price',
            sub: 'We ask you when they are sold. Then the new price begins',
            onTap: () => Navigator.pop(context, true),
          ),
          BigAnswer(
            key: const Key('rates-for-all'),
            title: 'The new price for all, from now',
            sub: one == null
                ? null
                : '${money(old.single.sellNext!)}, also for the old ones',
            onTap: () => Navigator.pop(context, false),
          ),
        ],
      ),
    );
  },
);

/// One thing of the list, when something about it is not right.
Future<void> openRateLine(
  BuildContext context, {
  required RatePlan plan,
  required RateLine line,
  required String Function(double) money,
  required VoidCallback onChanged,
}) => showSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) =>
      _LineSheet(plan: plan, line: line, money: money, onChanged: onChanged),
);

class _LineSheet extends StatefulWidget {
  const _LineSheet({
    required this.plan,
    required this.line,
    required this.money,
    required this.onChanged,
  });

  final RatePlan plan;
  final RateLine line;
  final String Function(double) money;
  final VoidCallback onChanged;

  @override
  State<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends State<_LineSheet> {
  bool _box = false;

  RateLine get _line => widget.line;

  void _do(VoidCallback act) {
    HapticFeedback.selectionClick();
    act();
    widget.onChanged();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final line = _line;
    final words = RateWords(line, widget.money);
    final row = line.row;
    final quiet = TextStyle(
      fontSize: 15.5,
      height: 1.45,
      color: AppTheme.textSec(context),
    );
    final tall = OutlinedButton.styleFrom(minimumSize: const Size(0, 50));
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        SheetInMiddle.isHere(context) ? 24 : 0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ProductAvatar(look: ProductLook.of(line.product), size: 60),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  line.product.name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.display(
                    20,
                    weight: FontWeight.w700,
                    height: 1.2,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            [
              'In the list: ${line.calledName}',
              if (row.cost case final cost? when cost > 0) widget.money(cost),
              if (row.unit.isNotEmpty) 'for one ${row.unit.toLowerCase()}',
              if (row.mrp case final mrp? when mrp > 0)
                'MRP ${widget.money(mrp)}',
            ].join(', '),
            style: quiet,
          ),
          if (line.now case final now?)
            Text(
              'For you that is ${words.each(now)}'
              '${line.was > 0 ? ', before ${words.each(line.was)}' : ''}.',
              style: quiet,
            ),
          const SizedBox(height: 18),
          if (_box) ...[
            Text('How many are in one box?', style: quiet),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final n in {
                  if (line.product.unitsPerPack > 1) line.product.unitsPerPack,
                  6,
                  10,
                  12,
                  24,
                })
                  OutlinedButton(
                    style: smallAnswer,
                    onPressed: () => _do(() => line.isForBox(n)),
                    child: Text('$n'),
                  ),
                NumberAnswer(
                  hint: 'Another',
                  onDone: (n) => _do(() => line.isForBox(n.round())),
                ),
              ],
            ),
          ] else if (!line.leftOut) ...[
            if (line.now != null)
              OutlinedButton(
                style: tall,
                onPressed: () => line.per == 1
                    ? setState(() => _box = true)
                    : _do(line.isForOne),
                child: Text(
                  line.per == 1
                      ? 'The price is for a whole box'
                      : 'The price is for one only',
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton(
              style: tall,
              onPressed: () => _do(() => widget.plan.isAnother(line)),
              child: const Text('They mean another thing'),
            ),
          ],
          const SizedBox(height: 8),
          OutlinedButton(
            style: tall,
            onPressed: () => _do(() => line.leaveOut(!line.leftOut)),
            child: Text(
              line.leftOut ? 'Take the new price' : 'Leave its price as it is',
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
