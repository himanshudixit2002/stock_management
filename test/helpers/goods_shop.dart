import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/screens/goods_in/goods_in_controller.dart';

/// A small shop for the tests of "Goods came in". Friday, eleven in the morning.
final shopDay = DateTime(2026, 12, 25, 11);

ProductModel shopProduct(
  String id,
  String name, {
  int left = 5,
  int inBox = 1,
  double cost = 0,
  double sells = 0,
  double mrp = 0,
  Map<String, double> theirs = const {},
  String barcode = '',
  double? tax,
  String preferred = '',
}) => ProductModel(
  id: id,
  name: name,
  categoryId: '',
  quantity: left,
  locationQuantities: {if (left > 0) 'Shop': left},
  unitsPerPack: inBox,
  costPrice: cost,
  sellingPrice: sells,
  mrp: mrp,
  vendorPrices: theirs,
  barcode: barcode,
  taxRate: tax,
  preferredVendorId: preferred,
  createdAt: shopDay,
  updatedAt: shopDay,
);

final lux = shopProduct(
  'lux',
  'Lux',
  inBox: 72,
  cost: 30,
  sells: 35,
  mrp: 38,
  theirs: {'sharma': 30},
);
final vim = shopProduct(
  'vim',
  'Vim bar',
  left: 0,
  inBox: 60,
  cost: 12,
  sells: 14,
  mrp: 15,
  theirs: {'sharma': 12},
  barcode: '8901030000011',
);
final oil = shopProduct('oil', 'Oil 1L', inBox: 12, cost: 142, sells: 155);
final salt = shopProduct('salt', 'Salt', cost: 22, sells: 25);

VendorModel shopVendor(String id, String name) =>
    VendorModel(id: id, name: name, createdAt: shopDay, updatedAt: shopDay);

StockTransactionModel cameIn(
  String product,
  int n, {
  int daysAgo = 7,
  String from = 'sharma',
}) => StockTransactionModel(
  id: '$product$daysAgo',
  productId: product,
  type: TransactionType.stockIn,
  quantity: n,
  userId: 'u',
  date: shopDay.subtract(Duration(days: daysAgo)),
  vendorId: from,
);

/// Everything in it can be changed while the page is open.
class PretendShop {
  List<ProductModel> products = [lux, vim, oil, salt];
  List<StockTransactionModel> history = [
    cameIn('lux', 72),
    cameIn('vim', 60),
    cameIn('lux', 144, daysAgo: 14),
  ];
  List<VendorModel> vendors = [
    shopVendor('gupta', 'Gupta Agency'),
    shopVendor('sharma', 'Sharma Traders'),
  ];
  BillingSettings billing = const BillingSettings(
    billingEnabled: true,
    enableTax: false,
  );
  List<PurchaseOrderModel> orders = [];
  bool seesPrices = true;
  bool makesBills = true;
  DateTime now = shopDay;
  int _ids = 0;

  GoodsShop get shop => GoodsShop(
    companyId: 'c',
    userId: 'u',
    userName: 'Asha',
    products: () => products,
    history: () => history,
    vendors: () => vendors,
    billing: () => billing,
    orderById: (id) => orders.where((o) => o.id == id).firstOrNull,
    asked: () => orders,
    startPlace: () => 'Shop',
    seesPrices: seesPrices,
    makesBills: makesBills,
  );

  GoodsInController controller() => GoodsInController(
    shop: shop,
    newDeliveryId: () => 'g${_ids++}',
    now: () => now,
  );
}
