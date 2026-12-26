import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/shelves.dart';
import '../../utils/category_tree.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/name_order.dart';
import '../../utils/racks.dart';
import '../../utils/same_name.dart';
import '../../widgets/animations.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/no_products_yet.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/show_sheet.dart';
import 'move_sheet.dart';
import 'rack_sheet.dart';
import 'shelf_actions.dart';
import 'shelf_board.dart';

/// One shelf, open: what stands on it, and what a person can do with it.
///
/// A tap on a toy picks it, a tap on its name opens the product. [shelf] is null
/// for the goods that are on no shelf.
class ShelfGoods extends StatefulWidget {
  const ShelfGoods({
    super.key,
    required this.wall,
    required this.shelf,
    required this.actions,
    required this.onDone,
    required this.onOpenShelf,
    this.bringing = false,
    this.wide = false,
  });

  final Shelves wall;
  final Shelf? shelf;
  final ShelfActions actions;
  final ValueChanged<ShelvesDone> onDone;

  /// Opens one of its small shelves, by id.
  final ValueChanged<String> onOpenShelf;

  /// Opens with the goods of the other shelves, to choose what comes here.
  final bool bringing;

  /// Beside the wall, on a computer. Goods can be dragged over to it.
  final bool wide;

  @override
  State<ShelfGoods> createState() => _ShelfGoodsState();
}

class _ShelfGoodsState extends State<ShelfGoods> {
  final _search = TextEditingController();
  final _picked = <String>{};
  late bool _bringing = widget.bringing;
  bool _busy = false;

  ShelfKind get _kind => widget.wall.kind;
  Shelf? get _shelf => widget.shelf;

  @override
  void initState() {
    super.initState();
    if (_bringing) _pickFitting();
  }

