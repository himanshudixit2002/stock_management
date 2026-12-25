import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../services/change_book.dart';
import '../../services/shelves.dart';
import '../../services/size_kinds.dart';
import '../../utils/date_formats.dart';
import '../../widgets/animations.dart';
import '../../widgets/show_sheet.dart';
import 'move_sheet.dart';
import 'shelf_actions.dart';
import 'shelf_board.dart';

/// The room every card on the wall page has.
class _Card extends StatelessWidget {
  const _Card({
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 14),
  });

  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.card(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      side: BorderSide(color: AppTheme.glassBorderCont(context)),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

Text _title(BuildContext context, String words) => Text(
  words,
  style: TextStyle(
    fontSize: 16,
    height: 1.3,
    fontWeight: FontWeight.w700,
    color: AppTheme.textPri(context),
  ),
);

Text _line(BuildContext context, String words) => Text(
  words,
  style: TextStyle(fontSize: 14, height: 1.4, color: AppTheme.textSec(context)),
);

/// "today 11:20 am", "yesterday", "12 Dec".
String _when(DateTime at) => switch (AppDates.daysUntil(at)) {
  0 => 'today ${AppDates.time.format(at).toLowerCase()}',
  -1 => 'yesterday',
  _ => AppDates.of('d MMM').format(at),
};

/// The box beside the wall: goods on no shelf, and what the app thinks of them.
class LooseBox extends StatelessWidget {
  const LooseBox({
    super.key,
    required this.wall,
    required this.busy,
    required this.onPut,
    required this.onLook,
    required this.onOpen,
  });

  final Shelves wall;
  final bool busy;

  /// Puts the goods of an idea where it says.
  final ValueChanged<ShelfIdea> onPut;

  /// Shows them first.
  final ValueChanged<ShelfIdea> onLook;

  /// Opens all loose goods.
  final VoidCallback onOpen;

  static bool shows(Shelves wall) =>
      wall.loose.isNotEmpty || wall.ideas.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final loose = wall.loose.length;
    final idea = wall.ideas.firstOrNull;
    final byKind = wall.kind == ShelfKind.category;
    final n = idea?.goods.length ?? 0;
    final some = loose <= 1
        ? 'It'
        : n == 1
        ? 'One of them'
        : '$n of them';
    return _Card(
      children: [
        _title(context, switch (loose) {
          0 => 'Some products have a better shelf',
          1 => byKind ? '1 product is on no shelf' : '1 product has no company',
          _ =>
            byKind
                ? '$loose products are on no shelf'
                : '$loose products have no company',
        }),
        if (idea != null) ...[
          const SizedBox(height: 2),
          _line(
            context,
            loose == 0
                ? '$n could go on ${idea.name}.'
                : idea.shelf == null
                ? '$some could go on a new shelf: ${idea.name}.'
                : '$some could go on ${idea.name}.',
          ),
          const SizedBox(height: 10),
          SizedBox(height: 52, child: ToyRowOnCard(goods: idea.goods)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ShimmerButton(
                key: const Key('idea-put'),
                fullWidth: false,
                label: busy
                    ? 'Moving…'
                    : idea.shelf == null
                    ? 'Make it, put $n there'
                    : 'Put $n on ${idea.name}',
                onPressed: busy ? null : () => onPut(idea),
              ),
              TextButton(
                onPressed: busy ? null : () => onLook(idea),
                child: const Text('Look first'),
              ),
              if (loose > n)
                TextButton(
                  onPressed: busy ? null : onOpen,
                  child: Text('See all $loose'),
                ),
            ],
          ),
        ] else ...[
          const SizedBox(height: 10),
          SizedBox(height: 52, child: ToyRowOnCard(goods: wall.loose)),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: ShimmerButton(
              fullWidth: false,
              label: byKind ? 'Put them away' : 'Say who makes them',
              onPressed: onOpen,
            ),
          ),
        ],
      ],
    );
  }
}

/// Toys side by side on a light card.
class ToyRowOnCard extends StatelessWidget {
  const ToyRowOnCard({super.key, required this.goods});

  final List<ProductModel> goods;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppTheme.peacock,
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: ToyRow(goods: goods, tallest: 42),
    ),
  );
}

/// "Biscuit and Biscuits look the same."
class TwinsCard extends StatelessWidget {
  const TwinsCard({
    super.key,
    required this.kind,
    required this.stays,
    required this.goes,
    required this.busy,
    required this.onJoin,
    required this.onApart,
  });

  final ShelfKind kind;
  final Shelf stays;
  final Shelf goes;
  final bool busy;
  final VoidCallback onJoin;
  final VoidCallback onApart;

  @override
  Widget build(BuildContext context) {
    Widget one(Shelf shelf) => Expanded(
      child: Row(
        children: [
          shelfPicture(kind, shelf.name),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  shelf.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                _line(context, ShelfActions.goodsSaid(shelf.goods.length)),
              ],
            ),
          ),
        ],
      ),
    );
    return _Card(
      children: [
        _title(context, 'These look the same'),
        const SizedBox(height: 12),
        Row(children: [one(stays), const SizedBox(width: 12), one(goes)]),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilledButton.tonal(
              key: const Key('twins-join'),
              onPressed: busy ? null : onJoin,
              child: const Text('Put together'),
            ),
            TextButton(
              onPressed: busy ? null : onApart,
              child: const Text('No, they differ'),
            ),
          ],
        ),
      ],
    );
  }
}

