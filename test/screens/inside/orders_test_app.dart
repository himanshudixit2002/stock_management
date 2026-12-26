import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/landed_cost_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/quotation_model.dart';
import 'package:stock_management/models/requisition_model.dart';
import 'package:stock_management/models/return_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/shipment_model.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/models/transfer_order_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/landed_cost_provider.dart';
import 'package:stock_management/providers/price_list_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/quotation_provider.dart';
import 'package:stock_management/providers/requisition_provider.dart';
import 'package:stock_management/providers/return_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/shipment_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/transfer_order_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/price_list_resolver.dart';

import '../../helpers/firebase_test_setup.dart';

/// Sixty letters, as firms in India really are called.
const longName =
    'Shree Ganesh Wholesale Traders & Distributors Private Limited';
const longProduct =
    'Extra Long Product Name Premium Assorted Dry Fruit Gift Box 1kg';

final _now = DateTime.now();

/// [ago] days back, in the morning; a day to come with a minus.
DateTime day(int ago) => DateTime(_now.year, _now.month, _now.day - ago, 9, 5);

class _Auth extends AuthProvider {
  _Auth(this.shop);
  final OrdersShop shop;
  @override
  UserModel? get currentUser => shop.user;
}

class _Settings extends SettingsProvider {
  _Settings(this.shop);
  final OrdersShop shop;
  @override
  Set<String> get hiddenFeatures => shop.hidden;
  @override
  String get companyId => '';
  @override
  List<String> get locations => const ['Main Store', 'Warehouse'];
  @override
  String get likelyMainPlace => 'Main Store';
}

class _BillSettings extends BillingSettingsProvider {
  @override
  BillingSettings get settings => const BillingSettings();
  @override
  bool get billingEnabled => true;
}

class _Products extends ProductProvider {
  _Products(this.shop);
  final OrdersShop shop;
  @override
  List<ProductModel> get allProducts => shop.products;
  @override
  List<ProductModel> get analyticsProducts => shop.products;
  @override
  ProductModel? productById(String id) =>
      shop.products.where((p) => p.id == id).firstOrNull;
  @override
  void applyStock(Map<String, Map<String, int>> stock) {
    shop.products = [
      for (final p in shop.products)
        switch (stock[p.id]) {
          null => p,
          final places => p.copyWith(
            quantity: places.values.fold<int>(0, (a, b) => a + b),
            locationQuantities: places,
          ),
        },
    ];
    notifyListeners();
  }

  @override
  Future<void> refreshProductsByIds(Iterable<String> ids) async =>
      shop.refreshed.addAll(ids);
  @override
  void invalidateAnalytics() {}
}

class _Stock extends StockProvider {
  _Stock(this.shop);
  final OrdersShop shop;
  @override
  List<StockTransactionModel> get allTransactions => shop.moves;
  @override
  List<StockHoldModel> get activeHolds => shop.holds;
}

class _Bills extends BillingProvider {
  @override
  InvoiceModel? getInvoiceById(String id) => null;
}

class _Customers extends CustomerProvider {
  _Customers(this.shop);
  final OrdersShop shop;
  @override
  List<CustomerModel> get customers => shop.customers;
  @override
  List<CustomerModel> get activeCustomers => shop.customers;
  @override
  CustomerModel? getCustomerById(String id) =>
      shop.customers.where((c) => c.id == id).firstOrNull;
}

class _Vendors extends VendorProvider {
  _Vendors(this.shop);
  final OrdersShop shop;
  @override
  List<VendorModel> get vendors => shop.vendors;
  @override
  List<VendorModel> get activeVendors => shop.vendors;
  @override
  VendorModel? getVendorById(String id) =>
      shop.vendors.where((v) => v.id == id).firstOrNull;
}

class _Prices extends PriceListProvider {
  /// Asha gets everything for 35.
  @override
  ResolvedPrice priceFor({
    required ProductModel product,
    required String customerId,
    int quantity = 1,
  }) => ResolvedPrice(
    unitPrice: customerId == 'asha' ? 35 : product.sellingPrice,
    source: PriceSource.catalog,
    listId: '',
    listName: '',
    catalogPrice: product.sellingPrice,
  );
}