  @override
  void didUpdateWidget(ShelfGoods old) {
    super.didUpdateWidget(old);
    if (old.shelf?.id == widget.shelf?.id) return;
    _picked.clear();
    _search.clear();
    _bringing = widget.bringing;
    if (_bringing) _pickFitting();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _pickFitting() {
    if (_shelf case final shelf?) {
      _picked.addAll(widget.wall.fitting(shelf).map((p) => p.id));
    }
  }

  /// What the list is made of: this shelf, or everything else.
  List<ProductModel> get _source {
    final shelf = _shelf;
    if (shelf == null) return widget.wall.loose;
    // What stands on the small shelves is seen there. A search looks everywhere.
    if (!_bringing) return _words.isEmpty ? shelf.own : shelf.goods;
    final fitting = widget.wall.fitting(shelf);
    final first = {for (final p in fitting) p.id};
    final rest =
        [
            ...widget.wall.loose,
            for (final other in widget.wall.all)
              if (other.id != shelf.id) ...other.own,
          ].where((p) => !first.contains(p.id)).toList()
          ..sort((a, b) => compareNames(a.name, b.name));
    return [...fitting, ...rest];
  }

  List<String> get _words => [
    for (final word in _search.text.toLowerCase().split(RegExp(r'\s+')))
      if (word.isNotEmpty) word,
  ];

  List<ProductModel> _shown(List<ProductModel> goods) {
    final words = _words;
    if (words.isEmpty) return goods;
    return [
      for (final p in goods)
        if (words.every('${p.name} ${p.company}'.toLowerCase().contains)) p,
    ];
  }

  void _toggle(ProductModel product) {
    HapticFeedback.selectionClick();
    setState(() {
      _picked.remove(product.id) || _picked.add(product.id);
    });
  }

  Future<void> _run(Future<ShelvesDone?> Function() step) async {
    if (_busy) return;
    setState(() => _busy = true);
    final say = widget.onDone;
    final done = await step();
    if (!mounted) {
      // The shelf itself is gone, and this page with it: the news of that can be
      // here before the answer. What was done is said all the same.
      if (done != null) say(done);
      return;
    }
    setState(() {
      _busy = false;
      if (done != null) {
        _picked.clear();
        _bringing = false;
        _search.clear();
      }
    });
    if (done == null) {
      showErrorSnackBar(context, widget.actions.error ?? 'Could not save.');
    } else {
      HapticFeedback.mediumImpact();
      say(done);
    }
  }

  Future<void> _moveTo(List<ProductModel> goods) async {
    final to = await askWhere(
      context,
      wall: widget.wall,
      goods: goods,
      from: _shelf?.id ?? '',
      mayMake: widget.actions.mayMake(_kind),
    );
    if (to == null || !mounted) return;
    unawaited(_run(() => widget.actions.move(_kind, goods, to)));
  }

  Future<void> _joinWith() async {
    final from = _shelf!;
    final to = await askWhere(
      context,
      wall: widget.wall,
      goods: from.goods,
      from: from.id,
      mayMake: false,
    );
    if (to?.shelf == null || !mounted) return;
    unawaited(_run(() => widget.actions.join(_kind, from, to!.shelf!)));
  }

  Future<void> _hangOn() async {
    final shelf = _shelf!;
    final to = await askWhere(
      context,
      wall: widget.wall,
      goods: const [],
      from: shelf.id,
      mayMake: false,
      onlyBig: true,
    );
    if (to?.shelf == null || !mounted) return;
    unawaited(_run(() => widget.actions.hang(shelf, to!.shelf!)));
  }

  Future<void> _rename() async {
    final shelf = _shelf!;
    final name = await showSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _RenameSheet(shelf: shelf, wall: widget.wall),
    );
    if (name == null || !mounted) return;
    final other = widget.wall.all
        .where((s) => s.id != shelf.id && s.name == name)
        .firstOrNull;
    unawaited(
      _run(
        () => other != null
            ? widget.actions.join(_kind, shelf, other)
            : widget.actions.rename(_kind, shelf, name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = _source;
    final shown = _shown(all);
    final mayMove = widget.actions.mayMove;
    // Those on its small shelves too: they are found with a search, and stay
    // picked when that is cleared.
    final whole = _bringing ? all : _shelf?.goods ?? all;
    final picked = [
      for (final p in whole)
        if (_picked.contains(p.id)) p,
    ];
    if (picked.length < _picked.length) {
      _picked
        ..clear()
        ..addAll(picked.map((p) => p.id));
    }
    final small = _bringing || _words.isNotEmpty
        ? const <Shelf>[]
        : _shelf?.small ?? const <Shelf>[];
    final first = small.isEmpty ? 0 : 1;
    return Column(
      children: [
        _head(context, whole, shown),
        Expanded(
          child: all.isEmpty && small.isEmpty && _words.isEmpty
              ? _nothing(context)
              : shown.isEmpty && small.isEmpty
              ? NotFoundState(
                  title: 'Nothing found',
                  message: 'No product here has "${_search.text.trim()}".',
                )
              : ListView.builder(
                  key: PageStorageKey('shelf-${_shelf?.id}-$_bringing'),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 24),
                  itemCount: first + shown.length,
                  itemBuilder: (context, at) {
                    if (at < first) return _smallShelves(small, mayMove);
                    final p = shown[at - first];
                    return _GoodRow(
                      key: ValueKey(p.id),
                      product: p,
                      picked: _picked.contains(p.id),
                      where: _bringing
                          ? _standsNow(p)
                          : p.categoryId != _shelf?.id &&
                                _shelf?.small.isNotEmpty == true
                          ? 'On ${p.categoryName}'
                          : p.company,
                      wide: widget.wide,
                      onPick: mayMove ? () => _toggle(p) : null,
                      onOpen: _picked.isNotEmpty && mayMove
                          ? () => _toggle(p)
                          : () => openRecord(
                              context,
                              AppRoutes.productDetail,
                              id: p.id,
                              arguments: p,
                            ),
                      dragging: widget.wide && mayMove && !_bringing
                          ? (_picked.contains(p.id) ? picked : [p])
                          : null,
                    );
                  },
                ),
        ),
        if (picked.isNotEmpty) _bar(context, picked),
      ],
    );
  }

  Widget _smallShelves(List<Shelf> small, bool mayMove) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 2, 4, 12),
    child: LayoutBuilder(
      builder: (context, box) {
        const gap = 10.0;
        final letters = MediaQuery.textScalerOf(context).scale(1);
        final across = math.max(1, box.maxWidth ~/ (158 * letters));
        final width = (box.maxWidth - gap * (across - 1)) / across;
        Widget board(Shelf shelf, {bool waiting = false}) => SmallBoard(
          key: Key('small-${shelf.name}'),
          shelf: shelf,
          waiting: waiting,
          onTap: () => widget.onOpenShelf(shelf.id),
        );
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final shelf in small)
              SizedBox(
                width: width,
                child: !widget.wide || !mayMove
                    ? board(shelf)
                    : DragTarget<List<ProductModel>>(
                        onWillAcceptWithDetails: (_) => !_busy,
                        onAcceptWithDetails: (held) => _run(
                          () => widget.actions.move(
                            _kind,
                            held.data,
                            ShelfTarget.on(shelf),
                          ),
                        ),
                        builder: (context, over, _) =>
                            board(shelf, waiting: over.isNotEmpty),
                      ),
              ),
          ],
        );
      },
    ),
  );

  String _standsNow(ProductModel p) {
    final now = _kind == ShelfKind.category ? p.categoryName : p.company;
    return now.trim().isEmpty ? 'On no shelf' : 'On $now now';
  }

  Widget _head(
    BuildContext context,
    List<ProductModel> whole,
    List<ProductModel> shown,
  ) {
    final shelf = _shelf;
    final big = shelf == null ? null : widget.wall.bigOf(shelf);
    final low = shelf?.low ?? 0;
    final mayClear = widget.actions.mayClear(_kind) && shelf != null;
    final mayMove = widget.actions.mayMove;
    final count = _bringing
        ? 'Pick what stands here'
        : [
            if (big != null) 'On ${big.name}',
            ShelfActions.goodsSaid(whole.length),
            if (low > 0) '$low nearly finished',
          ].join(' · ');
    final allPicked =
        shown.isNotEmpty && shown.every((p) => _picked.contains(p.id));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  count,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ),
              if (_bringing)
                TextButton(
                  onPressed: () => setState(() {
                    _bringing = false;
                    _picked.clear();
                    _search.clear();
                  }),
                  child: const Text('Close'),
                )
              else ...[
                if (mayClear)
                  TextButton(
                    onPressed: _busy ? null : _rename,
                    child: const Text('Rename'),
                  ),
                if (shelf != null && mayMove)
                  PopupMenuButton<VoidCallback>(
                    key: const Key('shelf-more'),
                    tooltip: 'More',
                    icon: const Icon(Icons.more_vert_rounded),
                    onSelected: (run) => run(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: () => setState(() {
                          _bringing = true;
                          _picked.clear();
                        }),
                        child: const Text('Bring products here'),
                      ),
                      if (mayClear && widget.wall.all.length > 1)
                        PopupMenuItem(
                          value: _joinWith,
                          child: const Text('Put all on another shelf'),
                        ),
                      if (mayClear && big != null)
                        PopupMenuItem(
                          value: () =>
                              _run(() => widget.actions.takeOut(shelf, big)),
                          child: Text('Take it off ${big.name}'),
                        )
                      else if (mayClear &&
                          _kind == ShelfKind.category &&
                          widget.wall.big.length > 1)
                        PopupMenuItem(
                          value: _hangOn,
                          child: const Text('Make it a small shelf'),
                        ),
                      if (mayClear && shelf.isEmpty)
                        PopupMenuItem(
                          value: () =>
                              _run(() => widget.actions.sweep(_kind, [shelf])),
                          child: const Text('Sweep it away'),
                        ),
                    ],
                  ),
              ],
            ],
          ),
          if (shelf != null && !_bringing && _kind == ShelfKind.category)
            _RackLine(shelf: shelf),
          if (whole.length > 7) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('shelf-search'),
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: _bringing ? 'Find a product' : 'Find here',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Icons.clear_rounded),
                              onPressed: () => setState(_search.clear),
                            ),
                    ),
                  ),
                ),
                if (mayMove) ...[
                  const SizedBox(width: 6),
                  TextButton(
                    onPressed: shown.isEmpty
                        ? null
                        : () => setState(
                            () => allPicked
                                ? _picked.removeAll(shown.map((p) => p.id))
                                : _picked.addAll(shown.map((p) => p.id)),
                          ),
                    child: Text(allPicked ? 'None' : 'All ${shown.length}'),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _nothing(BuildContext context) {
    if (_shelf == null && NoProductsYet.isSo(context)) {
      return const NoProductsYet(then: 'New ones without a shelf stand here.');
    }
    if (_shelf == null) {
      return const EmptyStateWidget(
        icon: Icons.check_rounded,
        title: 'Everything has its shelf',
        subtitle: 'New products without one are shown here.',
      );
    }
    final fitting = widget.wall.fitting(_shelf!);
    final mayMove = widget.actions.mayMove;
    return EmptyStateWidget(
      icon: Icons.shelves,
      title: 'Nothing stands here yet',
      subtitle: fitting.isEmpty || !mayMove
          ? 'Pick products on another shelf and move them here.'
          : fitting.length == 1
          ? '1 product looks as if it belongs here.'
          : '${fitting.length} products look as if they belong here.',
      buttonText: mayMove ? 'Choose products' : null,
      onButtonPressed: mayMove
          ? () => setState(() {
              _bringing = true;
              _pickFitting();
            })
          : null,
    );
  }

  Widget _bar(BuildContext context, List<ProductModel> picked) => Material(
    color: AppTheme.surface(context),
    elevation: 8,
    shadowColor: Colors.black26,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 14, 10),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Pick none',
              onPressed: _busy ? null : () => setState(_picked.clear),
              icon: const Icon(Icons.close_rounded),
            ),
            Expanded(
              child: Text(
                '${picked.length} picked',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              flex: 2,
              child: Align(
                alignment: Alignment.centerRight,
                child: ShimmerButton(
                  key: const Key('shelf-move'),
                  fullWidth: false,
                  label: _busy
                      ? 'Moving…'
                      : _bringing
                      ? 'Put ${picked.length} here'
                      : 'Move to…',
                  onPressed: _busy
                      ? null
                      : _bringing
                      ? () => _run(
                          () => widget.actions.move(
                            _kind,
                            picked,
                            ShelfTarget.on(_shelf!),
                          ),
                        )
                      : () => _moveTo(picked),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// "Shop, rack A3", said once for all that stands on the shelf.
class _RackLine extends StatelessWidget {
  const _RackLine({required this.shelf});

  final Shelf shelf;

  @override
  Widget build(BuildContext context) {
    final place = context.watch<SettingsProvider>().startPlace;
    final categories = context.watch<CategoryProvider>().categories;
    final category = categories.where((c) => c.id == shelf.id).firstOrNull;
    if (place.isEmpty || category == null) return const SizedBox.shrink();
    final rack = CategoryTree.now.rackOf(shelf.id, place);
    final maySay =
        context.watch<AuthProvider>().currentUser?.hasPermission(
          AppPermissions.manageCategories,
        ) ??
        false;
    if (!maySay) {
      return rack.isEmpty
          ? const SizedBox.shrink()
          : Text(
              placeAndRack(place, rack),
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const Key('shelf-rack'),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.only(right: 10),
          minimumSize: const Size(44, 44),
        ),
        onPressed: () => sayRackOfShelf(context, shelf: category, place: place),
        icon: const Icon(Icons.pin_drop_rounded, size: 18),
        label: Text(
          rack.isEmpty ? 'On which rack?' : placeAndRack(place, rack),
        ),
      ),
    );
  }
}

class _GoodRow extends StatelessWidget {
  const _GoodRow({
    super.key,
    required this.product,
    required this.picked,
    required this.where,
    required this.wide,
    required this.onPick,
    required this.onOpen,
    required this.dragging,
  });

  final ProductModel product;
  final bool picked;
  final String where;
  final bool wide;
  final VoidCallback? onPick;
  final VoidCallback onOpen;

  /// What goes along when this row is dragged. Null where nothing can be.
  final List<ProductModel>? dragging;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final toy = _Picture(product: p, picked: picked, onTap: onPick);
    final row = Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: picked ? AppTheme.primaryTint(context) : AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          onLongPress: dragging == null ? onPick : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 14, 2),
            child: Row(
              children: [
                toy,
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      if (where.trim().isNotEmpty)
                        Text(
                          where,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppTheme.textTer(context),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      p.isOutOfStock
                          ? 'None left'
                          : p.formatQuantity(p.quantity),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AppTheme.tabular,
                        color: p.stockLevel.color(context),
                      ),
                    ),
                    if (context.watch<SettingsProvider>().pricingEnabled &&
                        p.hasPrice)
                      Text(
                        Money.short(Money.symbolOf(context), p.sellingPrice),
                        style: TextStyle(
                          fontSize: 13,
                          fontFeatures: AppTheme.tabular,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final along = dragging;
    if (along == null) return row;
    // The mouse takes hold at once. A finger scrolls the list.
    return Draggable<List<ProductModel>>(
      data: along,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        type: MaterialType.transparency,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 260),
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          decoration: BoxDecoration(
            color: AppTheme.peacock,
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            // Over the wall, which has the same colour.
            border: Border.all(color: AppTheme.sceneQuiet, width: 2),
          ),
          child: SizedBox(
            height: 52,
            width: along.length == 1 ? 60 : 220,
            child: ToyRow(goods: along, tallest: 48),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: .4, child: row),
      child: row,
    );
  }
}

/// The toy of a product, big enough for a thumb. Picked, it has a tick on it.
class _Picture extends StatelessWidget {
  const _Picture({
    required this.product,
    required this.picked,
    required this.onTap,
  });

  final ProductModel product;
  final bool picked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final picture = Stack(
      alignment: Alignment.center,
      children: [
        AnimatedScale(
          scale: picked ? .82 : 1,
          duration: reduceMotion(context) ? Duration.zero : kPressDuration,
          child: ProductAvatar.of(product),
        ),
        if (picked)
          Positioned(
            right: 5,
            bottom: 5,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppTheme.primary(context),
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Icon(
                  Icons.check_rounded,
                  size: 18,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
            ),
          ),
      ],
    );
    return Semantics(
      container: true,
      button: onTap != null,
      checked: picked,
      label: 'Pick ${product.name}',
      onTap: onTap,
      excludeSemantics: true,
      child: InkResponse(
        key: Key('pick-${product.id}'),
        onTap: onTap,
        radius: 30,
        child: SizedBox.square(dimension: 60, child: picture),
      ),
    );
  }
}

/// Another name for a shelf. Gives back the name to use, which may be that of a
/// shelf there is: then the two are put together.
class _RenameSheet extends StatefulWidget {
  const _RenameSheet({required this.shelf, required this.wall});

  final Shelf shelf;
  final Shelves wall;

  @override
  State<_RenameSheet> createState() => _RenameSheetState();
}

class _RenameSheetState extends State<_RenameSheet> {
  late final _name = TextEditingController(text: widget.shelf.name)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.shelf.name.length,
    );
  Shelf? _twin;
  bool _same = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save({bool sure = false}) {
    final name = _name.text.trim();
    if (name.isEmpty || name == widget.shelf.name) {
      Navigator.pop(context);
      return;
    }
    final there = ShelfActions.twinOf(
      widget.wall,
      name,
      except: widget.shelf.id,
    );
    if (there != null && !sure) {
      setState(() {
        _twin = there;
        _same = sameLetters(there.name, name);
      });
      return;
    }
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SlideUpSheet(
      title: 'What do you call it?',
      subtitle: 'The new name stands on its products too, and in the reports.',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('shelf-new-name'),
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_twin != null) setState(() => _twin = null);
              },
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 16),
            if (_twin case final twin?) ...[
              Text(
                'You have ${twin.name} already, with '
                '${ShelfActions.goodsSaid(twin.goods.length)}. '
                'Put both together?',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
              const SizedBox(height: 14),
              ShimmerButton(
                label: 'Put together',
                onPressed: () => Navigator.pop(context, twin.name),
              ),
              if (!_same)
                TextButton(
                  onPressed: () => _save(sure: true),
                  child: Text('No, call it "${_name.text.trim()}"'),
                ),
            ] else
              ShimmerButton(label: 'Save', onPressed: _save),
          ],
        ),
      ),
    ),
  );
}
