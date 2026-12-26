import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_visibility.dart';
import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/goods_draft.dart';
import '../../../models/product_model.dart';
import '../../../models/purchase_order_model.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/brought_before.dart';
import '../../../services/goods_sums.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/product_visuals.dart';
import '../../buying/order_words.dart';
import '../../pos/widgets/pos_ui.dart';
import '../goods_in_controller.dart';
import '../line_keys.dart';
import 'van_and_shelf.dart';

/// Rows that belong together, on one panel with thin lines between them.
class GoodsRows extends StatelessWidget {
  const GoodsRows({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.card(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      side: BorderSide(color: AppTheme.dividerC(context)),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0)
            Divider(height: 1, indent: 66, color: AppTheme.dividerC(context)),
          child,
        ],
      ],
    ),
  );
}

/// Who brought it and where it goes, in one line.
class WhoAndWhere extends StatelessWidget {
  const WhoAndWhere({
    super.key,
    required this.controller,
    required this.onWhere,
    this.onWho,
  });

  final GoodsInController controller;

  /// Null where the goods are in already.
  final VoidCallback? onWhere;

  /// Null where the supplier is fixed by the order, or asked for above.
  final VoidCallback? onWho;

  @override
  Widget build(BuildContext context) {
    final draft = controller.draft;
    final several = context.watch<SettingsProvider>().locations.length > 1;
    final name = draft.vendorName;
    final who = name.isEmpty && onWho == null
        ? null
        : _Pick(
            picture: name.isEmpty
                ? const ToyBlock(
                    icon: Icons.local_shipping_rounded,
                    color: AppTheme.primaryColor,
                    size: 32,
                  )
                : LetterBlock(name, size: 32),
            words: name.isEmpty ? 'Who came?' : name,
            strong: name.isNotEmpty,
            onTap: onWho,
          );
    final where = several
        ? _Pick(
            picture: Icon(
              Icons.place_rounded,
              size: 20,
              color: AppTheme.iconMute(context),
            ),
            words: draft.place,
            onTap: onWhere,
          )
        : null;
    if (who == null) {
      return Align(
        alignment: Alignment.centerLeft,
        widthFactor: 1,
        child: where,
      );
    }
    final room =
        MediaQuery.sizeOf(context).width /
        MediaQuery.textScalerOf(context).scale(1);
    return room < 300
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [who, ?where],
          )
        : Row(
            spacing: 8,
            children: [
              Flexible(flex: 3, child: who),
              if (where != null) Flexible(flex: 2, child: where),
            ],
          );
  }
}

class _Pick extends StatelessWidget {
  const _Pick({
    required this.picture,
    required this.words,
    required this.onTap,
    this.strong = false,
  });

  final Widget picture;
  final String words;
  final bool strong;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.card(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      side: BorderSide(color: AppTheme.dividerC(context)),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 7, 10, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              picture,
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  words,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.2,
                    fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.expand_more_rounded,
                  size: 20,
                  color: AppTheme.iconMute(context),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// The picture, the name, a line under it and something at the end.
class _Row extends StatelessWidget {
  const _Row({
    required this.look,
    required this.name,
    required this.onTap,
    this.line = const [],
    this.end,
    this.lead,
    this.faded = false,
  });

  final ProductLook look;
  final String name;
  final List<InlineSpan> line;
  final Widget? end;
  final Widget? lead;
  final bool faded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: EdgeInsets.fromLTRB(lead == null ? 12 : 4, 8, 12, 8),
      child: Row(
        children: [
          ?lead,
          Opacity(
            opacity: faded ? .45 : 1,
            child: ProductAvatar(look: look, size: 40),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: faded
                        ? AppTheme.textTer(context)
                        : AppTheme.textPri(context),
                  ),
                ),
                if (line.isNotEmpty)
                  Text.rich(
                    TextSpan(children: line),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: AppTheme.textTer(context),
                    ),
                  ),
              ],
            ),
          ),
          if (end != null) ...[const SizedBox(width: 10), end!],
        ],
      ),
    ),
  );
}

