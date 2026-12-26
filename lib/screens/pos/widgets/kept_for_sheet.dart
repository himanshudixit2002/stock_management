import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/name_slip.dart';
import '../../../models/product_model.dart';
import '../../../utils/slip_words.dart' show calledShort;
import '../../../widgets/animations.dart';
import '../../stock/widgets/slip_tag.dart';
import 'pos_ui.dart';

/// What the person at the counter decides about goods that are kept for somebody.
enum KeptChoice {
  /// The one they are kept for stands there.
  bill,

  /// Ask that person first.
  ask,

  /// It goes to somebody else.
  sellAnyway,

  /// Somebody looked, and there is one more than the records say.
  oneMore,
}

/// The answer, and which slip it is about. None for [KeptChoice.oneMore].
typedef KeptAnswer = (KeptChoice choice, NameSlip? slip);

/// Somebody wants [product], and what is there is kept for others: whose it is,
/// and what one can do.
///
/// The tile said "Out of stock" while two of them lay under the counter, and
/// nobody at the counter knew for whom.
class PosKeptSheet extends StatelessWidget {
  const PosKeptSheet({
    super.key,
    required this.product,
    required this.slips,
    required this.productById,
    required this.symbol,
    required this.maySell,
    required this.askOwner,
    this.mayBeMore = false,
  });

  final ProductModel product;

  /// The slips [product] is on, the soonest first.
  final List<NameSlip> slips;
  final ProductModel? Function(String id) productById;
  final String symbol;

  /// Whether this person may sell it to somebody else.
  final bool maySell;

  /// "Ask Ramesh": who may.
  final String askOwner;

  /// Whether this shop sells what its records do not show.
  final bool mayBeMore;

  static const _most = 4;

  @override
  Widget build(BuildContext context) {
    final many = slips.fold(0, (all, s) => all + s.remainingOf(product.id));
    final one = slips.length == 1 ? slips.single : null;
    final own = [
      for (final slip in slips)
        if (!slip.isOrder) slip,
    ];
    void answer(KeptChoice choice, [NameSlip? slip]) =>
        Navigator.pop<KeptAnswer>(context, (choice, slip));
    return PosPanel(
      title: one == null
          ? '${product.formatQuantity(many)} of ${product.name} '
                '${many == 1 ? 'is' : 'are'} kept'
          : '${product.formatQuantity(many)} '
                '${many == 1 ? 'is' : 'are'} kept for ${_nameOf(one)}',
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final slip in slips.take(_most))
            SlipTag(
              slip,
              productById: productById,
              symbol: symbol,
              footer: slip.isOrder || one != null
                  ? null
                  : _Answers(
                      slip,
                      onBill: () => answer(KeptChoice.bill, slip),
                      onAsk: () => answer(KeptChoice.ask, slip),
                    ),
            ),
          if (slips.length > _most) ...[
            const SizedBox(height: 10),
            Text(
              'And ${slips.length - _most} more. Kept aside shows all of them.',
              style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
            ),
          ],
          const SizedBox(height: 18),
          if (one != null && !one.isOrder) ...[
            ShimmerButton(
              key: const Key('kept-bill'),
              icon: Icons.receipt_long_rounded,
              label: _itIsThem(one),
              onPressed: () => answer(KeptChoice.bill, one),
            ),
            if (one.phone.isNotEmpty) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('kept-ask'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
                onPressed: () => answer(KeptChoice.ask, one),
                icon: const Icon(Icons.chat_rounded, size: 20),
                label: const Text('Ask on WhatsApp'),
              ),
            ],
          ],
          if (own.isEmpty)
            Text(
              'It is kept for an order. Change the order to sell it.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
            )
          else if (maySell)
            for (final slip in own.take(_most))
              TextButton(
                key: Key('kept-sell-${slip.id}'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  foregroundColor: AppTheme.danger(context),
                ),
                onPressed: () => answer(KeptChoice.sellAnyway, slip),
                child: Text(
                  own.length == 1
                      ? 'Sell it to somebody else'
                      : 'Sell the one of ${calledShort(slip.name)} to somebody else',
                  textAlign: TextAlign.center,
                ),
              )
          else
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '$askOwner if it may go to somebody else.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
          if (mayBeMore)
            TextButton(
              key: const Key('kept-one-more'),
              style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => answer(KeptChoice.oneMore),
              child: const Text('There is one more on the shelf'),
            ),
        ],
      ),
    );
  }

  /// What was kept aside before there were names says "Challan 12".
  static String _nameOf(NameSlip slip) =>
      slip.hasName || slip.isOrder ? slip.name : 'somebody (${slip.name})';

  static String _itIsThem(NameSlip slip) =>
      slip.hasName ? 'This is ${calledShort(slip.name)}' : 'They came for it';
}

/// What is tied up for the name or the number that was typed, when no product is
/// called that.
class PosBundles extends StatelessWidget {
  const PosBundles({
    super.key,
    required this.slips,
    required this.productById,
    required this.symbol,
    required this.onTake,
  });

  final List<NameSlip> slips;
  final ProductModel? Function(String id) productById;
  final String symbol;
  final ValueChanged<NameSlip> onTake;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 24),
        children: [
          for (final slip in slips.take(4))
            SlipTag(
              slip,
              productById: productById,
              symbol: symbol,
              footer: ShimmerButton(
                key: Key('pos-bundle-${slip.id}'),
                label: 'Put it on the bill',
                fullWidth: false,
                onPressed: () => onTake(slip),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Answers extends StatelessWidget {
  const _Answers(this.slip, {required this.onBill, required this.onAsk});

  final NameSlip slip;
  final VoidCallback onBill;
  final VoidCallback onAsk;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      FilledButton.tonal(
        onPressed: onBill,
        child: Text(PosKeptSheet._itIsThem(slip)),
      ),
      if (slip.phone.isNotEmpty)
        OutlinedButton.icon(
          onPressed: onAsk,
          icon: const Icon(Icons.chat_rounded, size: 18),
          label: const Text('Ask'),
        ),
    ],
  );
}
