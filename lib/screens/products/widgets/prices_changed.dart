import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/next_price.dart';
import '../../../models/product_model.dart';
import '../../../services/change_book.dart';
import '../../../utils/currency.dart';
import '../../../utils/price_change.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/record_card.dart';
import '../../../widgets/records.dart';

/// Prices that were just changed.
class PricesChanged {
  const PricesChanged({
    required this.outcome,
    required this.rows,
    required this.field,
    required this.title,
    this.later = const {},
  });

  final ChangeOutcome outcome;
  final List<({ProductModel product, double before, double after})> rows;
  final PriceField field;
  final String title;

  /// Whose old packs are sold first, at the old price.
  final Map<String, NextPrice> later;
}

/// What came of putting something back, in words. [done] is what to say when all
/// of it went.
String putBackWords(ChangeOutcome back, String done) {
  final since = back.changedSince;
  return [
    if (back.alreadyDone || back.changed.isEmpty && since == 0)
      'It was put back already.'
    else if (back.changed.isNotEmpty)
      done,
    if (since == 1) '1 was changed again since, and stays.',
    if (since > 1) '$since were changed again since, they stay.',
    if (back.gone == 1) '1 is not in your products any more.',
    if (back.gone > 1) '${back.gone} are not in your products any more.',
  ].join(' ');
}

/// What was changed, right after it: the new prices, the labels for them, and
/// the way back.
class PricesChangedView extends StatelessWidget {
  const PricesChangedView(
    this.done, {
    super.key,
    required this.busy,
    this.onPutBack,
    this.onLabels,
  });

  final PricesChanged done;
  final bool busy;
  final VoidCallback? onPutBack;
  final VoidCallback? onLabels;

  @override
  Widget build(BuildContext context) {
    final n = done.rows.length;
    // How many new labels there are to print.
    final now = n - done.later.length;
    final gone = done.outcome.gone;
    final symbol = Money.symbolOf(context);
    final small = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 46),
      padding: const EdgeInsets.symmetric(horizontal: 16),
    );
    String? waits(ProductModel p) => switch (done.later[p.id]) {
      final next? =>
        'After the ${p.formatQuantity(next.old)} with '
            '${Money.short(symbol, p.mrp)} on them',
      null => null,
    };
    final toy = <String, Widget Function(double)>{
      for (final r in done.rows)
        r.product.id: (size) => ProductAvatar.of(r.product, size: size),
    };
    return Records<({ProductModel product, double before, double after})>(
      top: 8,
      records: done.rows,
      idOf: (r) => r.product.id,
      head: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CountUpText(
            n,
            formatter: (v) {
              final now = v.round();
              return now == 1 ? '1 new price' : '$now new prices';
            },
            style: AppTheme.display(24, color: AppTheme.textPri(context)),
          ),
          const SizedBox(height: 4),
          Text(
            [
              '${done.title}.',
              if (done.later.length == 1)
                'One waits until its old packs are sold. We ask you then.',
              if (done.later.length > 1)
                '${done.later.length} wait until their old packs are sold. We '
                    'ask you then.',
              if (gone == 1) '1 is not in your products any more.',
              if (gone > 1) '$gone are not in your products any more.',
              'You find it in What was changed, and can put it back any day.',
            ].join(' '),
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: AppTheme.textSec(context),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onLabels != null && now > 0)
                OutlinedButton.icon(
                  style: small,
                  onPressed: busy ? null : onLabels,
                  icon: const Icon(Icons.local_offer_rounded, size: 19),
                  label: Text(
                    now == 1 ? 'Print the new label' : 'Print $now new labels',
                  ),
                ),
              if (onPutBack != null)
                OutlinedButton.icon(
                  key: const Key('prices-back'),
                  style: small,
                  onPressed: busy ? null : onPutBack,
                  icon: const Icon(Icons.undo_rounded, size: 19),
                  label: Text(busy ? 'One moment...' : 'Put back'),
                ),
            ],
          ),
          const SizedBox(height: 4),
        ],
      ),
      columns: [
        RecordColumn(
          'Product',
          flex: 3,
          by: (r) => r.product.name.toLowerCase(),
          cell: (_, r) => NameCell(
            r.product.name,
            picture: toy[r.product.id]!(36),
            line: waits(r.product),
          ),
        ),
        RecordColumn(
          'Before',
          width: 110,
          end: true,
          by: (r) => r.before,
          cell: (_, r) => FigureCell(
            r.before > 0 ? Money.short(symbol, r.before) : null,
            strong: false,
          ),
        ),
        RecordColumn(
          'Now',
          width: 110,
          end: true,
          by: (r) => r.after,
          cell: (_, r) => _Moved(r.before, r.after, symbol: symbol, size: 15),
        ),
      ],
      card: (context, r) => RecordCard(
        leading: toy[r.product.id]!(42),
        title: r.product.name,
        subtitle:
            waits(r.product) ??
            (r.before > 0
                ? 'Was ${Money.short(symbol, r.before)}'
                : 'Had none before'),
        trailing: Padding(
          padding: const EdgeInsets.only(left: 8, right: 12),
          child: _Moved(r.before, r.after, symbol: symbol, size: 18),
        ),
      ),
    );
  }
}

/// A price on its way from the old one to the new one.
class _Moved extends StatelessWidget {
  const _Moved(
    this.before,
    this.after, {
    required this.symbol,
    required this.size,
  });

  final double before;
  final double after;
  final String symbol;
  final double size;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: before, end: after),
    duration: reduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 600),
    curve: Curves.easeOutCubic,
    builder: (context, value, _) => Text(
      // On the way in whole rupees, or the paise only flicker.
      Money.short(
        symbol,
        (value - after).abs() < 0.005 ? after : value.roundToDouble(),
      ),
      style: AppTheme.display(
        size,
        weight: FontWeight.w700,
        color: AppTheme.primaryText(context),
      ),
    ),
  );
}
