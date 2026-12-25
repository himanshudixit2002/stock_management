import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/bill_scan_model.dart';

void main() {
  test('a row as the server sends it', () {
    final bill = BillScanResult.fromJson({
      'supplier_name': 'OM SAI AGENCIES',
      'bill_number': 'OSA-7',
      'bill_date': '2026-12-18',
      'total_amount': 365,
      'gst_in_price': true,
      'already_added': '2026-12-18',
      'lines': [
        {
          'line_id': 'line-1',
          'raw_name': 'KURKURE MM',
          'qty': 48,
          'unit': 'pcs',
          'buy_rate': 7.6,
          'status': 'ambiguous',
          'low_confidence_qty': true,
          'said_qty': 2,
          'said_unit': 'BOX',
          'amount': 364.8,
          'mrp': 10,
          'gst_percent': 5,
          'note': 'Going by the price, this is 48 pcs. Please check.',
          'candidates': [
            {'product_id': 'small', 'name': '40g', 'qty': 48, 'buy_rate': 7.6},
            {'product_id': 'large', 'name': '85g', 'qty': 24, 'buy_rate': 15.2},
          ],
          'new_item': {
            'name': 'KURKURE MM',
            'qty': 2,
            'unit': 'box',
            'buy_rate': 182.4,
          },
        },
      ],
    });
    expect((bill.supplierName, bill.billNumber), ('OM SAI AGENCIES', 'OSA-7'));
    expect((bill.totalAmount, bill.gstInPrice), (365, true));
    expect(bill.alreadyAdded, DateTime(2026, 12, 18));
    final line = bill.lines.single;
    expect(line.status, BillLineStatus.ambiguous);
    expect((line.qty, line.buyRate, line.lowConfidenceQty), (48, 7.6, true));
    expect((line.saidQty, line.saidUnit), (2, 'BOX'));
    expect((line.printedAmount, line.mrp, line.gstPercent), (364.8, 10, 5));
    expect(line.candidates.map((c) => (c.productId, c.qty, c.buyRate)), [
      ('small', 48, 7.6),
      ('large', 24, 15.2),
    ]);
    expect((line.newItem!.qty, line.newItem!.unit), (2, 'box'));
  });

  test('a reply from an older server says none of the new things', () {
    final bill = BillScanResult.fromJson({
      'supplier_name': 'Metro',
      'lines': [
        {'line_id': '1', 'raw_name': 'Tea', 'qty': 2, 'status': 'unmatched'},
        'nonsense',
      ],
    });
    expect((bill.alreadyAdded, bill.gstInPrice), (null, null));
    final line = bill.lines.single;
    expect((line.qty, line.unit, line.saidQty), (2, 'pcs', null));
    expect(line.candidates, isEmpty);
    expect((line.newItem, line.note), (null, ''));
  });

  test('an answer with nothing in it is an empty bill, and no crash', () {
    final bill = BillScanResult.fromJson(const {});
    expect((bill.supplierName, bill.totalAmount), ('', 0));
    expect(bill.lines, isEmpty);
  });
}
