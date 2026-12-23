import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/excel_service.dart';

void main() {
  const lines = [
    'Product Name,Category,Quantity,Description',
    'Assam Tea,Tea,20,"Loose leaf, 500g"',
    'Basmati Rice,Grains,8,',
  ];

  for (final MapEntry(key: name, value: eol) in const {
    'CRLF': '\r\n',
    'LF': '\n',
    'CR': '\r',
  }.entries) {
    test('CSV import reads every row of a $name file', () {
      final bytes = utf8.encode('${lines.join(eol)}$eol');
      final service = ExcelService();

      final products = service.parseCsvBytes(bytes).data;
      expect(products.map((p) => p['name']), ['Assam Tea', 'Basmati Rice']);
      expect(products.first['quantity'], 20);

      final table = service.readCsvTableBytes(bytes);
      expect(table.headers.first, 'Product Name');
      expect(table.rows, hasLength(2));
    });
  }
}
