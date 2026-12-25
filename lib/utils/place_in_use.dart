import '../models/name_slip.dart';
import '../models/product_model.dart';
import '../models/stock_hold_model.dart';
import '../models/stock_take_model.dart';
import '../models/transfer_order_model.dart';

/// What lies in a place and what is going on there, for whoever wants to close
/// it.
class PlaceInUse {
  const PlaceInUse({
    this.products = 0,
    this.pieces = 0,
    this.kept = const [],
    this.coming = const [],
    this.packed = const [],
    this.count,
    this.countThere,
  });

  factory PlaceInUse.of(
    String place, {
    required Iterable<ProductModel> products,
    Iterable<StockHoldModel> holds = const [],
    Iterable<TransferOrderModel> parcels = const [],
    Iterable<StockTakeModel> counts = const [],

    /// Where the goods would go.
    String to = '',
    String Function(String orderId)? nameOfOrder,
  }) {
    var (many, pieces) = (0, 0);
    for (final product in products) {
      final here = product.locationQuantities[place] ?? 0;
      if (here <= 0) continue;
      many++;
      pieces += here;
    }
    StockTakeModel? countOf(String place) => counts
        .where(
          (c) => !c.isDone && place.isNotEmpty && c.locationFilter == place,
        )
        .firstOrNull;
    return PlaceInUse(
      products: many,
      pieces: pieces,
      kept: NameSlip.of([
        for (final hold in holds)
          if (hold.location == place) hold,
      ], nameOfOrder: nameOfOrder),
      coming: [
        for (final parcel in parcels)
          if (parcel.status == TransferOrderStatus.dispatched &&
              parcel.toLocation == place)
            parcel,
      ],
      packed: [
        for (final parcel in parcels)
          if (parcel.status == TransferOrderStatus.draft &&
              (parcel.fromLocation == place || parcel.toLocation == place))
            parcel,
      ],
      count: countOf(place),
      countThere: countOf(to),
    );
  }

  final int products;
  final int pieces;

  /// Bundles that are tied up there for somebody.
  final List<NameSlip> kept;

  /// Parcels that left for it and are not opened.
  final List<TransferOrderModel> coming;

  /// Parcels from it or to it that were packed and not sent.
  final List<TransferOrderModel> packed;

  /// The one thing that has to be done before: somebody is counting there.
  final StockTakeModel? count;

  /// Somebody is counting where the goods would go.
  final StockTakeModel? countThere;

  int get keptPieces => kept.fold(0, (sum, slip) => sum + slip.pieces);
}
