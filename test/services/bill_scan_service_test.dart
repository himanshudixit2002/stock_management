import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_management/models/bill_scan_model.dart';
import 'package:stock_management/services/bill_scan_service.dart';

Future<Map<String, String>> _fakeHeaders() async => const {
  'Content-Type': 'application/json',
  'x-company-id': 'company-test',
};

final _photo = Uint8List.fromList([0xff, 0xd8, 0xff, 1, 2, 3]);
final _pdf = Uint8List.fromList(utf8.encode('%PDF-1.7 bill'));

BillScanService _service(
  Future<http.Response> Function(http.Request request) answer, {
  List<int>? shrunk,
}) => BillScanService(
  client: MockClient(answer),
  headers: _fakeHeaders,
  shrink: (bytes, {int side = 0}) async {
    shrunk?.add(side);
    return Uint8List.fromList(utf8.encode('small photo'));
  },
);

void main() {
  test('pages go as files, in order, and photos are made small', () async {
    late http.Request sent;
    final shrunk = <int>[];
    final result = await _service((request) async {
      sent = request;
      // Without a charset, as the server sends it.
      return http.Response.bytes(
        utf8.encode(jsonEncode({'supplier_name': 'श्री गणेश', 'lines': []})),
        200,
        headers: {'content-type': 'application/json'},
      );
    }, shrunk: shrunk).scan([BillPage(_photo), BillPage(_pdf)]);

    expect(result.supplierName, 'श्री गणेश');
    expect(sent.url.path, '/api/bills/scan');
    expect(
      sent.headers['content-type'],
      startsWith('multipart/form-data; boundary='),
    );
    expect(sent.headers['x-company-id'], 'company-test');
    final body = utf8.decode(sent.bodyBytes);
    expect('name="file"'.allMatches(body), hasLength(2));
    expect(body.indexOf('small photo'), lessThan(body.indexOf('%PDF-1.7')));
    // A PDF is sent as it is.
    expect(shrunk, [kBillPhotoSide]);
  });

  test('what the server says about a bad photo is passed on', () {
    expect(
      _service(
        (_) async => http.Response(
          jsonEncode({
            'detail': {'error': 'unreadable', 'message': 'It is too dark.'},
          }),
          422,
        ),
      ).scan([BillPage(_photo)]),
      throwsA(
        isA<BillScanException>()
            .having((e) => e.message, 'message', 'It is too dark.')
            .having((e) => e.code, 'code', 'unreadable'),
      ),
    );
  });

  test('no internet is said in words that help', () {
    expect(
      _service(
        (_) async => throw http.ClientException('Failed host lookup'),
      ).scan([BillPage(_photo)]),
      throwsA(
        isA<BillScanException>().having(
          (e) => e.message,
          'message',
          contains('Check your internet'),
        ),
      ),
    );
  });

  test(
    'the name on the bill goes along when the owner wrote another',
    () async {
      late Map<String, dynamic> sent;
      final bill = BillScanResult(
        supplierName: 'OM SAI AGENCIES',
        billNumber: '7',
        billDate: '',
        totalAmount: 0,
        lines: [],
      )..supplierName = 'Sai uncle';
      await _service((request) async {
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{"success": true, "added": 0}', 200);
      }).commit(bill);
      expect(sent['supplier_name'], 'Sai uncle');
      expect(sent['printed_supplier'], 'OM SAI AGENCIES');
    },
  );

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
        ).scan([BillPage(_photo)]),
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
