import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/recurring_invoice_provider.dart';
import 'package:stock_management/providers/return_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/services/shop_report.dart';
import 'package:stock_management/utils/report_range.dart';

import 'exact_firestore.dart';

/// A small shop on a pretend database, with the real providers on top of it.
///
/// For tests that ask what is really in the books afterwards: how many pieces
/// stand where, what they cost, what is owed.
class BookShop {
  BookShop() {
    data = DatabaseService.on(db, companyId: 'c1');
    billing = BillingProvider(databaseService: data);
    orders = PurchaseOrderProvider(databaseService: data);
    promises = SalesOrderProvider(databaseService: data);
    schedules = RecurringInvoiceProvider(databaseService: data);
    returns = ReturnProvider(databaseService: data);
  }

  final db = ExactFirestore();
  late final DatabaseService data;
  late final BillingProvider billing;
  late final PurchaseOrderProvider orders;

  /// Orders of customers.
  late final SalesOrderProvider promises;
  late final RecurringInvoiceProvider schedules;
  late final ReturnProvider returns;

  static final day = DateTime(2026, 12, 22, 11);

  DocumentReference<Map<String, dynamic>> get company =>
      db.collection('companies').doc('c1');
  CollectionReference<Map<String, dynamic>> col(String name) =>
      company.collection(name);

  Future<Map<String, dynamic>> one(String name, String id) async =>
      (await col(name).doc(id).get()).data() ?? const {};
  Future<List<Map<String, dynamic>>> all(String name) async => [
    for (final doc in (await col(name).get()).docs) doc.data(),
  ];

  /// Puts a product on the shelf.
  Future<void> product(
    String id, {
    String? name,
    Map<String, int> at = const {},
    Map<String, int> aside = const {},
    double cost = 0,
    Map<String, Object?> more = const {},
  }) async {
    await company.set({'companyName': 'Sharma Store'}, SetOptions(merge: true));
    await col('products').doc(id).set({
      'name': name ?? id,
      'unit': 'pcs',
      'baseUnit': 'pcs',
      'costPrice': cost,
      'sellingPrice': cost * 1.2,
      'quantity': at.values.fold(0, (all, n) => all + n),
      'locationQuantities': at,
      'heldLocationQuantities': aside,
      'heldQuantity': aside.values.fold(0, (all, n) => all + n),
      'createdAt': Timestamp.fromDate(DateTime(2026)),
      ...more,
    });
  }

  /// How many pieces of a product stand where. The total has to agree.
  Future<Map<String, int>> shelf(String id) async {
    final product = await one('products', id);
    final places = Map<String, int>.from(product['locationQuantities'] as Map);
    final sum = places.values.fold(0, (all, n) => all + n);
    if (product['quantity'] != sum) {
      throw StateError('$id says ${product['quantity']}, its places $sum');
    }
    return places;
  }

  /// How many of a product are kept aside, by place. The total has to agree.
  Future<Map<String, int>> aside(String id) async {
    final product = await one('products', id);
    final places = Map<String, int>.from(
      product['heldLocationQuantities'] as Map? ?? const {},
    );
    final sum = places.values.fold(0, (all, n) => all + n);
    if ((product['heldQuantity'] ?? 0) != sum) {
      throw StateError('$id says ${product['heldQuantity']} aside, not $sum');
    }
    final lines = [
      for (final hold in (await col('stockHolds').get()).docs)
        if (StockHoldModel.fromMap(hold.data(), hold.id) case final line
            when line.productId == id &&
                line.status != StockHoldStatus.released &&
                line.status != StockHoldStatus.consumed)
          line.remainingQuantity,
    ].fold(0, (all, n) => all + n);
    if (lines != sum) throw StateError('$id: $lines on slips, $sum aside');
    return places;
  }

  Future<double> cost(String id) async =>
      ((await one('products', id))['costPrice'] as num).toDouble();

