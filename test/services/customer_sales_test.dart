import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/services/customer_sales.dart';

final _day = DateTime(2026, 12, 24);

InvoiceModel _bill(
  double total, {
  String customer = 'asha',
  InvoiceType type = InvoiceType.sales,
  InvoiceStatus status = InvoiceStatus.paid,
}) => InvoiceModel(
  id: '$customer$total${type.name}',
  invoiceNumber: 'INV',
  invoiceType: type,
  customerId: customer,
  status: status,
  grandTotal: total,
  invoiceDate: _day,
  dueDate: _day,
  createdAt: _day,
  updatedAt: _day,
);

SalesOrderModel _order(double total, SOStatus status) => SalesOrderModel(
  id: '$total',
  customerId: 'asha',
  status: status,
  totalAmount: total,
  createdAt: _day,
  updatedAt: _day,
);

void main() {
  test('adds up what was billed, less what came back', () {
    final all = CustomerSales.fromBills([
      _bill(500),
      _bill(250, status: InvoiceStatus.partiallyPaid),
      _bill(100, type: InvoiceType.creditNote),
      _bill(90, customer: 'ravi'),
    ]);
    expect(all['asha']!.times, 2);
    expect(all['asha']!.bought, 650);
    expect(all['ravi']!.bought, 90);
  });

  test('counts no draft, cancelled bill, challan or walk-in', () {
    expect(
      CustomerSales.fromBills([
        _bill(500, status: InvoiceStatus.draft),
        _bill(500, status: InvoiceStatus.cancelled),
        _bill(500, type: InvoiceType.deliveryChallan),
        _bill(500, type: InvoiceType.proforma),
        _bill(500, type: InvoiceType.purchase),
        _bill(500, customer: ''),
      ]),
      isEmpty,
    );
  });

  test('goes by orders in a shop that makes no bills', () {
    final all = CustomerSales.fromOrders([
      _order(300, SOStatus.delivered),
      _order(200, SOStatus.confirmed),
      _order(900, SOStatus.draft),
      _order(900, SOStatus.cancelled),
    ]);
    expect(all['asha']!.times, 2);
    expect(all['asha']!.bought, 500);
  });
}
