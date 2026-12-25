import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../models/category_model.dart';
import '../../models/product_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/warehouse_zone_provider.dart';
import '../../services/rack_service.dart';
import '../../utils/category_tree.dart';
import '../../utils/dialogs.dart';
import '../../utils/racks.dart';
import '../../widgets/animations.dart';
import '../../widgets/show_sheet.dart';
import '../pos/widgets/pos_ui.dart';
import 'rack_map.dart';

/// Whoever puts goods away may say where a product stands. The database asks for
/// the same rights (`products` in firestore.rules).
bool mayPutOnRack(UserModel? user) =>
    user?.hasAnyPermission(const [
      AppPermissions.editProducts,
      AppPermissions.bulkEdit,
      AppPermissions.stockIn,
      AppPermissions.bulkStockIn,
      AppPermissions.stockOut,
      AppPermissions.transfer,
      AppPermissions.adjustStock,
      AppPermissions.damage,
      AppPermissions.holdStock,
      AppPermissions.releaseStock,
      AppPermissions.receivePurchaseOrders,
      AppPermissions.processReturns,
    ]) ??
    false;

/// What stands on which rack of [place], by the names of the shelves, then of
/// the products that stand by themselves.
Map<String, List<String>> racksIn(
  String place,
  Iterable<CategoryModel> categories,
  Iterable<ProductModel> products,
) {
  final on = <String, List<String>>{};
  for (final c in categories) {
    if (c.racks[place] case final rack?) (on[rack] ??= []).add(c.name);
  }
  for (final p in products) {
    if (p.racks[place] case final rack?) (on[rack] ??= []).add(p.name);
  }
  return on;
}

/// What was answered: the rack, and whether it holds for the whole shelf.
typedef RackSaid = ({String rack, bool wholeShelf});

/// Asks on which rack of [place] something stands. An empty rack is "nowhere
/// special"; null, it was closed.
Future<RackSaid?> askRack(
  BuildContext context, {
  required String place,
  required String title,
  String now = '',
  String shelf = '',
  bool wholeShelf = false,
}) => showSheet<RackSaid>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => RackSheet(
    place: place,
    title: title,
    now: now,
    shelf: shelf,
    wholeShelf: wholeShelf,
  ),
);

/// Asks for the rack of a whole shelf, writes it down and says so.
Future<void> sayRackOfShelf(
  BuildContext context, {
  required CategoryModel shelf,
  required String place,
  RackService? service,
}) async {
  final now = CategoryTree.now.rackOf(shelf.id, place);
  final said = await askRack(
    context,
    place: place,
    title: 'Where does ${shelf.name} stand?',
    now: now,
  );
  if (said == null || said.rack == now || !context.mounted) return;
  await _keep(
    context,
    service: service,
    place: place,
    name: shelf.name,
    category: shelf,
    rack: said.rack,
    was: shelf.racks[place] ?? '',
  );
}

/// The same for a product. Said for the first one of a shelf, it can hold for
/// all that stands there.
Future<void> sayRackOfProduct(
  BuildContext context, {
  required ProductModel product,
  required String place,
  RackService? service,
}) async {
  final tree = CategoryTree.now;
  final categories = context.read<CategoryProvider>().categories;
  final shelf = categories.where((c) => c.id == product.categoryId).firstOrNull;
  final user = context.read<AuthProvider>().currentUser;
  final mayShelf =
      shelf != null &&
      (user?.hasPermission(AppPermissions.manageCategories) ?? false);
  final ofShelf = shelf == null ? '' : tree.rackOf(shelf.id, place);
  final now = product.rackAt(place);
  final said = await askRack(
    context,
    place: place,
    title: 'Where does it stand?',
    now: now,
    shelf: mayShelf ? shelf.name : '',
    wholeShelf: mayShelf && ofShelf.isEmpty,
  );
  if (said == null || !context.mounted) return;
  if (said.rack == now && !said.wholeShelf) return;
  if (said.wholeShelf && shelf != null) {
    return _keep(
      context,
      service: service,
      place: place,
      name: 'All of ${shelf.name}',
      category: shelf,
      rack: said.rack,
      was: shelf.racks[place] ?? '',
    );
  }
  await _keep(
    context,
    service: service,
    place: place,
    name: product.name,
    product: product,
    // With its shelf again: then it needs no note of its own.
    rack: said.rack == ofShelf ? '' : said.rack,
    shown: said.rack,
    was: product.racks[place] ?? '',
  );
}

/// Puts [product] on [rack] without asking, for somebody who stands before it.
Future<bool> putOnRack(
  BuildContext context, {
  required ProductModel product,
  required String place,
  required String rack,
  RackService? service,
}) async {
  final settings = context.read<SettingsProvider>();
  final products = context.read<ProductProvider>();
  final by = context.read<AuthProvider>().currentUser?.uid ?? '';
  final ofShelf = CategoryTree.now.rackOf(product.categoryId, place);
  final own = rack == ofShelf ? '' : rack;
  final ok = await (service ?? RackService(companyId: settings.companyId))
      .ofProduct(product.id, place, own, by);
  if (ok) products.applyFields({product.id: _racks(product, place, own)});
  return ok;
}