/// Whatever is worth a word about [line]: free ones, broken ones, another price
/// than the last time.
List<InlineSpan> lineFacts(
  BuildContext context, {
  required DraftLine line,
  required double? lastPrice,
  required String symbol,
  bool withFree = true,

  /// [lastPrice] is what they wrote back that it costs now.
  bool isTold = false,
}) {
  if (!line.came) return const [TextSpan(text: 'did not come')];
  final each = line.each;
  final moved =
      each != null && lastPrice != null && (each - lastPrice).abs() >= 0.005;
  TextSpan strong(String text, Color color) => TextSpan(
    text: text,
    style: TextStyle(color: color, fontWeight: FontWeight.w600),
  );
  final parts = [
    if (line.asked case final asked? when asked != line.pieces)
      TextSpan(
        text:
            'asked for ${LineKeys.wordsOf(line, Count.of(asked, inBox: line.inBox))}',
      ),
    // What was read somewhere, as long as nobody has said what it means.
    if (line.said.isNotEmpty && (line.isNote || !line.counts))
      TextSpan(text: '"${line.said}"'),
    if (line.isNote)
      strong(
        line.said.isEmpty ? 'not in your list yet' : 'What is it?',
        AppTheme.info(context),
      )
    else if (line.isNew)
      strong('new', AppTheme.info(context)),
    if (withFree && !line.free.isZero)
      strong(
        '+ ${LineKeys.wordsOf(line, line.free)} free',
        AppTheme.success(context),
      ),
    if (!line.broken.isZero)
      strong(
        '${LineKeys.wordsOf(line, line.broken)} broken',
        AppTheme.danger(context),
      ),
    if (!line.missing.isZero)
      strong(
        '${LineKeys.wordsOf(line, line.missing)} not here',
        AppTheme.warning(context),
      ),
    if (line.look.isNotEmpty) strong(line.look, AppTheme.warning(context)),
    if (moved)
      strong(
        '${Money.short(symbol, GoodsSums.paise(each))} each, '
        '${isTold ? 'they said' : 'was'} '
        '${Money.short(symbol, GoodsSums.paise(lastPrice))}',
        each > lastPrice
            ? AppTheme.warning(context)
            : AppTheme.success(context),
      )
    else if (isTold && each == null && lastPrice != null)
      TextSpan(
        text:
            'they said ${Money.short(symbol, GoodsSums.paise(lastPrice))} each',
      ),
  ];
  return [
    for (final (i, part) in parts.indexed) ...[
      if (i > 0) const TextSpan(text: ', '),
      part,
    ],
  ];
}

/// One thing on the list: how many, and what it comes to.
class GoodsLineRow extends StatelessWidget {
  const GoodsLineRow({
    super.key,
    required this.line,
    required this.product,
    required this.amount,
    required this.lastPrice,
    required this.symbol,
    required this.onTap,
    this.onCame,
    this.ticked = false,
    this.isTold = false,
  });

  final DraftLine line;
  final ProductModel? product;
  final ({double amount, bool isTyped})? amount;
  final double? lastPrice;
  final String symbol;
  final VoidCallback onTap;

  /// Only for what was asked for: whether it came.
  final ValueChanged<bool>? onCame;

  /// It stands among things that may still come, so it says that it did.
  final bool ticked;

  /// [lastPrice] is what they wrote back that it costs now.
  final bool isTold;

  @override
  Widget build(BuildContext context) {
    final quiet = !line.came;
    final came = onCame;
    return _Row(
      look: product == null
          ? ProductLook.named(line.name)
          : ProductLook.of(product!),
      name: line.name,
      faded: quiet,
      line: lineFacts(
        context,
        line: line,
        lastPrice: lastPrice,
        symbol: symbol,
        isTold: isTold,
      ),
      lead: came == null
          ? null
          : Checkbox(
              value: line.came,
              semanticLabel: '${line.name} came',
              onChanged: (value) => came(value ?? false),
            ),
      end: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (ticked) ...[
                Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: AppTheme.success(context),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                quiet ? '–' : LineKeys.wordsOf(line, line.paid),
                style: AppTheme.display(
                  16,
                  color: line.counts || quiet
                      ? AppTheme.textPri(context)
                      : AppTheme.warning(context),
                ),
              ),
            ],
          ),
          if (amount case final amount? when !quiet)
            Text(
              Money.short(symbol, amount.amount),
              style: TextStyle(
                fontSize: 13,
                fontFeatures: AppTheme.tabular,
                fontWeight: amount.isTyped ? FontWeight.w600 : FontWeight.w400,
                color: amount.isTyped
                    ? AppTheme.textSec(context)
                    : AppTheme.textMute(context),
              ),
            ),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// Something they bring often. The button takes as much as the last time.
class UsualRow extends StatelessWidget {
  const UsualRow({
    super.key,
    required this.one,
    required this.onAsLast,
    required this.onTap,
  });