class _Sales extends SalesOrderProvider {
  _Sales(this.shop);
  final OrdersShop shop;
  @override
  List<SalesOrderModel> get orders => shop.sales;
  @override
  SalesOrderModel? getOrderById(String id) =>
      shop.sales.where((o) => o.id == id).firstOrNull;
  @override
  String? get errorMessage => shop.trouble;
  @override
  Future<bool> updateOrder(
    SalesOrderModel order, {
    String defaultLocation = 'Main',
  }) => shop.answer(order);
  @override
  Future<bool> dispatchOrderItems({
    required SalesOrderModel order,
    required Map<int, int> dispatchByItemIndex,
    required String userId,
    required String userName,
    required String location,
    required DatabaseService db,
  }) => shop.answer((location, dispatchByItemIndex));
}

class _Buying extends PurchaseOrderProvider {
  _Buying(this.shop);
  final OrdersShop shop;
  @override
  List<PurchaseOrderModel> get orders => shop.buying;
  @override
  PurchaseOrderModel? getOrderById(String id) =>
      shop.buying.where((o) => o.id == id).firstOrNull;
  @override
  String? get errorMessage => shop.trouble;
  @override
  Future<bool> closeRest(PurchaseOrderModel order) =>
      shop.answer(('closed', order.id));
  @override
  Future<bool> receiveOrder({
    required PurchaseOrderModel po,
    required String userId,
    required String userName,
    required String location,
    Map<int, int>? receivedByItemIndex,
  }) => shop.answer((location, receivedByItemIndex));
}

class _Returns extends ReturnProvider {
  _Returns(this.shop);
  final OrdersShop shop;
  @override
  List<ReturnModel> get returns => shop.returns;
  @override
  ReturnModel? getReturnById(String id) =>
      shop.returns.where((r) => r.id == id).firstOrNull;
  @override
  Future<String?> addReturn(ReturnModel returnModel) async =>
      await shop.answer(returnModel) ? 'new' : null;
}

class _Quotes extends QuotationProvider {
  _Quotes(this.shop);
  final OrdersShop shop;
  @override
  List<QuotationModel> get quotations => shop.quotes;
  @override
  QuotationModel? byId(String id) =>
      shop.quotes.where((q) => q.id == id).firstOrNull;
  @override
  Future<bool> updateQuotation(QuotationModel quotation) =>
      shop.answer(quotation);
  @override
  Future<bool> decide({
    required QuotationModel quotation,
    required bool accepted,
    required String note,
    required String userId,
    required String userName,
  }) => shop.answer((accepted, note));
}

class _Shipments extends ShipmentProvider {
  _Shipments(this.shop);
  final OrdersShop shop;
  @override
  List<ShipmentModel> get shipments => shop.shipments;
  @override
  List<ShipmentModel> get open => [
    for (final s in shop.shipments)
      if (s.canCancel) s,
  ];
  @override
  List<ShipmentModel> get inTransit => [
    for (final s in shop.shipments)
      if (s.status == ShipmentStatus.dispatched) s,
  ];
  @override
  int committedForOrderLine(String salesOrderId, int orderItemIndex) => 0;
  @override
  ShipmentModel? byId(String id) =>
      shop.shipments.where((s) => s.id == id).firstOrNull;
  @override
  Future<bool> updateShipment(ShipmentModel shipment) => shop.answer(shipment);
  @override
  Future<String?> addShipment(ShipmentModel shipment) async =>
      await shop.answer(shipment) ? 'new' : null;
}

class _Transfers extends TransferOrderProvider {
  _Transfers(this.shop);
  final OrdersShop shop;
  @override
  List<TransferOrderModel> get orders => shop.transfers;
  @override
  TransferOrderModel? byId(String id) =>
      shop.transfers.where((t) => t.id == id).firstOrNull;
  @override
  void initialize({required String companyId}) {}
  @override
  void watchOpen({required String companyId}) {}
  @override
  Future<void> look(String id) async {}
  @override
  Future<bool> wasThereAtOnce() async => false;
}

