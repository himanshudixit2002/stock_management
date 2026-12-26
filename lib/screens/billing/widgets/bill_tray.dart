import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../models/customer_model.dart';
import '../../../models/product_model.dart';
import '../../../utils/bill_words.dart';
import '../../../utils/date_formats.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/product_visuals.dart';
import '../bill_form.dart';

/// The answers to the question of the moment, in one row under the paper that can
/// be pushed sideways: first people, then goods.
///
/// It stands in the same place all the time. In a list above it the next thing had
/// moved away with every tap.
class BillTray extends StatelessWidget {
  const BillTray({
    super.key,
    required this.title,
    required this.children,
    this.rows = 1,
  });

  final String title;
  final List<Widget> children;

  /// Two, where the phone is long enough to leave room for the paper.
  final int rows;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Semantics(
          container: true,
          header: true,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: rows == 1 || children.length < 5
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // One below the other and then to the right, so that the first
                  // ones are all in view.
                  for (final row in const [0, 1])
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = row; i < children.length; i += 2)
                          children[i],
                      ],
                    ),
                ],
              ),
      ),
    ],
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.picture,
    required this.name,
    required this.onTap,
    this.line = '',
    this.isOn = false,
    this.label,
  });

  final Widget picture;
  final String name;
  final String line;

  /// It is on the bill.
  final bool isOn;
  final VoidCallback onTap;

  /// Read out in place of the words on it.
  final String? label;

  @override
  Widget build(BuildContext context) {
    // Wider with big letters, so that a name still says something.
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.7);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: label != null,
      onTap: label == null ? null : onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        child: SizedBox(
          width: 96 * scale,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    picture,
                    if (isOn)
                      Positioned(
                        right: -7,
                        top: -5,
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppTheme.surface(context),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.check_circle_rounded,
                            size: 20,
                            color: AppTheme.success(context),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                if (line.isNotEmpty)
                  // Two lines and not smaller letters: what somebody owes was
                  // read out in letters of 10.
                  Text(
                    line,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryText(context),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Who buys?"
List<Widget> peopleTiles({
  required List<CustomerModel> people,
  required String Function(CustomerModel customer) lineOf,
  required ValueChanged<CustomerModel> onPick,
  required VoidCallback onOther,
  VoidCallback? onWalkIn,
  int most = 12,
}) => [
  if (onWalkIn != null)
    _Tile(
      key: const Key('bill-walk-in'),
      onTap: onWalkIn,
      picture: const ToyBlock(
        icon: Icons.directions_walk_rounded,
        color: AppTheme.warningColor,
        size: 40,
      ),
      name: walkInName,
    ),
  _Tile(
    key: const Key('bill-who-other'),
    onTap: onOther,
    picture: const ToyBlock(
      icon: Icons.person_search_rounded,
      color: AppTheme.primaryColor,
      size: 40,
    ),
    name: people.isEmpty ? 'Write their name' : 'Find a name',
  ),
  for (final customer in people.take(most))
    _Tile(
      key: Key('bill-who-${customer.id}'),
      onTap: () => onPick(customer),
      picture: LetterBlock(customer.name, size: 40),
      name: customer.name,
      line: lineOf(customer),
    ),
];

/// What they mostly take, each as many as the last time.
List<Widget> goodsTiles({
  required BillForm form,
  required List<ProductModel> goods,
  required void Function(BillLine line) onOpen,
  required VoidCallback onSame,
}) {
  final last = form.habits.last;
  final here = {for (final line in form.lines) line.productId: line};
  return [
    // It stays there when something is on the bill. If it went, everything after it
    // would move, and the next tap would land on another thing.
    if (last != null && last.items.length > 1)
      _Tile(
        key: const Key('bill-same-again'),
        isOn: form.hasAllOf(last),
        onTap: onSame,
        picture: const ToyBlock(
          icon: Icons.replay_rounded,
          color: AppTheme.warningColor,
          size: 40,
        ),
        name: 'All ${last.items.length} as on',
        line: AppDates.shortDay.format(last.invoiceDate),
        label:
            'All ${last.items.length} things as on '
            '${AppDates.day.format(last.invoiceDate)}',
      ),
    for (final product in goods)
      () {
        final line = here[product.id];
        final before = form.habits.pieces[product.id] ?? 0;
        return _Tile(
          key: Key('bill-offer-${product.id}'),
          isOn: line != null,
          picture: ProductAvatar.of(product, size: 40),
          name: product.name,
          line: line != null
              ? line.wordsOf(line.pieces)
              : before > 0
              ? '+ ${product.formatQuantity(before)}'
              : '',
          onTap: () {
            if (line != null) return onOpen(line);
            HapticFeedback.selectionClick();
            final (added, _) = form.add(
              product,
              pieces: before > 0 ? before : null,
            );
            // Nobody knows how many they want: that is the next thing to say.
            if (before <= 0) onOpen(added);
          },
        );
      }(),
  ];
}