  final BroughtBefore one;
  final VoidCallback onAsLast;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final product = one.product;
    final last = one.pieces > 0 ? product.formatQuantity(one.pieces) : '';
    final left = product.shelfQuantity;
    return _Row(
      look: ProductLook.of(product),
      name: product.name,
      line: [
        TextSpan(
          text: left <= 0
              ? 'none left'
              : '${product.formatQuantity(left)} left',
          style: left <= 0
              ? TextStyle(
                  color: AppTheme.danger(context),
                  fontWeight: FontWeight.w600,
                )
              : null,
        ),
        if (one.day case final day?)
          TextSpan(text: ', came ${AppDates.shortDay.format(day)}'),
      ],
      end: Semantics(
        button: true,
        label: last.isEmpty
            ? 'Write how many ${product.name} came'
            : '$last of ${product.name}, as the last time',
        excludeSemantics: true,
        onTap: onAsLast,
        child: Material(
          color: AppTheme.primaryTint(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onAsLast,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    last.isEmpty ? '+' : '+ $last',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryText(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      onTap: onTap,
    );
  }
}

/// A product that was looked for by its name.
class FoundRow extends StatelessWidget {
  const FoundRow({super.key, required this.product, required this.onTap});

  final ProductModel product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Row(
    look: ProductLook.of(product),
    name: product.name,
    line: [
      TextSpan(
        text: [
          '${product.formatQuantity(product.shelfQuantity)} left',
          if (product.company.isNotEmpty) product.company,
        ].join(', '),
      ),
    ],
    end: Icon(Icons.add_rounded, color: AppTheme.primaryText(context)),
    onTap: onTap,
  );
}

/// What was typed is no product yet.
class NewThingRow extends StatelessWidget {
  const NewThingRow({
    super.key,
    required this.name,
    required this.mayAdd,
    required this.onTap,
    this.lookedForAgain = false,
  });

  final String name;

  /// Without the right to add products it is written down for the owner.
  final bool mayAdd;
  final VoidCallback onTap;

  /// Some products are not on this phone yet, and it may be one of them.
  final bool lookedForAgain;

  @override
  Widget build(BuildContext context) => _Row(
    look: ProductLook.named(name),
    name: mayAdd ? 'Add "$name" to your list' : 'Write "$name" down',
    line: [
      TextSpan(
        text: lookedForAgain
            ? 'Not all of your products are here yet. The app looks for it again'
            : mayAdd
            ? 'It is new, and it goes in with the rest'
            : 'It is new. The owner adds it to the list later',
      ),
    ],
    end: Icon(Icons.fiber_new_rounded, color: AppTheme.primaryText(context)),
    onTap: onTap,
  );
}

/// What has to be known before this list goes in: that the bill is in already, or
/// that some of its lines are a question.
class ListNotes extends StatelessWidget {
  const ListNotes({
    super.key,
    required this.open,
    required this.sameBill,
    required this.onSeeSame,
    required this.onForgetSame,
    required this.onNextOpen,
  });

  /// Lines with a question.
  final int open;
  final ({DateTime day, String by, String id})? sameBill;
  final VoidCallback onSeeSame;
  final VoidCallback onForgetSame;
  final VoidCallback onNextOpen;

  @override
  Widget build(BuildContext context) {
    final same = sameBill;
    final looks =
        same != null &&
        same.id.isNotEmpty &&
        pageIsOpen(context, AppRoutes.goodsCame);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SomeAreMissing(),
        if (same != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PosNotice(
              'This bill is in already. '
              '${same.by.isEmpty ? 'It went in' : '${same.by} put it in'} on '
              '${AppDates.day.format(same.day)}.',
              tone: PosTone.danger,
              actionLabel: looks ? 'Look at it' : 'It is another one',
              onAction: looks ? onSeeSame : onForgetSame,
            ),
          ),
        if (open > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PosNotice(
              open == 1
                  ? 'One line has a question. Compare it with the paper.'
                  : '$open lines have a question. Compare them with the paper.',
              tone: PosTone.warning,
              actionLabel: 'Show me',
              onAction: onNextOpen,
            ),
          ),
      ],
    );
  }
}

/// The line is slow, and this phone has only the first products of a big shop. Said
/// before somebody takes a thing they have for a new one.
class _SomeAreMissing extends StatelessWidget {
  const _SomeAreMissing();