Map<String, Object?> _racks(ProductModel product, String place, String rack) =>
    {
      'racks': {
        for (final MapEntry(:key, :value) in product.racks.entries)
          if (key != place) key: value,
        if (rack.isNotEmpty) place: rack,
      },
    };

Future<void> _keep(
  BuildContext context, {
  required String place,
  required String name,
  required String rack,
  required String was,
  String? shown,
  CategoryModel? category,
  ProductModel? product,
  RackService? service,
}) async {
  final settings = context.read<SettingsProvider>();
  final products = context.read<ProductProvider>();
  final by = context.read<AuthProvider>().currentUser?.uid ?? '';
  final racks = service ?? RackService(companyId: settings.companyId);
  Future<bool> write(String rack) async {
    final bool ok;
    if (category != null) {
      ok = await racks.ofCategory(category.id, place, rack, by);
    } else {
      ok = await racks.ofProduct(product!.id, place, rack, by);
      if (ok) products.applyFields({product.id: _racks(product, place, rack)});
    }
    return ok;
  }

  final messenger = ScaffoldMessenger.of(context);
  final ok = await write(rack);
  if (!context.mounted) return;
  if (!ok) {
    showErrorSnackBar(context, 'Could not save. Try again.');
    return;
  }
  HapticFeedback.mediumImpact();
  final now = shown ?? rack;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(
          now.isEmpty
              ? '$name has no rack in $place now.'
              : '$name: ${placeAndRack(place, now)}.',
        ),
        action: SnackBarAction(
          label: 'Put back',
          onPressed: () => unawaited(write(was)),
        ),
      ),
    );
}

class RackSheet extends StatefulWidget {
  const RackSheet({
    super.key,
    required this.place,
    required this.title,
    this.now = '',
    this.shelf = '',
    this.wholeShelf = false,
  });

  final String place;
  final String title;
  final String now;

  /// The name of its shelf, when the answer may hold for all of that.
  final String shelf;
  final bool wholeShelf;

  @override
  State<RackSheet> createState() => _RackSheetState();
}

class _RackSheetState extends State<RackSheet> {
  late final _words = TextEditingController(
    text: isRackCode(widget.now) ? '' : widget.now,
  );
  late bool _whole = widget.wholeShelf;

  @override
  void initState() {
    super.initState();
    // Whoever named zones once has their names here.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<WarehouseZoneProvider?>()?.open(
        context.read<SettingsProvider>().companyId,
      );
    });
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _say(String rack) {
    HapticFeedback.selectionClick();
    Navigator.pop(context, (rack: rack, wholeShelf: _whole));
  }

  @override
  Widget build(BuildContext context) {
    final categories = context.watch<CategoryProvider>().categories;
    final products = context.watch<ProductProvider>().analyticsProducts;
    final on = racksIn(widget.place, categories, products);
    final zones =
        context.watch<WarehouseZoneProvider?>()?.getZonesByLocation(
          widget.place,
        ) ??
        const [];
    final said = <String>{
      for (final rack in on.keys)
        if (!isRackCode(rack)) rack,
      for (final zone in zones)
        if (zone.isActive && zone.zoneName.trim().isNotEmpty)
          zone.zoneName.trim(),
      'Behind the counter',
    };
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SlideUpSheet(
        title: widget.title,
        subtitle:
            'In ${widget.place}. Tap the rack, and the board on it. '
            'Board 1 is at the floor.',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(0, 12, 0, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.shelf.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      PosChoice(
                        key: const Key('rack-whole'),
                        label: 'All of ${widget.shelf}',
                        selected: _whole,
                        onTap: () => setState(() => _whole = true),
                      ),
                      PosChoice(
                        key: const Key('rack-one'),
                        label: 'Only this one',
                        selected: !_whole,
                        onTap: () => setState(() => _whole = false),
                      ),
                    ],
                  ),
                ),
              RackMap(on: on, chosen: widget.now, onTap: _say),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const Key('rack-words'),
                      controller: _words,
                      maxLength: 30,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        labelText: 'Or say it in words',
                        hintText: 'Behind the counter',
                        counterText: '',
                        suffixIcon: IconButton(
                          tooltip: 'Save',
                          icon: const Icon(Icons.check_rounded),
                          onPressed: () => _sayWords(),
                        ),
                      ),
                      onSubmitted: (_) => _sayWords(),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final words in said.take(8))
                          ActionChip(
                            label: Text(words),
                            onPressed: () => _say(words),
                          ),
                        if (widget.now.isNotEmpty)
                          ActionChip(
                            key: const Key('rack-none'),
                            label: const Text('No rack'),
                            onPressed: () => _say(''),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _sayWords() {
    final words = rackAsWritten(_words.text);
    if (words.isNotEmpty) _say(words);
  }
}
