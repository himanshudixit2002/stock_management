import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../models/category_model.dart';
import '../../models/product_model.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/change_book.dart';
import '../../services/shelf_book.dart';
import '../../services/shelves.dart';
import '../../services/size_kinds.dart';
import '../../utils/category_tree.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/new_names.dart';
import '../../utils/product_look.dart';
import '../../utils/racks.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_plan.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/shimmer_loading.dart';
import '../pos/widgets/pos_ui.dart';
import '../pos/widgets/toy_flight.dart';
import 'lost_goods_card.dart';
import 'new_shelf_sheet.dart';
import 'places_view.dart';
import 'shelf_actions.dart';
import 'shelf_board.dart';
import 'shelf_cards.dart';
import 'shelf_goods.dart';

/// What the page is opened on.
enum ShelvesView {
  categories('Categories'),
  companies('Companies'),
  places('Places');

  const ShelvesView(this.label);

  final String label;

  static ShelvesView named(Object? name) =>
      values.where((v) => v.name == name).firstOrNull ??
      (name == 'locations' ? places : categories);
}

/// The shop as it stands: every category and company is a shelf with the shop's
/// own goods on it, every place a house on the street.
///
/// Goods are picked and put on another shelf. That is all there is to learn:
/// putting all of them there joins two shelves, putting some on a new one parts
/// them, and an empty one is swept away. Everything can be put back.
class ShelvesScreen extends StatefulWidget {
  const ShelvesScreen({
    super.key,
    this.view = ShelvesView.categories,
    this.book,
  });

  final ShelvesView view;

  @visibleForTesting
  final ShelfBook? book;

  @override
  State<ShelvesScreen> createState() => _ShelvesScreenState();
}

class _ShelvesScreenState extends State<ShelvesScreen> {
  /// How wide the page is at most.
  static const double _width = PageWidths.list;

  late ShelvesView _view = widget.view;
  final _search = TextEditingController();
  final _box = GlobalKey();
  final _boards = <String, GlobalKey>{};

  /// What is picked stays picked when the page gets narrow or wide.
  final _goods = GlobalKey();

  /// The shelf that is open. Empty for the goods on none.
  String? _open;

  /// The first board, until somebody opens another one. On a big screen half of the
  /// page stood empty and said "Open a shelf".
  String? _offered;
  String? get _shown => _open ?? _offered;
  bool _bringing = false;
  bool _busy = false;

  /// Goods that arrived just now, and the shelf they are on.
  Set<String> _fresh = const {};
  String _freshOn = '';

  /// How many of them are still flying over.
  int _flying = 0;

  List<ProductChange> _changes = const [];
  bool _allChanges = false;