  /// Every line of the stock history: `+10 oil at Godown, BILL #B-1`.
  Future<List<String>> history() async {
    final rows = (await col('transactions').orderBy('date').get()).docs;
    return [
      for (final row in rows.map((d) => d.data()))
        '${switch (row['type']) {
              'stock_in' => '+',
              'stock_out' => '-',
              _ => '${row['type']} ',
            }}${row['quantity']} ${row['productId']} at ${row['location']}, '
            '${row['reason']}',
    ];
  }

  static InvoiceItem line(
    String id,
    int quantity,
    double price, {
    double tax = 0,
    double discount = 0,
    String place = '',
  }) => InvoiceItem(
    productId: id,
    productName: id,
    quantity: quantity,
    unitPrice: price,
    taxRate: tax,
    discountPercent: discount,
    location: place,
  );

  /// A supplier's paper, or with [customer] a bill of the shop.
  static InvoiceModel paper(
    List<InvoiceItem> items, {
    String number = 'B-1',
    String supplier = 'gupta',
    String customer = '',
    String order = '',
    String promise = '',
    bool gstInside = false,
    double billDiscount = 0,
    DateTime? on,
    InvoiceStatus status = InvoiceStatus.sent,
  }) {
    final net =
        items.fold(0.0, (all, line) => all + line.lineTaxable) - billDiscount;
    final tax = gstInside
        ? items.fold(
            0.0,
            (all, l) =>
                all + l.lineTaxable - l.lineTaxable / (1 + l.taxRate / 100),
          )
        : items.fold(0.0, (all, line) => all + line.lineTax);
    final total = gstInside ? net : net + tax;
    final now = on ?? DateTime.now();
    return InvoiceModel(
      id: '',
      invoiceType: customer.isEmpty ? InvoiceType.purchase : InvoiceType.sales,
      invoiceNumber: number,
      customerId: customer,
      customerName: customer,
      vendorId: customer.isEmpty ? supplier : '',
      vendorName: customer.isEmpty ? '$supplier ji' : '',
      status: status,
      items: items,
      taxEnabled: tax > 0,
      taxInclusive: gstInside,
      subtotal: items.fold(0.0, (all, line) => all + line.lineSubtotal),
      invoiceDiscount: billDiscount,
      totalDiscount: billDiscount,
      totalTax: tax,
      grandTotal: total,
      amountDue: total,
      invoiceDate: now,
      dueDate: now,
      linkedPurchaseOrderId: order,
      linkedSalesOrderId: promise,
      createdBy: 'u1',
      createdByName: 'Ravi',
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Saves [bill] as the form does, and gives its id, or null.
  Future<String?> save(
    InvoiceModel bill, {
    String place = 'Shop',
    bool costsHaveGst = false,
    bool mayMoveStock = true,
    bool orderAlong = false,
    bool isNew = true,
  }) => billing.addInvoice(
    bill,
    userId: 'u1',
    userName: 'Ravi',
    defaultLocation: place,
    costsHaveGst: costsHaveGst,
    mayMoveStock: mayMoveStock,
    autoCreateStandalonePurchaseOrder: orderAlong,
    prefix: bill.isPurchase ? 'BILL' : 'INV',
    isNew: isNew,
  );

  Future<bool> cancel(
    String id, {
    String place = 'Shop',
    bool leaveGoods = false,
    bool mayMoveStock = true,
    bool mayKeepAside = true,
  }) => billing.markAsCancelled(
    id,
    userId: 'u2',
    userName: 'Asha',
    defaultLocation: place,
    leaveGoods: leaveGoods,
    mayMoveStock: mayMoveStock,
    mayKeepAside: mayKeepAside,
  );

  // --- Orders of customers ---------------------------------------------------

  /// A customer orders [goods], and they are kept aside. Gives the order's id.
  Future<String> promise(
    Map<String, int> goods, {
    double price = 120,
    double? cost,
    SOStatus status = SOStatus.confirmed,
    String place = 'Shop',
  }) async {
    final now = DateTime.now();
    final id = await promises.addOrder(
      SalesOrderModel(
        id: '',
        customerId: 'mehta',
        customerName: 'Mehta',
        status: status,
        items: [
          for (final MapEntry(key: id, value: n) in goods.entries)
            SOItem(
              productId: id,
              productName: id,
              quantity: n,
              unitPrice: price,
              unitCostAtSale: cost,
            ),
        ],
        createdBy: 'u1',
        createdByName: 'Ravi',
        createdAt: now,
        updatedAt: now,
      ),
      defaultLocation: place,
    );
    if (id == null) throw StateError('${promises.errorMessage}');
    return id;
  }

  /// Sends [many] by the line of order [id], without a bill.
  Future<void> send(
    String id,
    Map<int, int> many, {
    String place = 'Shop',
  }) async {
    final sent = await promises.dispatchOrderItems(
      order: await promised(id),
      dispatchByItemIndex: many,
      userId: 'u1',
      userName: 'Ravi',
      location: place,
      db: data,
    );
    if (!sent) throw StateError('${promises.errorMessage}');
  }

  Future<SalesOrderModel> promised(String id) async =>
      SalesOrderModel.fromMap(await one('salesOrders', id), id);

  /// The profit and the sales of all days, as the reports say them.
  Future<ShopReport> report() async => ShopReport.of(
    range: ReportRange.of(ReportPreset.all, now: DateTime.now()),
    invoices: [
      for (final doc in (await col('invoices').get()).docs)
        InvoiceModel.fromMap(doc.data(), doc.id),
    ],
    transactions: [
      for (final doc in (await col('transactions').get()).docs)
        StockTransactionModel.fromMap(doc.data(), doc.id),
    ],
    products: [
      for (final doc in (await col('products').get()).docs)
        ProductModel.fromMap(doc.data(), doc.id),
    ],
  );

  Future<InvoiceModel> bill(String id) async =>
      InvoiceModel.fromMap(await one('invoices', id), id);

  /// Asks a supplier for goods, and gives the order's id.
  Future<String> ask(
    Map<String, int> goods, {
    double price = 100,
    String supplier = 'gupta',
    POStatus status = POStatus.sent,
    DateTime? on,
  }) async {
    final now = on ?? DateTime.now().subtract(const Duration(days: 2));
    final id = await orders.addOrder(
      PurchaseOrderModel(
        id: '',
        vendorId: supplier,
        vendorName: '$supplier ji',
        status: status,
        items: [
          for (final MapEntry(key: id, value: n) in goods.entries)
            POItem(
              productId: id,
              productName: id,
              quantity: n,
              unitPrice: price,
            ),
        ],
        expectedDate: now.add(const Duration(days: 7)),
        createdAt: now,
        updatedAt: now,
      ),
    );
    return id!;
  }

  Future<PurchaseOrderModel> order(String id) async =>
      PurchaseOrderModel.fromMap(await one('purchaseOrders', id), id);

  /// Takes in [came], by the line of the order.
  Future<bool> receive(
    String id,
    Map<int, int> came, {
    String place = 'Shop',
  }) async => orders.receiveOrder(
    po: await order(id),
    userId: 'u1',
    userName: 'Ravi',
    location: place,
    receivedByItemIndex: came,
  );
}