class _Requests extends RequisitionProvider {
  _Requests(this.shop);
  final OrdersShop shop;
  @override
  List<RequisitionModel> get pendingApproval => [
    for (final r in shop.requests)
      if (r.canDecide) r,
  ];
  @override
  Future<bool> update(RequisitionModel requisition) => shop.answer(requisition);
  @override
  List<RequisitionModel> get requisitions => shop.requests;
  @override
  RequisitionModel? byId(String id) =>
      shop.requests.where((r) => r.id == id).firstOrNull;
  @override
  Future<bool> decide({
    required RequisitionModel requisition,
    required bool approved,
    required String note,
    required String userId,
    required String userName,
  }) => shop.answer((approved, note));
  @override
  Future<String?> convertToPurchaseOrder({
    required RequisitionModel requisition,
    required DateTime expectedDate,
    required String userId,
    required String userName,
  }) async => await shop.answer(expectedDate) ? 'new' : null;
}

class _Sheets extends LandedCostProvider {
  _Sheets(this.shop);
  final OrdersShop shop;
  @override
  List<LandedCostModel> get sheets => shop.sheets;
  @override
  LandedCostModel? byId(String id) =>
      shop.sheets.where((s) => s.id == id).firstOrNull;
  @override
  String? get errorMessage => shop.trouble;
  @override
  Future<bool> update(LandedCostModel sheet) => shop.answer(('save', sheet));
  @override
  Future<bool> apply({
    required LandedCostModel sheet,
    required String userId,
    required String userName,
  }) => shop.answer(('apply', sheet));
}

/// A shop whose papers hold what can stretch a page: a name of sixty letters,
/// crores, goods in boxes, and records with everything left out.
class OrdersShop {
  OrdersShop();