/// "Are these sizes, or kinds of products?" For a shop that wrote its kinds down
/// where the sizes go.
class KindsCard extends StatelessWidget {
  const KindsCard({
    super.key,
    required this.kinds,
    required this.busy,
    required this.onKinds,
    required this.onSizes,
  });

  final SizeKinds kinds;
  final bool busy;
  final VoidCallback onKinds;
  final VoidCallback onSizes;

  @override
  Widget build(BuildContext context) {
    final shown = kinds.kinds.take(6).toList();
    final more = kinds.kinds.length - shown.length;
    return _Card(
      children: [
        _title(context, 'Are these sizes, or kinds of products?'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 14,
          runSpacing: 8,
          children: [
            for (final kind in shown)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  shelfPicture(ShelfKind.category, kind.name, size: 32),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '${kind.name} ${kind.goods.length}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                ],
              ),
            if (more > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _line(context, 'and $more more'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        _line(
          context,
          'As kinds, each one gets a small shelf of its own. As sizes, they stay '
          'with the product.',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilledButton.tonal(
              key: const Key('kinds-yes'),
              onPressed: busy ? null : onKinds,
              child: const Text('Kinds of products'),
            ),
            TextButton(
              onPressed: busy ? null : onSizes,
              child: const Text('Sizes'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Shelves with nothing on them, and one tap to be rid of them.
class EmptyShelvesCard extends StatelessWidget {
  const EmptyShelvesCard({
    super.key,
    required this.empty,
    required this.busy,
    required this.onOpen,
    required this.onSweep,
  });

  final List<Shelf> empty;
  final bool busy;
  final ValueChanged<Shelf> onOpen;

  /// Null for somebody who may not.
  final VoidCallback? onSweep;

  @override
  Widget build(BuildContext context) {
    final n = empty.length;
    return _Card(
      children: [
        _title(context, n == 1 ? '1 shelf is empty' : '$n shelves are empty'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final shelf in empty.take(12))
              ActionChip(
                label: Text(shelf.name),
                onPressed: () => onOpen(shelf),
              ),
            if (n > 12)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _line(context, 'and ${n - 12} more'),
              ),
          ],
        ),
        if (onSweep != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: AppTheme.flushText,
              key: const Key('sweep'),
              onPressed: busy ? null : onSweep,
              child: Text(n == 1 ? 'Sweep it away' : 'Sweep them away'),
            ),
          ),
      ],
    );
  }
}

/// What was moved lately, each with a way back.
class LastChanges extends StatelessWidget {
  const LastChanges({
    super.key,
    required this.changes,
    required this.busy,
    required this.onPutBack,
    required this.onMore,
  });

  final List<ProductChange> changes;
  final bool busy;

  /// Null for somebody who may not.
  final ValueChanged<ProductChange>? onPutBack;

  /// Null when all are shown.
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
        child: Text(
          'Last changes',
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ),
      _Card(
        padding: EdgeInsets.zero,
        children: [
          for (final (i, change) in changes.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          change.title,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        _line(
                          context,
                          [
                            if (change.byName.isNotEmpty) change.byName,
                            _when(change.at),
                          ].join(', '),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (change.putBack)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: _line(context, 'Was put back'),
                    )
                  else if (onPutBack != null)
                    TextButton(
                      onPressed: busy ? null : () => onPutBack!(change),
                      child: const Text('Put back'),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
      if (onMore != null)
        TextButton(onPressed: onMore, child: const Text('Show older ones')),
    ],
  );
}

/// The goods of an idea, to look at before they are moved.
Future<List<ProductModel>?> lookFirst(BuildContext context, ShelfIdea idea) =>
    showSheet<List<ProductModel>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _LookSheet(idea),
    );

class _LookSheet extends StatefulWidget {
  const _LookSheet(this.idea);

  final ShelfIdea idea;

  @override
  State<_LookSheet> createState() => _LookSheetState();
}

class _LookSheetState extends State<_LookSheet> {
  late final _on = {for (final p in widget.idea.goods) p.id};

  @override
  Widget build(BuildContext context) {
    final goods = widget.idea.goods;
    return SlideUpSheet(
      title: 'On ${widget.idea.name}?',
      subtitle: 'Take off what does not belong there.',
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 6),
                children: [
                  for (final p in goods)
                    CheckboxListTile(
                      value: _on.contains(p.id),
                      title: Text(p.name),
                      subtitle: p.company.isEmpty ? null : Text(p.company),
                      onChanged: (_) =>
                          setState(() => _on.remove(p.id) || _on.add(p.id)),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
              child: ShimmerButton(
                label: 'Put ${_on.length} on ${widget.idea.name}',
                onPressed: _on.isEmpty
                    ? null
                    : () => Navigator.pop(context, [
                        for (final p in goods)
                          if (_on.contains(p.id)) p,
                      ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
