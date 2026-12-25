import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/product_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/stock_provider.dart';
import '../providers/transfer_order_provider.dart';
import '../services/bring_list.dart';
import 'shop_clock.dart';

/// What to bring into [place], or without one into the place this phone stands
/// in, from everything the app holds. Home, the page of the place and the list
/// itself all ask here, so that they say the same.
///
/// Pass `listen: false` from a button.
List<BringList> shopBringLists(
  BuildContext context, {
  String? place,
  bool listen = true,
}) {
  T from<T>() => Provider.of<T>(context, listen: listen);
  final settings = from<SettingsProvider>();
  final places = settings.locations;
  if (places.length < 2) return const [];
  final stock = from<StockProvider>();
  return BringList.into(
    place ?? settings.startPlace,
    places: places,
    products: from<ProductProvider>().analyticsProducts,
    history: stock.allTransactions,
    historyIsCut: stock.transactionsTruncated,
    parcels: from<TransferOrderProvider?>()?.orders ?? const [],
    now: ShopClock.now(),
  );
}