  /// With records of every kind: ordinary ones, very long ones, and ones with
  /// most of it left out.
  factory OrdersShop.full() {
    final shop = OrdersShop();
    shop.quotes = [
      for (final (id, who, status, until) in [
        ('q1', 'Asha Tea Stall', QuotationStatus.sent, -3),
        ('q2', longName, QuotationStatus.converted, -30),
        ('q3', '', QuotationStatus.draft, 2),
      ])
        QuotationModel(
          id: id,
          quoteNumber: id == 'q3' ? '' : 'QT-2026-27/00014',
          customerId: 'asha',
          customerName: who,
          customerPhone: who.isEmpty ? '' : '9811100001',
          status: status,
          validUntil: day(until),
          lines: [
            const QuotationLine(
              productId: 'chai',
              productName: 'Masala Chai 250g',
              unit: 'pcs',
              quantity: 30,
              unitPrice: 132,
              discountPercent: 2.5,
              taxRate: 5,
            ),
            if (id == 'q2')
              const QuotationLine(
                productId: 'gift',
                productName: longProduct,
                unit: 'cartons',
                quantity: 100000,
                unitPrice: 1150.5,
                discountPercent: 12.5,
                taxRate: 18,
              ),
          ],
          decisionNote: id == 'q2' ? 'They want it before Diwali.' : '',
          createdByName: 'Sunita Pawar',
          createdAt: day(5),
          updatedAt: day(5),
        ),
    ];
    shop.shipments = [
      for (final (id, who, status, picked) in [
        ('s1', 'Asha Tea Stall', ShipmentStatus.picking, 18),
        ('s2', longName, ShipmentStatus.dispatched, 28),
        ('s3', '', ShipmentStatus.packed, 30),
      ])
        ShipmentModel(
          id: id,
          shipmentNumber: id == 's3' ? '' : 'SH-0003',
          salesOrderId: 's1v9sdaaaa',
          customerName: who,
          status: status,
          location: 'Warehouse',
          carrier: id == 's1' ? '' : 'Shivam Roadlines',
          trackingReference: 'MH-12-AB-1234',
          packageCount: 3,
          weightKg: 12.5,
          dispatchedAt: id == 's2' ? day(1) : null,
          lines: [
            ShipmentLine(
              productId: 'chai',
              productName: 'Masala Chai 250g',
              orderItemIndex: 0,
              orderedQuantity: 30,
              pickedQuantity: picked,
              packedQuantity: id == 's1' ? 0 : picked,
            ),
            if (id == 's2')
              ShipmentLine(
                productId: 'gift',
                productName: longProduct,
                orderItemIndex: 1,
                orderedQuantity: 100000,
                pickedQuantity: 99999,
                packedQuantity: 99999,
              ),
          ],
          createdByName: 'Sunita Pawar',
          createdAt: day(3),
          updatedAt: day(3),
        ),
    ];
    shop.transfers = [
      for (final (id, from, status, came, due) in [
        ('t1', 'Warehouse', TransferOrderStatus.dispatched, 12, 2),
        ('t2', longName, TransferOrderStatus.received, 20, -3),
        ('t3', 'Main Store', TransferOrderStatus.draft, 0, null),
      ])
        TransferOrderModel(
          id: id,
          referenceNumber: id == 't3' ? '' : 'TO-0002',
          fromLocation: from,
          toLocation: 'Main Store',
          status: status,
          carrier: id == 't1' ? 'Shivam Roadlines' : '',
          expectedAt: due == null ? null : day(due),
          dispatchedAt: id == 't3' ? null : day(4),
          dispatchedByName: 'Ravi Menon',
          lines: [
            TransferOrderLine(
              productId: 'gift',
              productName: longProduct,
              unit: 'pcs',
              quantity: 40,
              dispatchedQuantity: id == 't3' ? 0 : 40,
              receivedQuantity: came,
            ),
            // Of a product that is not in the shop any more.
            if (id == 't3')
              const TransferOrderLine(
                productId: 'gone',
                productName: 'Old soap',
                quantity: 2,
              ),
          ],
          createdByName: 'Sunita Pawar',
          createdAt: day(5),
          updatedAt: day(5),
        ),
    ];
    shop.requests = [
      for (final (id, title, status, urgency) in [
        (
          'r1',
          'Mango drink is finished',
          RequisitionStatus.submitted,
          RequisitionUrgency.critical,
        ),
        ('r2', longName, RequisitionStatus.rejected, RequisitionUrgency.high),
        ('r3', '', RequisitionStatus.draft, RequisitionUrgency.normal),
      ])
        RequisitionModel(
          id: id,
          title: title,
          referenceNumber: id == 'r3' ? '' : 'RQ-0005',
          status: status,
          urgency: urgency,
          lines: [
            if (id != 'r3')
              RequisitionLine(
                productId: 'gift',
                productName: longProduct,
                unit: 'pcs',
                quantity: 48,
                estimatedUnitCost: 1150.5,
                note: '1L bottles only',
              ),
          ],
          neededBy: day(-20),
          justification: 'People ask for it every day.',
          requestedByName: id == 'r3' ? '' : 'Ravi Menon',
          submittedAt: id == 'r3' ? null : day(4),
          decidedAt: id == 'r2' ? day(1) : null,
          decidedByName: 'Asha Kulkarni',
          decisionNote: id == 'r2' ? 'We still have two cartons.' : '',
          createdAt: day(5),
          updatedAt: day(5),
        ),
    ];
    shop.returns = [
      for (final (id, who, refund, status) in [
        ('vg7fxcaaaa', 'Asha Tea Stall', 0.0, ReturnStatus.pending),
        ('longaaaaaa', longName, 123456789.5, ReturnStatus.processed),
        ('bare', '', 0.0, ReturnStatus.approved),
      ])
        ReturnModel(
          id: id,
          type: ReturnType.customerReturn,
          customerName: who,
          relatedOrderId: id == 'bare' ? '' : '39euxwaaaa',
          relatedOrderSummary: id == 'bare'
              ? ''
              : 'Customer order · Asha · Draft\nDraft · 21 Dec 2026 · 2 line(s) · '
                    'Total 4710.00\nLines: Masala Chai 250g ×24\nDocument ID: x',
          items: [
            if (id != 'bare')
              ReturnItem(
                productId: 'gift',
                productName: id == 'longaaaaaa' ? longProduct : 'Peanuts 200g',
                quantity: 6,
                reason: 'Sent more than asked',
                condition: 'damaged',
              ),
          ],
          status: status,
          refundAmount: refund,
          createdByName: 'Ravi Menon',
          createdAt: day(1),
          updatedAt: day(1),
        ),
    ];
    shop.sheets = [
      for (final (id, who, status) in [
        ('l1', 'Metro Supplies', LandedCostStatus.draft),
        ('l2', longName, LandedCostStatus.applied),
        ('l3', '', LandedCostStatus.reversed),
      ])
        LandedCostModel(
          id: id,
          vendorName: who,
          purchaseOrderId: 'ndcrgraaaa',
          referenceNumber: id == 'l2' ? 'BOE-778812/2026' : '',
          status: status,
          charges: const [
            LandedCostCharge(label: 'Tempo from Market Yard', amount: 450),
            LandedCostCharge(
              label: '',
              amount: 12.5,
              basis: AllocationBasis.equal,
            ),
          ],
          lines: const [
            LandedCostLine(
              productId: 'chai',
              productName: 'Masala Chai 250g',
              quantity: 48,
              baseUnitCost: 95,
              allocatedAmount: 200.5,
            ),
            LandedCostLine(
              productId: 'gift',
              productName: longProduct,
              quantity: 100000,
              baseUnitCost: 1150.5,
              allocatedAmount: 262,
            ),
          ],
          shipmentDate: day(12),
          createdAt: day(12),
          updatedAt: day(12),
        ),
    ];
    return shop;
  }