  // The wall is worked out once for the same lists.
  Shelves? _wall;
  (Object, Object, ShelfKind)? _of;
  SizeKinds? _kinds;
  Shelves? _kindsOf;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<ProductProvider>().loadAnalytics());
      // Another phone may have added a company since this one was opened.
      unawaited(context.read<SettingsProvider>().refreshIfOld());
      unawaited(_loadChanges());
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  ShelfActions _actions() => ShelfActions.of(context, book: widget.book);

  ShelfKind get _kind =>
      _view == ShelvesView.companies ? ShelfKind.company : ShelfKind.category;

  Shelves _wallOf(List<CategoryModel> categories, List<ProductModel> products) {
    final settings = context.watch<SettingsProvider>();
    final names = _kind == ShelfKind.category
        ? categories as Object
        : settings.companies.join('\n');
    final of = (names, products, _kind);
    if (_wall case final wall? when _of == of) return wall;
    final plan = shopPlan(context, listen: false);
    double sells(ProductModel p) => plan[p.id]?.perDay ?? 0;
    _of = of;
    return _wall = _kind == ShelfKind.category
        ? Shelves.byCategory(categories, products, sells: sells)
        : Shelves.byCompany(settings.companies, products, sells: sells);
  }

  /// Sizes that are kinds of goods, in a shop that was not asked yet.
  SizeKinds? _kindsIn(
    Shelves wall,
    SettingsProvider settings,
    ShelfActions actions,
  ) {
    if (_kind != ShelfKind.category ||
        settings.shelfAnswers.contains('sizes') ||
        !actions.mayMakeKinds) {
      return null;
    }
    if (_kindsOf != wall) {
      _kindsOf = wall;
      _kinds = SizeKinds.of(
        context.read<CategoryProvider>().categories,
        context.read<ProductProvider>().analyticsProducts,
      );
    }
    return _kinds;
  }

  Future<void> _loadChanges() async {
    if (!_actions().mayMove) return;
    try {
      final changes = await _actions().latest();
      if (mounted) setState(() => _changes = changes);
    } catch (_) {
      // Without internet there is no list. The shelves are here all the same.
    }
  }

  // --- Doing ---------------------------------------------------------------

  Future<void> _run(
    Future<ShelvesDone?> Function(ShelfActions actions) step, {
    Rect? from,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    final actions = _actions();
    final done = await step(actions);
    if (!mounted) return;
    setState(() => _busy = false);
    if (done == null) {
      showErrorSnackBar(context, actions.error ?? 'Could not save.');
      return;
    }
    _done(done, from: from);
  }

  /// Shows what was done: the goods go over to their new board, and a line says
  /// it, with a way back.
  void _done(ShelvesDone done, {Rect? from}) {
    if (!mounted) return;
    final sides = _twoSides(context);
    final closes = done.gone.contains(_open);
    final wallSeen = sides || _open == null || closes;
    setState(() {
      if (closes) _open = null;
      _wall = null;
      _fresh = {for (final p in done.goods) p.id};
      _freshOn = done.shelf;
      _flying = wallSeen && from != null && !reduceMotion(context)
          ? math.min(done.goods.length, 6)
          : 0;
    });
    if (wallSeen && done.shelf.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _goOver(done, from));
    }
    showShelvesDone(
      context,
      said: done.said,
      // On the wall they are seen arriving on the board itself.
      goods: wallSeen ? const [] : done.goods,
      onPutBack: done.id.isEmpty ? null : () => _putBack(done.id),
    );
    unawaited(_loadChanges());
  }

  Future<void> _goOver(ShelvesDone done, Rect? from) async {
    if (!mounted) return;
    await _showBoard(done.shelf, reduceMotion(context));
    if (!mounted || _flying == 0) return;
    final box =
        _boards[_onWall(done.shelf)?.id]?.currentContext?.findRenderObject()
            as RenderBox?;
    if (from == null || box == null || !box.attached) {
      setState(() => _flying = 0);
      return;
    }
    // Over the places that are kept free for them, the first ones on the board.
    final to = box.localToGlobal(Offset.zero) + const Offset(34, 0);
    for (final (i, product) in done.goods.take(_flying).indexed) {
      unawaited(
        Future<void>.delayed(Duration(milliseconds: 60 * i), () {
          if (mounted) _fly(product, from, to + Offset(44.0 * i, 0));
        }),
      );
    }
  }

  /// Brings a board into view. One that is far away is not there yet; since all
  /// are about as high, its place is known from any other.
  Future<void> _showBoard(String name, bool still) async {
    final names = [for (final shelf in _wall?.full ?? const <Shelf>[]) shelf];
    final id = _onWall(name)?.id;
    final wanted = names.indexWhere((s) => s.id == id);
    if (wanted < 0) return;
    final duration = still ? Duration.zero : const Duration(milliseconds: 260);
    if (_boards[id]?.currentContext case final at?) {
      return Scrollable.ensureVisible(
        at,
        alignment: .4,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
    }
    for (final (i, shelf) in names.indexed) {
      final near = _boards[shelf.id]?.currentContext;
      final box = near?.findRenderObject() as RenderBox?;
      if (near == null || box == null || !box.attached) continue;
      final list = Scrollable.of(near).position;
      final to = list.pixels + (wanted - i) * box.size.height;
      final end = to.clamp(list.minScrollExtent, list.maxScrollExtent);
      if (still) return list.jumpTo(end);
      return list.animateTo(
        end,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _fly(ProductModel product, Rect from, Offset to) {
    late final OverlayEntry flight;
    flight = OverlayEntry(
      builder: (_) => ToyFlight(
        toy: ProductLook.of(product).toy ?? 'box',
        from: from,
        to: to,
        onDone: () {
          flight.remove();
          if (mounted && _flying > 0) setState(() => _flying--);
        },
      ),
    );
    Overlay.of(context).insert(flight);
  }

  /// The board a shelf is seen on: a small one stands on its big one.
  Shelf? _onWall(String name) {
    final shelf = _wall?.all.where((s) => s.name == name).firstOrNull;
    return shelf == null ? null : _wall!.bigOf(shelf) ?? shelf;
  }

  Rect? _rectOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.attached
        ? null
        : Rect.fromCenter(
            center: box.localToGlobal(box.size.center(Offset.zero)),
            width: 60,
            height: 60,
          );
  }

  Future<void> _putBack(String id) => _run((actions) => actions.putBack(id));

  Future<void> _putIdea(ShelfIdea idea, [List<ProductModel>? goods]) {
    final from = _rectOf(_box);
    return _run(
      (actions) => actions.move(
        _kind,
        goods ?? idea.goods,
        idea.shelf == null
            ? ShelfTarget.fresh(idea.name)
            : ShelfTarget.on(idea.shelf!),
      ),
      from: from,
    );
  }

  Future<void> _lookAt(ShelfIdea idea) async {
    final goods = await lookFirst(context, idea);
    if (goods != null && mounted) await _putIdea(idea, goods);
  }

  Future<void> _newShelf(Shelves wall) async {
    final name = await askNewShelf(context, wall);
    if (name == null || !mounted || _busy) return;
    final there = wall.all.where((s) => s.name == name).firstOrNull;
    if (there != null) {
      setState(() => _open = there.id);
      return;
    }
    setState(() => _busy = true);
    final actions = _actions();
    final done = await actions.make(_kind, name);
    if (!mounted) return;
    setState(() => _busy = false);
    if (done == null) {
      showErrorSnackBar(context, actions.error ?? 'Could not save.');
      return;
    }
    unawaited(_loadChanges());
    // It opens with what could stand on it, ready to be put there. The list of
    // shelves hears of it a moment later than this does.
    for (var i = 0; i < 20 && mounted; i++) {
      final made = _wall?.all.where((s) => s.name == name).firstOrNull;
      if (made != null) {
        setState(() {
          _open = made.id;
          _bringing = _wall!.fitting(made).isNotEmpty;
        });
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }

  /// From a small shelf back to its big one, from that to the wall.
  void _close() => setState(() {
    final inside = _wall?[_open ?? '']?.inside ?? '';
    _open = inside.isEmpty ? null : inside;
    _bringing = false;
  });

  // --- Drawing -------------------------------------------------------------

  static bool _twoSides(BuildContext context) =>
      Desk.of(context) && MediaQuery.sizeOf(context).width >= 1000;

  @override
  Widget build(BuildContext context) {
    final products = context.watch<ProductProvider>();
    final categories = context.watch<CategoryProvider>();
    final settings = context.watch<SettingsProvider>();
    final sides = _twoSides(context);
    final places = _view == ShelvesView.places;
    final wall = _wallOf(categories.categories, products.analyticsProducts);
    final loading =
        (products.isLoadingAnalytics || products.isLoading) &&
        products.analyticsProducts.isEmpty;
    _offered = sides && !places ? wall.full.firstOrNull?.id : null;
    final shown = _shown;
    final open = shown == null || shown.isEmpty ? null : wall[shown];
    final showsOne = !places && shown != null && (open != null || shown == '');
    final actions = _actions();
    final mayMake = !places && actions.mayMake(_kind);
    final alone = showsOne && !sides;

    Widget goods() => ShelfGoods(
      key: _goods,
      wall: wall,
      shelf: open,
      actions: actions,
      bringing: _bringing,
      wide: sides,
      onDone: _done,
      onOpenShelf: (id) => setState(() {
        _open = id;
        _bringing = false;
      }),
    );
    final big = open == null ? null : wall.bigOf(open);

    return PopScope(
      canPop: !alone,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _close();
      },
      child: PageScaffold(
        maxWidth: _width,
        appBar: AppBar(
          leading: alone ? BackButton(onPressed: _close) : null,
          title: alone
              ? AppBarTitleRow(
                  icon: Icons.shelves,
                  color: AppTheme.primary(context),
                  title: open?.name ?? 'On no shelf',
                )
              : AppBarTitleRow(
                  icon: Icons.shelves,
                  color: AppTheme.primary(context),
                  title: 'Your shelves',
                ),
          actions: [
            if (places && mayAddPlace(context))
              TextButton.icon(
                key: const Key('new-place-button'),
                onPressed: () => askNewPlace(context),
                icon: const Icon(Icons.add_rounded),
                label: const Text('New place'),
              ),
            if (mayMake && !alone && !loading)
              TextButton.icon(
                key: const Key('new-shelf-button'),
                onPressed: _busy ? null : () => _newShelf(wall),
                icon: const Icon(Icons.add_rounded),
                label: const Text('New shelf'),
              ),
          ],
        ),
        // On a big screen in line with the head, which ends there too.
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _width),
              child: loading
                  ? const ShimmerLoading(layout: ShimmerLayout.listTile)
                  : places
                  ? PlacesView(top: _views(0))
                  : sides
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 476,
                          child: _wallList(wall, settings, categories, sides),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: showsOne
                              ? _OpenBeside(
                                  name: open?.name ?? 'On no shelf',
                                  back: big?.name,
                                  onBack: _close,
                                  child: goods(),
                                )
                              : const EmptyStateWidget(
                                  icon: Icons.touch_app_rounded,
                                  title: 'Open a shelf',
                                  subtitle:
                                      'Its products are shown here. Pick some and '
                                      'move them, or pull them over with the mouse.',
                                ),
                        ),
                      ],
                    )
                  // The wall stays behind an open shelf, where it was, so that
                  // one is back at the same board.
                  : Stack(
                      children: [
                        Offstage(
                          offstage: showsOne,
                          child: TickerMode(
                            enabled: !showsOne,
                            child: _wallList(wall, settings, categories, sides),
                          ),
                        ),
                        if (showsOne)
                          _SlidesIn(
                            key: ValueKey('open-$_open'),
                            child: goods(),
                          ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  /// Categories, Companies, Places.
  Widget _views(double left) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: EdgeInsets.fromLTRB(left, 10, left, 10),
    child: Row(
      spacing: 8,
      children: [
        for (final view in ShelvesView.values)
          PosChoice(
            key: Key('view-${view.name}'),
            label: view.label,
            selected: view == _view,
            onTap: () => setState(() {
              _view = view;
              _open = null;
              _bringing = false;
              _wall = null;
              _search.clear();
            }),
          ),
      ],
    ),
  );

  Widget _wallList(
    Shelves wall,
    SettingsProvider settings,
    CategoryProvider categories,
    bool sides,
  ) {
    final actions = _actions();
    final words = _search.text.trim().toLowerCase();
    final shown = [
      for (final shelf in words.isEmpty ? wall.full : wall.all)
        if (words.isEmpty || shelf.name.toLowerCase().contains(words)) shelf,
    ];
    final failed = _kind == ShelfKind.category && categories.categories.isEmpty
        ? categories.errorMessage
        : null;
    final mayClear = actions.mayClear(_kind);
    final twins = mayClear
        ? wall.twins
              .where(
                (pair) => !settings.shelfAnswers.contains(
                  SettingsProvider.apart(pair.$1.name, pair.$2.name),
                ),
              )
              .firstOrNull
        : null;
    final changes = _allChanges ? _changes : _changes.take(4).toList();
    final left = Responsive.horizontalPadding(context);
    final right = sides ? 12.0 : left;
    Widget box(Widget child) => SliverToBoxAdapter(child: child);
    Widget padded(Widget child) => box(
      Padding(padding: EdgeInsets.fromLTRB(left, 0, right, 12), child: child),
    );

    return CustomScrollView(
      key: PageStorageKey('wall-${_view.name}'),
      slivers: [
        box(_views(left)),
        if (failed != null)
          padded(
            ProviderErrorBanner(
              message: failed,
              onRetry: () =>
                  categories.initialize(companyId: settings.companyId),
            ),
          )
        else if (wall.all.isEmpty && wall.loose.isEmpty)
          box(
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: EmptyStateWidget(
                icon: Icons.shelves,
                title: 'No shelves yet',
                subtitle: _kind == ShelfKind.category
                    ? 'Put things of one kind together, like biscuits or soap. '
                          'They are easier to find then.'
                    : 'Write who makes a product, like Tata or Parle. Then all '
                          'of theirs stand together here.',
                buttonText: actions.mayMake(_kind) ? 'New shelf' : null,
                onButtonPressed: () => _newShelf(wall),
              ),
            ),
          ),
        if (wall.all.length > 8)
          padded(
            TextField(
              key: const Key('wall-search'),
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Find a shelf',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: words.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () => setState(_search.clear),
                      ),
              ),
            ),
          ),
        if (words.isEmpty) ...[
          box(LostGoodsCard(padding: EdgeInsets.fromLTRB(left, 0, right, 12))),
          if (actions.mayMove && LooseBox.shows(wall))
            padded(
              KeyedSubtree(
                key: _box,
                child: LooseBox(
                  wall: wall,
                  busy: _busy,
                  onPut: _putIdea,
                  onLook: _lookAt,
                  onOpen: () => setState(() => _open = ''),
                ),
              ),
            ),
          if (twins case (final stays, final goes))
            padded(
              TwinsCard(
                kind: _kind,
                stays: stays,
                goes: goes,
                busy: _busy,
                onJoin: () => _run((a) => a.join(_kind, goes, stays)),
                onApart: () => settings.answerShelves(
                  SettingsProvider.apart(stays.name, goes.name),
                ),
              ),
            ),
          if (_kindsIn(wall, settings, actions) case final kinds?)
            padded(
              KindsCard(
                kinds: kinds,
                busy: _busy,
                onKinds: () => _run((a) => a.sizesToShelves(kinds)),
                onSizes: () => settings.answerShelves('sizes'),
              ),
            ),
        ],
        if (shown.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(left, 0, right, 12),
            sliver: SliverList.builder(
              itemCount: shown.length,
              itemBuilder: (context, i) => ClipRRect(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(i == 0 ? AppTheme.radiusLG : 0),
                  bottom: Radius.circular(
                    i == shown.length - 1 ? AppTheme.radiusLG : 0,
                  ),
                ),
                child: _board(shown[i], sides),
              ),
            ),
          )
        else if (words.isNotEmpty)
          box(
            EmptyStateWidget(
              icon: Icons.search_off_rounded,

              title: 'Nothing found',
              subtitle: 'No shelf has "${_search.text.trim()}" in its name.',
            ),
          ),
        if (words.isEmpty) ...[
          if (wall.empty.isNotEmpty)
            padded(
              EmptyShelvesCard(
                empty: wall.empty,
                busy: _busy,
                onOpen: (shelf) => setState(() => _open = shelf.id),
                onSweep: mayClear
                    ? () => _run((a) => a.sweep(_kind, wall.empty))
                    : null,
              ),
            ),
          if (changes.isNotEmpty)
            padded(
              LastChanges(
                changes: changes,
                busy: _busy,
                onPutBack: actions.mayMove ? (c) => _putBack(c.id) : null,
                onMore: _changes.length > changes.length
                    ? () => setState(() => _allChanges = true)
                    : null,
              ),
            ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 78)),
      ],
    );
  }

  /// Only a number fits on the edge of a board, not "Behind the counter".
  String _rackOf(Shelf shelf) {
    final rack = CategoryTree.now.rackOf(
      shelf.id,
      context.read<SettingsProvider>().startPlace,
    );
    return isRackCode(rack) ? rack : '';
  }

  Widget _board(Shelf shelf, bool sides) {
    void open() => setState(() {
      _open = shelf.id;
      _bringing = false;
    });
    final key = _boards[shelf.id] ??= GlobalKey();
    ShelfBoard board({bool waiting = false}) => ShelfBoard(
      shelf: shelf,
      kind: _kind,
      chosen:
          sides &&
          (_shown == shelf.id || _wall?[_shown ?? '']?.inside == shelf.id),
      on: _wall?.bigOf(shelf)?.name ?? '',
      waiting: waiting,
      fresh: _onWall(_freshOn)?.id == shelf.id ? _fresh : const {},
      stillInTheAir: _flying > 0,
      rack: _kind == ShelfKind.category ? _rackOf(shelf) : '',
      onTap: open,
    );
    if (!sides) return KeyedSubtree(key: key, child: board());
    return DragTarget<List<ProductModel>>(
      key: key,
      onWillAcceptWithDetails: (_) => !_busy && _shown != shelf.id,
      onAcceptWithDetails: (held) => unawaited(
        _run(
          (a) => a.move(_kind, held.data, ShelfTarget.on(shelf)),
          from: Rect.fromCenter(center: held.offset, width: 60, height: 60),
        ),
      ),
      builder: (context, over, _) => board(waiting: over.isNotEmpty),
    );
  }
}

/// The open shelf coming in from the side, as a page does.
class _SlidesIn extends StatelessWidget {
  const _SlidesIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: reduceMotion(context) ? 1 : 0, end: 1),
    duration: kSlideTransitionDuration,
    curve: Curves.easeOutCubic,
    builder: (context, t, child) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(28 * (1 - t), 0), child: child),
    ),
    child: child,
  );
}

/// The open shelf beside the wall, on a computer.
class _OpenBeside extends StatelessWidget {
  const _OpenBeside({
    required this.name,
    required this.back,
    required this.onBack,
    required this.child,
  });

  final String name;

  /// The big shelf this small one is on. Null for a big one.
  final String? back;
  final VoidCallback onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    // In line with the buttons of the head.
    padding: EdgeInsets.fromLTRB(
      0,
      8,
      Responsive.horizontalPadding(context),
      16,
    ),
    child: Material(
      color: AppTheme.surface(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(back == null ? 20 : 8, 16, 12, 0),
            child: Row(
              children: [
                if (back case final back?)
                  IconButton(
                    tooltip: 'Back to $back',
                    onPressed: onBack,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                Expanded(
                  child: Text(
                    name,
                    style: AppTheme.display(
                      20,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    ),
  );
}
