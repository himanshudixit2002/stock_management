import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/rack_service.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/product_search.dart';
import '../../utils/racks.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_plan.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/brand/toys.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/shimmer_loading.dart';
import 'rack_map.dart';
import 'rack_sheet.dart';

/// "Where is it?" One field, and one big answer: the place, and the rack.
///
/// For the helper of the first week, who would call the owner. And for putting
/// things away: say which rack one stands at, then every packet that is scanned
/// or tapped belongs there.
class WhereIsItScreen extends StatefulWidget {
  const WhereIsItScreen({super.key, this.racks});

  @visibleForTesting
  final RackService? racks;

  @override
  State<WhereIsItScreen> createState() => _WhereIsItScreenState();
}

class _WhereIsItScreenState extends State<WhereIsItScreen> {
  final _said = TextEditingController();
  final _focus = FocusNode();

  /// The one that was looked for, by id.
  String? _found;

  /// The rack somebody stands at while putting things away.
  String? _at;

  /// What was put there just now, the last one first, with the rack before.
  final _put = <(ProductModel, String)>[];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(context.read<ProductProvider>().loadAnalytics());
    });
  }

  @override
  void dispose() {
    _said.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<ProductModel> get _products =>
      context.read<ProductProvider>().analyticsProducts;
  String get _place => context.read<SettingsProvider>().startPlace;

  void _typed() => setState(() => _found = null);

  static List<ProductModel> _matching(List<ProductModel> all, String words) =>
      rankedProductsByBarcodeOrName(all, words, limit: 12);

  /// What goes out most is asked for most.
  List<ProductModel> _often(List<ProductModel> products) {
    final plan = shopPlan(context, listen: false);
    double speed(ProductModel p) => plan[p.id]?.perDay ?? 0;
    return ([
      for (final p in products)
        if (speed(p) > 0) p,
    ]..sort((a, b) => speed(b).compareTo(speed(a)))).take(8).toList();
  }

  /// Looked up again: a scanner on a cable types a code and Enter at once,
  /// before the list below was drawn.
  void _submitted(String said) {
    final first = said.trim().isEmpty
        ? null
        : _matching(_products, said.trim()).firstOrNull;
    if (first != null) _choose(first);
  }

  Future<void> _scan() async {
    final code = await context.pushAppRoute<String?>(
      AppRoutes.barcodeScanner,
      extra: const BarcodeScannerArgs(captureOnly: true),
    );
    if (!mounted || code == null || code.isEmpty) return;
    final product = _products
        .where((p) => productMatchesBarcodeScan(p, code))
        .firstOrNull;
    if (product == null) {
      showInfoSnackBar(context, 'No product has this code.');
      return;
    }
    _choose(product);
  }

  void _choose(ProductModel product) {
    HapticFeedback.selectionClick();
    if (_at != null) {
      unawaited(_putHere(product));
      return;
    }
    _focus.unfocus();
    setState(() {
      _found = product.id;
      _said.text = product.name;
    });
  }

  Future<void> _startPutting() async {
    final said = await askRack(
      context,
      place: _place,
      title: 'Where do you stand?',
    );
    if (said == null || said.rack.isEmpty || !mounted) return;
    setState(() {
      _at = said.rack;
      _put.clear();
      _said.clear();
      _found = null;
    });
    _focus.requestFocus();
  }

  Future<void> _putHere(ProductModel product) async {
    final rack = _at!;
    final was = product.rackAt(_place);
    setState(() => _said.clear());
    _focus.requestFocus();
    if (was == rack && _put.every((e) => e.$1.id != product.id)) {
      // It stands there already. Said once more, so nobody wonders.
      setState(() => _put.insert(0, (product, was)));
      return;
    }
    final ok = await putOnRack(
      context,
      product: product,
      place: _place,
      rack: rack,
      service: widget.racks,
    );
    if (!mounted) return;
    if (!ok) {
      showErrorSnackBar(context, 'Could not save. Try again.');
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _put
        ..removeWhere((e) => e.$1.id == product.id)
        ..insert(0, (product, was));
    });
  }

  Future<void> _takeBack((ProductModel, String) entry) async {
    if (_busy) return;
    setState(() => _busy = true);
    final (product, was) = entry;
    final now = _products.where((p) => p.id == product.id).firstOrNull;
    final ok = await putOnRack(
      context,
      product: now ?? product,
      place: _place,
      rack: was,
      service: widget.racks,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _put.remove(entry);
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final provider = context.watch<ProductProvider>();
    // The racks of the shelves come with these.
    final categories = context.watch<CategoryProvider>().categories;
    final products = provider.analyticsProducts;
    final user = context.watch<AuthProvider>().currentUser;
    final mayPut = mayPutOnRack(user) && settings.locations.isNotEmpty;
    final place = settings.startPlace;
    final words = _said.text.trim();
    final found = _found == null
        ? null
        : products.where((p) => p.id == _found).firstOrNull;
    final hits = words.isEmpty || found != null
        ? const <ProductModel>[]
        : _matching(products, words);
    final side = Responsive.horizontalPadding(context);
    final loading =
        products.isEmpty && (provider.isLoading || provider.isLoadingAnalytics);

    return PopScope(
      canPop: _at == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => _at = null);
      },
      child: PageScaffold(
        maxWidth: 760,
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.pin_drop_rounded,
            color: AppTheme.primary(context),
            title: 'Where is it?',
          ),
        ),
        body: SafeArea(
          child: loading
              ? const ShimmerLoading(layout: ShimmerLayout.listTile)
              : products.isEmpty
              ? const EmptyStateWidget(
                  icon: Icons.inventory_2_rounded,
                  title: 'No products yet',
                  subtitle: 'When there are some, they are found here.',
                )
              : ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(0, 10, 0, 28),
                  children: [
                    if (_at case final rack?)
                      Padding(
                        padding: EdgeInsets.fromLTRB(side, 0, side, 12),
                        child: _Standing(
                          place: place,
                          rack: rack,
                          count: _put.length,
                          onDone: () => setState(() => _at = null),
                        ),
                      ),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: side),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const Key('where-field'),
                              controller: _said,
                              focusNode: _focus,
                              autofocus: Desk.of(context),
                              textInputAction: TextInputAction.search,
                              onChanged: (_) => _typed(),
                              onSubmitted: _submitted,
                              decoration: InputDecoration(
                                hintText: _at == null
                                    ? 'What are you looking for?'
                                    : 'What stands here?',
                                prefixIcon: const Icon(Icons.search_rounded),
                                suffixIcon: words.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'Clear',
                                        icon: const Icon(Icons.clear_rounded),
                                        onPressed: () {
                                          _said.clear();
                                          _typed();
                                          _focus.requestFocus();
                                        },
                                      ),
                              ),
                            ),
                          ),
                          if (settings.barcodeEnabled) ...[
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              key: const Key('where-scan'),
                              tooltip: 'Scan the packet',
                              constraints: const BoxConstraints(
                                minWidth: 52,
                                minHeight: 52,
                              ),
                              onPressed: _scan,
                              icon: const Icon(Icons.qr_code_scanner_rounded),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (found != null)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: side),
                        child: _Answer(
                          product: found,
                          place: place,
                          onElsewhere: mayPut
                              ? () => sayRackOfProduct(
                                  context,
                                  product: found,
                                  place: _lies(found, place) ?? place,
                                  service: widget.racks,
                                )
                              : null,
                        ),
                      )
                    else if (hits.isNotEmpty)
                      for (final p in hits)
                        _Hit(
                          product: p,
                          place: place,
                          side: side,
                          onTap: () => _choose(p),
                        )
                    else if (words.isNotEmpty)
                      EmptyStateWidget(
                        icon: Icons.search_off_rounded,

                        title: 'Nothing found',
                        subtitle: 'No product has "$words" in its name.',
                      )
                    else if (_at != null)
                      for (final entry in _put)
                        _PutRow(
                          product: entry.$1,
                          side: side,
                          onTakeBack: _busy ? null : () => _takeBack(entry),
                        )
                    else ...[
                      _Racks(
                        place: place,
                        on: racksIn(place, categories, products),
                        side: side,
                        onPut: mayPut ? _startPutting : null,
                      ),
                      _Often(
                        products: _often(products),
                        side: side,
                        onTap: _choose,
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

/// Where [product] is to be fetched: here when there is any, else where most of
/// it lies.
String? _lies(ProductModel product, String here) {
  final shelves = product.shelves;
  if ((shelves[here] ?? 0) > 0) return here;
  return shelves.isEmpty
      ? null
      : shelves.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}

/// Toy, name, and in big letters where to go.
class _Answer extends StatelessWidget {
  const _Answer({
    required this.product,
    required this.place,
    required this.onElsewhere,
  });

  final ProductModel product;
  final String place;

  /// Null for somebody who may not say another one.
  final VoidCallback? onElsewhere;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final at = _lies(p, place);
    final rack = at == null ? p.rackAt(place) : p.rackAt(at);
    final look = ProductLook.of(p);
    final others = [
      for (final MapEntry(key: other, value: n) in p.shelves.entries)
        if (other != at)
          '${p.formatQuantity(n)} in ${placeAndRack(other, p.rackAt(other))}',
    ];
    final quiet = TextStyle(
      fontSize: 15,
      height: 1.4,
      color: AppTheme.sceneQuiet,
    );
    return Semantics(
      container: true,
      liveRegion: true,
      child: Material(
        color: AppTheme.peacock,
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 20),
            SizedBox(
              height: 96,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: look.toy == null
                    ? LetterBlock(look.letter, size: 72, paint: AppTheme.sky)
                    : ToyView(
                        look.toy!,
                        height:
                            toys[look.toy!]!.width / toys[look.toy!]!.height >
                                1.6
                            ? 60
                            : 92,
                      ),
              ),
            ),
            Container(height: 7, color: AppTheme.peacockLit),
            ColoredBox(
              color: AppTheme.peacockDeep,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                child: Column(
                  children: [
                    Text(
                      p.name,
                      textAlign: TextAlign.center,
                      style: quiet.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      at != null
                          ? placeAndRack(at, rack)
                          : p.onTheRoad > 0
                          ? 'It is on the way'
                          : 'None left',
                      key: const Key('where-answer'),
                      textAlign: TextAlign.center,
                      style: AppTheme.display(28, color: Colors.white),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      [
                        if (at != null)
                          '${p.formatQuantity(p.shelves[at] ?? 0)} there'
                        else if (rack.isNotEmpty)
                          'It stands in ${placeAndRack(place, rack)} when there '
                              'is some',
                        ...others,
                      ].join('\n'),
                      textAlign: TextAlign.center,
                      style: quiet,
                    ),
                    if (onElsewhere != null) ...[
                      const SizedBox(height: 14),
                      OutlinedButton(
                        key: const Key('not-here'),
                        onPressed: onElsewhere,
                        child: Text(
                          rack.isEmpty ? 'Say on which rack' : 'Not here?',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Hit extends StatelessWidget {
  const _Hit({
    required this.product,
    required this.place,
    required this.side,
    required this.onTap,
  });

  final ProductModel product;
  final String place;
  final double side;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final at = _lies(product, place);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: side, vertical: 7),
        child: Row(
          children: [
            ProductAvatar.of(product),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    at == null
                        ? product.onTheRoad > 0
                              ? 'On the way'
                              : 'None left'
                        : placeAndRack(at, product.rackAt(at)),
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppTheme.textSec(context),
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

/// "You stand at Shop, rack A3."
class _Standing extends StatelessWidget {
  const _Standing({
    required this.place,
    required this.rack,
    required this.count,
    required this.onDone,
  });

  final String place;
  final String rack;
  final int count;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.peacock,
    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'You stand at ${placeAndRack(place, rack)}',
                  style: const TextStyle(
                    fontSize: 15.5,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Text(
                  count == 0
                      ? 'Scan or tap what stands here'
                      : count == 1
                      ? '1 product stands here now'
                      : '$count products stand here now',
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    color: AppTheme.sceneQuiet,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ShimmerButton(
            key: const Key('where-done'),
            fullWidth: false,
            label: 'Done',
            onPressed: onDone,
          ),
        ],
      ),
    ),
  );
}

class _PutRow extends StatelessWidget {
  const _PutRow({
    required this.product,
    required this.side,
    required this.onTakeBack,
  });

  final ProductModel product;
  final double side;
  final VoidCallback? onTakeBack;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(side, 5, side - 8, 5),
    child: Row(
      children: [
        ProductAvatar.of(product, size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            product.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Not here',
          onPressed: onTakeBack,
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    ),
  );
}

/// The things people ask for most, one tap away.
class _Often extends StatelessWidget {
  const _Often({
    required this.products,
    required this.side,
    required this.onTap,
  });

  final List<ProductModel> products;
  final double side;
  final ValueChanged<ProductModel> onTap;

  @override
  Widget build(BuildContext context) {
    if (products.isEmpty) return const SizedBox.shrink();
    final letters = MediaQuery.textScalerOf(context).scale(1);
    return Padding(
      padding: EdgeInsets.fromLTRB(side, 26, side, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Asked for most', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, box) {
              final across = (box.maxWidth ~/ (82 * letters)).clamp(2, 8);
              final width = (box.maxWidth - 8 * (across - 1)) / across;
              return Wrap(
                spacing: 8,
                runSpacing: 10,
                children: [
                  for (final p in products.take(
                    products.length ~/ across > 0
                        ? products.length ~/ across * across
                        : products.length,
                  ))
                    SizedBox(
                      width: width,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                        onTap: () => onTap(p),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            children: [
                              ProductAvatar.of(p, size: 56),
                              const SizedBox(height: 6),
                              Text(
                                p.name,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.2,
                                  color: AppTheme.textPri(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// The racks of this place, to look around before anything is typed.
class _Racks extends StatelessWidget {
  const _Racks({
    required this.place,
    required this.on,
    required this.side,
    required this.onPut,
  });

  final String place;
  final Map<String, List<String>> on;
  final double side;
  final VoidCallback? onPut;

  @override
  Widget build(BuildContext context) {
    final letters = RackMap.used(on.keys);
    final inWords = [
      for (final rack in on.keys)
        if (!isRackCode(rack)) rack,
    ]..sort();
    final line = TextStyle(
      fontSize: 14.5,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (letters.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(side, 6, side, 4),
            child: Text(
              'The racks in $place',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          RackMap(
            letters: letters,
            on: on,
            onTap: (rack) => showInfoSnackBar(
              context,
              on[rack] == null
                  ? 'Nothing is written down for $rack.'
                  : '$rack: ${on[rack]!.take(6).join(', ')}',
            ),
          ),
        ],
        for (final words in inWords)
          Padding(
            padding: EdgeInsets.fromLTRB(side, 10, side, 0),
            child: Text(
              '$words: ${on[words]!.take(6).join(', ')}',
              style: line,
            ),
          ),
        if (on.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: side, vertical: 8),
            child: Text(
              'Write what you look for, or scan it. You see the place, and the '
              'rack when somebody said it.',
              style: line,
            ),
          ),
        if (onPut != null)
          Padding(
            padding: EdgeInsets.fromLTRB(side, 18, side, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('put-on-rack'),
                onPressed: onPut,
                icon: const Icon(Icons.shelves),
                label: const Text('Say what stands on a rack'),
              ),
            ),
          ),
      ],
    );
  }
}