  /// What the pages asked to be done, in turn.
  final done = <Object?>[];

  /// Every page that was opened from the one under test, with what it was given.
  final opened = <(String, Object?)>[];

  /// While it is not null nothing works, and this is why.
  String? trouble;

  Future<bool> answer(Object? what) async {
    done.add(what);
    return trouble == null;
  }

  late List<ProductModel> products = [
    for (final (id, name, price, pack) in [
      ('chai', 'Masala Chai 250g', 40.0, 12),
      ('salt', 'Tata Salt 1kg', 28.0, 1),
      ('gift', longProduct, 1150000.0, 1),
    ])
      ProductModel(
        id: id,
        name: name,
        categoryId: 'c',
        quantity: 480,
        locationQuantities: const {'Main Store': 400, 'Warehouse': 80},
        unitsPerPack: pack,
        sellingPrice: price,
        costPrice: price * .8,
        // The gift box comes from nobody in particular.
        preferredVendorId: id == 'gift' ? '' : 'metro',
        createdAt: day(300),
        updatedAt: day(300),
      ),
  ];

  late List<CustomerModel> customers = [
    for (final (id, name) in [('asha', 'Asha Tea Stall'), ('long', longName)])
      CustomerModel(
        id: id,
        name: name,
        phone: '9811100001',
        createdAt: day(300),
        updatedAt: day(300),
      ),
  ];

  late List<VendorModel> vendors = [
    for (final (id, name) in [('metro', 'Metro Supplies'), ('big', longName)])
      VendorModel(
        id: id,
        name: name,
        phone: '9811100002',
        createdAt: day(300),
        updatedAt: day(300),
      ),
  ];

  /// The chai and the salt go so fast that it is time to buy them again.
  final moves = [
    for (var ago = 1; ago <= 30; ago++)
      for (final id in ['chai', 'salt'])
        StockTransactionModel(
          id: '$id$ago',
          productId: id,
          type: TransactionType.stockOut,
          quantity: 100,
          userId: 'u',
          date: day(ago),
        ),
  ];

  List<StockHoldModel> holds = [];
  late List<SalesOrderModel> sales = [
    sale('s1v9sdaaaa', status: SOStatus.confirmed),
    sale(
      'longaaaaaa',
      customer: longName,
      status: SOStatus.confirmed,
      sent: 3,
      items: const [('gift', longProduct, 100000, 1150.5)],
    ),
    // With everything left out.
    sale('bare', customer: '', items: const []),
  ];
  late List<PurchaseOrderModel> buying = [
    purchase('ndcrgraaaa', status: POStatus.sent),
    purchase('longaaaaaa', vendor: longName, status: POStatus.partial, came: 3),
    purchase('bare', vendor: '', items: const []),
  ];
  List<ReturnModel> returns = [];
  List<QuotationModel> quotes = [];
  List<ShipmentModel> shipments = [];
  List<TransferOrderModel> transfers = [];

  /// The products that were read again.
  final Set<String> refreshed = {};

  /// Parts of the app that are switched off.
  Set<String> hidden = {};

  /// Who is at the phone.
  UserModel user = testOwner();

  /// Keepers for a page that needs more, or others than the pretended ones.
  List<SingleChildWidget> extra = const [];

  /// Another keeper of the parcels than one that only shows [transfers].
  TransferOrderProvider Function()? parcels;
  List<RequisitionModel> requests = [];
  List<LandedCostModel> sheets = [];