  @override
  Widget build(BuildContext context) {
    final products = context.watch<ProductProvider>();
    if (!products.isOnlyPart) return const SizedBox.shrink();
    final coming = products.isLoadingAnalytics;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PosNotice(
        coming
            ? 'The rest of your products is coming.'
            : 'Not all of your products are here yet, the internet is slow. A name '
                  'that is not found is only written down, and the app looks for it '
                  'again.',
        tone: PosTone.warning,
        actionLabel: coming ? null : 'Load the rest',
        onAction: coming ? null : () => products.loadAnalytics(force: true),
      ),
    );
  }
}

/// What the supplier at the door was asked for. "It came" puts all of it on the
/// list, and only what is different has to be changed.
class AskedOfThem extends StatelessWidget {
  const AskedOfThem({
    super.key,
    required this.order,
    required this.onCame,
    this.isNext = true,
  });

  final PurchaseOrderModel order;
  final VoidCallback onCame;

  /// Nothing is counted yet, so this is what comes next. After that it is the
  /// button that puts the goods in.
  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final lines = [
      for (final line in order.items)
        if (line.stillToCome > 0) line,
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    final things = lines.length == 1 ? '1 thing' : '${lines.length} things';
    final came = order.status == POStatus.partial ? 'The rest came' : 'It came';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Row(
                children: [
                  const ToyBlock(
                    icon: Icons.receipt_long_rounded,
                    color: AppTheme.accentColor,
                    size: 32,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          order.status == POStatus.partial
                              ? '$things of your list should still come'
                              : 'You asked for $things '
                                    '${dayWords(order.askedOn)}',
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        Text(
                          lines.map((line) => line.productName).join(', '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.35,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (isNext)
                ShimmerButton(label: came, onPressed: onCame)
              else
                OutlinedButton(onPressed: onCame, child: Text(came)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Another delivery that was begun here and is not in yet.
class OtherVan extends StatelessWidget {
  const OtherVan({super.key, required this.draft, required this.onOpen});

  final GoodsDraft draft;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final things = draft.things;
    final name = draft.vendorName.isEmpty
        ? 'Another delivery'
        : draft.vendorName;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppTheme.noteFill(context, AppTheme.info(context)),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
            child: Row(
              children: [
                LetterBlock(name, size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$name, ${things == 1 ? '1 thing' : '$things things'}. Not in '
                    'stock yet.',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Go on',
                  style: TextStyle(
                    fontSize: 14,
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

/// Some of what was asked for is not here: is it coming at all?
class RestOfIt extends StatelessWidget {
  const RestOfIt({super.key, required this.isComing, required this.onChanged});

  final bool isComing;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 6,
    children: [
      PosChoice(
        label: 'It is not coming',
        selected: !isComing,
        onTap: () => onChanged(false),
      ),
      PosChoice(
        label: 'It comes another day',
        selected: isComing,
        onTap: () => onChanged(true),
      ),
    ],
  );
}

/// The toy of [line] for the shelf.
OnShelf onShelf(DraftLine line, ProductModel? product) {
  final look = product == null
      ? ProductLook.named(line.name)
      : ProductLook.of(product);
  return (id: line.id, toy: look.toy, letter: look.letter, paint: look.paint);
}
