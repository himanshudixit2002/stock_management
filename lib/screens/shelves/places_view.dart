import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/bring_list.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/goods_count.dart';
import '../../utils/name_order.dart';
import '../../utils/new_names.dart';
import '../../utils/parcel_words.dart';
import '../../utils/shop_bring.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart';
import '../transfers/widgets/bring_card.dart';
import 'lost_goods_card.dart';
import 'main_place_sheet.dart';
import 'place_actions.dart';
import 'place_cards.dart';
import 'places_street.dart';
import 'shelf_actions.dart';

/// The shop's places as houses on a street, and what lies in the one that is
/// open.
class PlacesView extends StatefulWidget {
  const PlacesView({super.key, required this.top});

  /// Above the street: which view of the shelves this is.
  final Widget top;

  @override
  State<PlacesView> createState() => _PlacesViewState();
}

class _PlacesViewState extends State<PlacesView> {
  final _search = TextEditingController();

  /// Null until somebody taps a house: then it is the one bills take goods from.
  String? _chosen;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Goes on with the place that [change] leads to.
  Future<void> _change(
    Future<String?> Function(PlaceActions actions) change,
  ) async {
    final now = await change(PlaceActions(context));
    if (now != null && mounted) setState(() => _chosen = now);
  }

  Future<void> _makeMain(String place) async {
    final settings = context.read<SettingsProvider>();
    HapticFeedback.lightImpact();
    if (await settings.setMainPlace(place) || !mounted) return;
    showErrorSnackBar(
      context,
      settings.errorMessage ?? 'Could not save. Try again.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final products = context.watch<ProductProvider>().analyticsProducts;
    final mayChange =
        context.watch<AuthProvider>().currentUser?.hasPermission(
          AppPermissions.manageCompanySettings,
        ) ??
        false;
    final mayManage = PlaceActions.allowed(context);
    final mayBring =
        (context.watch<AuthProvider>().currentUser?.mayPackParcels ?? false) &&
        pageIsOpen(context, AppRoutes.bringGoods);
    final places = settings.locations;
    final closed = ClosedPlaceView.toShow(settings);
    final shut = closed.where((c) => c.name == _chosen).firstOrNull;
    final main = settings.likelyMainPlace;
    final place = shut != null || places.contains(_chosen)
        ? _chosen!
        : places.contains(main)
        ? main
        : places.firstOrNull ?? '';
    final count = <String, int>{};
    final here = <ProductModel>[];
    var pieces = 0, aside = 0;
    for (final p in products) {
      for (final MapEntry(key: at, value: n) in p.locationQuantities.entries) {
        if (n <= 0) continue;
        count[at] = (count[at] ?? 0) + 1;
        if (at != place) continue;
        here.add(p);
        pieces += n;
        aside += p.heldLocationQuantities[at] ?? 0;
      }
    }
    here.sort((a, b) => compareNames(a.name, b.name));
    final words = _search.text.trim().toLowerCase();
    final shown = words.isEmpty
        ? here
        : [
            for (final p in here)
              if ('${p.name} ${p.company}'.toLowerCase().contains(words)) p,
          ];
    String left(ProductModel p) =>
        p.formatQuantity(p.locationQuantities[place] ?? 0);

    return Records<ProductModel>(
      records: shown,
      idOf: (p) => p.id,
      top: 0,
      onOpen: (p) =>
          openRecord(context, AppRoutes.productDetail, id: p.id, arguments: p),
      head: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          widget.top,
          const LostGoodsCard(padding: EdgeInsets.only(bottom: 12)),
          if (places.isEmpty)
            EmptyStateWidget(
              icon: Icons.storefront_rounded,
              title: 'No places yet',
              subtitle: mayChange
                  ? 'Say where your goods lie: the shop, a godown, a shelf at '
                        'home.'
                  : 'The owner says here where goods lie: the shop, a godown.',
              buttonText: mayChange ? 'New place' : null,
              onButtonPressed: () => askNewPlace(context),
            )
          else
            PlacesStreet(
              places: places,
              closed: [for (final place in closed) place.name],
              main: main,
              chosen: places.length + closed.length > 1 ? place : null,
              onTap: (place) => setState(() {
                _chosen = place;
                _search.clear();
              }),
              below: (place) => ShelfActions.goodsSaid(count[place] ?? 0),
            ),
          if (places.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      '${Desk.of(context) ? 'This computer' : 'This phone'} '
                      'is in ${settings.phonePlace.isEmpty ? main : settings.phonePlace}',
                      style: TextStyle(
                        fontSize: 15,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('phone-place'),
                    onPressed: () => showMainPlaceSheet(context),
                    child: const Text('Change'),
                  ),
                ],
              ),
            ),
          if (mayManage) const PlaceWorkCard(padding: EdgeInsets.only(top: 12)),
          if (shut != null) ...[
            const SizedBox(height: 14),
            ClosedPlaceView(
              place: shut,
              // With the context of this page: that card is gone when the place
              // is open.
              onOpen: mayManage
                  ? () => PlaceActions(this.context).openAgain(shut)
                  : null,
            ),
          ] else if (places.isNotEmpty) ...[
            const SizedBox(height: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place,
                  style: AppTheme.display(20, color: AppTheme.textPri(context)),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (settings.placeComesBack?.place == place)
                      'Its products are on their way back'
                    else if (here.isEmpty)
                      'Nothing lies here'
                    else
                      '${piecesSaid(pieces)} of '
                          '${ShelfActions.goodsSaid(here.length)}',
                    if (aside > 0) '$aside kept aside',
                  ].join(', '),
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.35,
                    color: AppTheme.textSec(context),
                  ),
                ),
                if (places.length > 1) ...[
                  const SizedBox(height: 8),
                  if (place == settings.mainPlace)
                    Text(
                      'Bills take goods from here.',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    )
                  else if (mayChange)
                    OutlinedButton(
                      key: const Key('make-main'),
                      // As wide as a phone, not as wide as a computer.
                      style: Desk.of(context)
                          ? OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                            )
                          : null,
                      onPressed: () => _makeMain(place),
                      child: const Text('Take goods for bills from here'),
                    ),
                ],
                if (mayManage)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 14,
                      children: [
                        TextButton.icon(
                          key: const Key('rename-place'),
                          style: AppTheme.flushText,
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Another name'),
                          onPressed: () => _change((a) => a.rename(place)),
                        ),
                        if (places.length > 1)
                          TextButton.icon(
                            key: const Key('close-this-place'),
                            style: AppTheme.flushText,
                            icon: const Icon(
                              Icons.door_sliding_outlined,
                              size: 18,
                            ),
                            label: const Text('Close this place'),
                            onPressed: () => _change((a) => a.close(place)),
                          ),
                      ],
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${context.watch<AuthProvider>().askOwner} to give it '
                      'another name${places.length > 1 ? ' or to close it' : ''}.',
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  ),
              ],
            ),
            if (mayBring)
              if (shopBringLists(context, place: place).firstOrNull
                  case final list?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: BringCard(
                    key: const Key('place-bring'),
                    list: list,
                    button: 'Look',
                    onTap: () => Navigator.pushNamed(
                      context,
                      AppRoutes.bringGoods,
                      arguments: BringStart(to: list.to, from: list.from),
                    ),
                  ),
                ),
            if (here.length > 7)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: TextField(
                  key: const Key('place-search'),
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Find here',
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
            if (shown.isEmpty && words.isNotEmpty)
              EmptyStateWidget(
                icon: Icons.search_off_rounded,

                title: 'Nothing found',
                subtitle: 'No product in $place has "${_search.text.trim()}".',
              ),
          ],
          const SizedBox(height: 10),
        ],
      ),
      card: (context, p) => _Card(product: p, left: left(p)),
      columns: [
        RecordColumn(
          'Product',
          flex: 4,
          by: (p) => p.name.toLowerCase(),
          cell: (context, p) => NameCell(
            p.name,
            picture: ProductAvatar.of(p, size: 40),
            line: Records.roomFor(context, 820) ? null : p.categoryName,
          ),
        ),
        RecordColumn(
          'Category',
          from: 820,
          by: (p) => p.categoryName.toLowerCase(),
          cell: (_, p) => TextCell(p.categoryName),
        ),
        RecordColumn(
          'In $place',
          width: 130,
          end: true,
          by: (p) => p.locationQuantities[place] ?? 0,
          cell: (_, p) => FigureCell(left(p), strong: true),
        ),
        RecordColumn(
          'In all',
          width: 110,
          end: true,
          from: 640,
          by: (p) => p.shelfQuantity,
          cell: (_, p) => FigureCell(p.formatQuantity(p.shelfQuantity)),
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.product, required this.left});

  final ProductModel product;
  final String left;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.card(context),
    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => Navigator.pushNamed(
        context,
        AppRoutes.productDetail,
        arguments: product,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
        child: Row(
          children: [
            ProductAvatar.of(product),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                product.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
            const SizedBox(width: 10),
            // "12,000 pcs" in big letters leaves room for the name.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 120),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  left,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTheme.tabular,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
