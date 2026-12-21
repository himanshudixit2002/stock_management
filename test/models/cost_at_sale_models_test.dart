import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/models/stock_transaction_model.dart';

void main() {
  group('SOItem unitCostAtSale', () {
    test('round-trips a present cost, including genuine zero', () {
      final item = SOItem(
        productId: 'p1',
        quantity: 2,
        unitPrice: 50,
        unitCostAtSale: 0,
      );
      final restored = SOItem.fromMap(item.toMap());
      expect(restored.unitCostAtSale, 0);
      expect(item.toMap()['unitCostAtSale'], 0);
    });

    test('legacy maps without the field deserialize as null, not zero', () {
      final restored = SOItem.fromMap({
        'productId': 'p1',
        'quantity': 1,
        'unitPrice': 20,
      });
      expect(restored.unitCostAtSale, isNull);
      expect(restored.toMap().containsKey('unitCostAtSale'), isFalse);
    });

    test('copyWith keeps a frozen cost unless a new one is given', () {
      final item = SOItem(productId: 'p1', quantity: 1, unitCostAtSale: 12.5);
      expect(item.copyWith(quantity: 3).unitCostAtSale, 12.5);
      expect(item.copyWith(unitCostAtSale: 9).unitCostAtSale, 9);
    });
  });

  group('InvoiceItem unitCostAtSale', () {
    test('round-trips a present cost, including genuine zero', () {
      final item = InvoiceItem(
        productId: 'p1',
        quantity: 4,
        unitPrice: 30,
        unitCostAtSale: 7.25,
      );
      final restored = InvoiceItem.fromMap(item.toMap());
      expect(restored.unitCostAtSale, 7.25);

      final zero = InvoiceItem.fromMap({
        'productId': 'p1',
        'quantity': 1,
        'unitPrice': 10,
        'unitCostAtSale': 0,
      });
      expect(zero.unitCostAtSale, 0);
    });

    test('legacy maps without the field deserialize as null, not zero', () {
      final restored = InvoiceItem.fromMap({
        'productId': 'p1',
        'quantity': 1,
        'unitPrice': 20,
      });
      expect(restored.unitCostAtSale, isNull);
      expect(restored.toMap().containsKey('unitCostAtSale'), isFalse);
    });

    test('copyWith preserves cost-at-sale', () {
      final item = InvoiceItem(
        productId: 'p1',
        quantity: 1,
        unitCostAtSale: 4,
      );
      expect(item.copyWith(quantity: 2).unitCostAtSale, 4);
    });
  });

  group('StockTransactionModel unitCostAtSale', () {
    StockTransactionModel row({double? cost}) => StockTransactionModel(
      id: 't1',
      productId: 'p1',
      type: TransactionType.stockOut,
      quantity: 3,
      userId: 'u1',
      date: DateTime(2026, 3, 1),
      unitCostAtSale: cost,
    );

    test('round-trips a present cost, including genuine zero', () {
      final restored = StockTransactionModel.fromMap(row(cost: 0).toMap(), 't1');
      expect(restored.unitCostAtSale, 0);
    });

    test('legacy maps without the field deserialize as null, not zero', () {
      final restored = StockTransactionModel.fromMap({
        'productId': 'p1',
        'type': 'stock_out',
        'quantity': 3,
        'userId': 'u1',
      }, 't1');
      expect(restored.unitCostAtSale, isNull);
      expect(row().toMap().containsKey('unitCostAtSale'), isFalse);
    });

    test('copyWith preserves cost-at-sale', () {
      expect(row(cost: 8).copyWith(quantity: 1).unitCostAtSale, 8);
    });
  });
}
