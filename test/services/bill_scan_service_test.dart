import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_management/models/bill_scan_model.dart';
import 'package:stock_management/services/bill_scan_service.dart';

Future<Map<String, String>> _fakeHeaders() async => const {
  'Content-Type': 'application/json',
  'x-company-id': 'company-test',
};

void main() {
  test(
    'commit sends idempotency_key and parses FastAPI detail error body',
    () async {
      Map<String, dynamic>? capturedBody;
      final client = MockClient((req) async {
        capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'detail': {
              'error': 'partial_failure',
              'message': '1 line failed',
              'added': 1,
              'results': [
                {'line_id': 'l1', 'ok': true},
                {'line_id': 'l2', 'ok': false},
              ],
            },
          }),
          409,
          headers: {'content-type': 'application/json'},
        );
      });

      final scan = BillScanResult(
        supplierName: 'Metro',
        billNumber: 'INV-1',
        billDate: '2026-12-20',
        totalAmount: 100,
        lines: [
          BillScanLine(
            lineId: 'l1',
            rawName: 'Tea',
            qty: 2,
            unit: 'pcs',
            buyRate: 50,
            status: BillLineStatus.matched,
          ),
        ],
      );

      final result = await BillScanService(
        client: client,
        headers: _fakeHeaders,
      ).commit(scan);
      expect(capturedBody?['idempotency_key'], scan.idempotencyKey);
      expect(scan.idempotencyKey, isNotEmpty);
      expect(result.success, isFalse);
      expect(result.added, 1);
      expect(result.message, '1 line failed');
      expect(result.error, 'partial_failure');
      expect(result.results, hasLength(2));
    },
  );

  test(
    'scan handles non-JSON gateway error body without FormatException',
    () async {
      final client = MockClient(
        (_) async => http.Response('<html>502</html>', 502),
      );
      expect(
        () => BillScanService(
          client: client,
          headers: _fakeHeaders,
        ).scan(bytes: base64Decode('AQID'), mimeType: 'image/jpeg'),
        throwsA(
          isA<BillScanException>().having(
            (e) => e.message,
            'message',
            contains('502'),
          ),
        ),
      );
    },
  );
}