  static SalesOrderModel sale(
    String id, {
    String customer = 'Asha Tea Stall',
    SOStatus status = SOStatus.draft,
    int sent = 0,
    List<(String, String, int, double)> items = const [
      ('chai', 'Masala Chai 250g', 30, 40),
      ('salt', 'Tata Salt 1kg', 6, 28),
    ],
  }) => SalesOrderModel(
    id: id,
    customerId: customer == 'Asha Tea Stall' ? 'asha' : 'long',
    customerName: customer,
    status: status,
    items: [
      for (final (id, name, many, price) in items)
        SOItem(
          productId: id,
          productName: name,
          quantity: many,
          unitPrice: price,
          dispatchedQuantity: sent,
        ),
    ],
    totalAmount: items.fold(0, (sum, i) => sum + i.$3 * i.$4),
    createdByName: 'Ravi Menon',
    createdAt: day(2),
    updatedAt: day(2),
  );

  static PurchaseOrderModel purchase(
    String id, {
    String vendor = 'Metro Supplies',
    POStatus status = POStatus.draft,
    int came = 0,
    List<(String, String, int, double)> items = const [
      ('chai', 'Masala Chai 250g', 30, 32),
      ('salt', 'Tata Salt 1kg', 6, 22),
    ],
  }) => PurchaseOrderModel(
    id: id,
    vendorId: vendor == longName ? 'big' : 'metro',
    vendorName: vendor,
    status: status,
    items: [
      for (final (id, name, many, price) in items)
        POItem(
          productId: id,
          productName: name,
          quantity: many,
          unitPrice: price,
          receivedQuantity: came,
        ),
    ],
    totalAmount: items.fold(0, (sum, i) => sum + i.$3 * i.$4),
    expectedDate: day(-6),
    createdByName: 'Sunita Pawar',
    createdAt: day(1),
    updatedAt: day(1),
  );

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    // Tall, so that a long form is there without pushing it.
    Size size = const Size(390, 2400),
    double text = 1,
    bool dark = false,
    // Stands in the place of the app and of [page], with the same shop.
    Widget? app,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        // Another look is another app, not the old one with other numbers.
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(this)),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _Settings(this),
          ),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => _BillSettings(),
          ),
          ChangeNotifierProvider<ProductProvider>(
            create: (_) => _Products(this),
          ),
          ChangeNotifierProvider<StockProvider>(create: (_) => _Stock(this)),
          ChangeNotifierProvider<BillingProvider>(create: (_) => _Bills()),
          ChangeNotifierProvider<CustomerProvider>(
            create: (_) => _Customers(this),
          ),
          ChangeNotifierProvider<VendorProvider>(create: (_) => _Vendors(this)),
          ChangeNotifierProvider<PriceListProvider>(create: (_) => _Prices()),
          ChangeNotifierProvider<SalesOrderProvider>(
            create: (_) => _Sales(this),
          ),
          ChangeNotifierProvider<PurchaseOrderProvider>(
            create: (_) => _Buying(this),
          ),
          ChangeNotifierProvider<ReturnProvider>(create: (_) => _Returns(this)),
          ChangeNotifierProvider<QuotationProvider>(
            create: (_) => _Quotes(this),
          ),
          ChangeNotifierProvider<ShipmentProvider>(
            create: (_) => _Shipments(this),
          ),
          ChangeNotifierProvider<TransferOrderProvider>(
            create: (_) => parcels?.call() ?? _Transfers(this),
          ),
          ChangeNotifierProvider<RequisitionProvider>(
            create: (_) => _Requests(this),
          ),
          ChangeNotifierProvider<LandedCostProvider>(
            create: (_) => _Sheets(this),
          ),
          ...extra,
        ],
        child:
            app ??
            MaterialApp(
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(text),
                ),
                child: child!,
              ),
              onGenerateRoute: (settings) {
                opened.add((settings.name!, settings.arguments));
                return MaterialPageRoute<void>(
                  builder: (_) => Scaffold(body: Text('page ${settings.name}')),
                );
              },
              home: page,
            ),
      ),
    );
    app == null ? await tester.pumpAndSettle() : await tester.pump();
  }
}
