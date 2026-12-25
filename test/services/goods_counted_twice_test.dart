import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';
import 'package:stock_management/services/data_health_service.dart';

import '../helpers/book_shop.dart';

/// Shops that made a bill from an order of which a part had come, before that
/// was repaired, have goods in their stock that never existed.
void main() {
  final day = DateTime(2026, 11, 2, 10);
  final order = PurchaseOrderModel(
    id: 'abcdefgh',
    vendorId: 'gupta',
    vendorName: 'Gupta ji',
    status: POStatus.received,
    items: [POItem(productId: 'oil', quantity: 10, receivedQuantity: 10)],
    expectedDate: day,
    createdAt: day,
    updatedAt: day,
  );
  final bill = BookShop.paper(
    [BookShop.line('oil', 8, 100)],
    order: 'abcdefgh',
    number: 'BILL-0004',
    on: day,
  ).copyWith(id: 'b1', stockDeducted: true);

  StockTransactionModel row(
    String reason,
    int n, {
    int after = 0,
    TransactionType type = TransactionType.stockIn,
  }) => StockTransactionModel(
    id: reason,
    productId: 'oil',
    type: type,
    quantity: n,
    reason: reason,
    userId: 'u1',
    date: day.add(Duration(hours: after)),
  );

  List<DataHealthFinding> look(
    List<StockTransactionModel> history, {
    InvoiceModel? of,
    PurchaseOrderModel? from,
  }) => const DataHealthService()
      .scan(
        products: const [],
        holds: const [],
        salesOrders: const [],
        invoices: [of ?? bill],
        purchaseOrders: [from ?? order],
        history: history,
      )
      .firstWhere((check) => check.id == 'goods_counted_twice')
      .findings;

  final twice = [row('PO #abcdef', 8), row('BILL #BILL-0004', 8, after: 1)];

  test('finds goods that came with the order and with its bill', () {
    final found = look(twice).single;
    expect(found.entityId, 'oil');
    expect(found.detail, contains('8 came in'));
    expect(found.detail, contains('BILL-0004'));
  });

  test('a bill for the rest that came later is no mistake', () {
    expect(look([row('BILL #BILL-0004', 8)]), isEmpty);
    expect(look([row('PO #abcdef', 8)]), isEmpty);
    expect(look([row('PO #zzzzzz', 8), row('BILL #BILL-0004', 8)]), isEmpty);
  });

  test('leaves out what was counted since', () {
    final count = row('Count', 3, after: 5, type: TransactionType.adjustment);
    expect(look([...twice, count]), isEmpty);
    final before = row('Count', 3, after: -5, type: TransactionType.adjustment);
    expect(look([...twice, before]), hasLength(1));
  });

  test('leaves out cancelled bills and orders made along with them', () {
    expect(
      look(twice, of: bill.copyWith(status: InvoiceStatus.cancelled)),
      isEmpty,
    );
    expect(look(twice, from: order.copyWith(originInvoiceId: 'b1')), isEmpty);
  });
}
