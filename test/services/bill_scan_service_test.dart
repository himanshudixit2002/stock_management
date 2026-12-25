import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

  test('the names on a bill are sent to be learned', () async {
    late http.Request sent;
    await _service((request) async {
      sent = request;
      return http.Response('{"kept": 1}', 200);
    }).rememberNames('OM SAI AGENCIES', {'KK SPCL 10/-': 'kk40'});
    expect(sent.url.path, '/api/bills/names');
    expect(jsonDecode(sent.body), {
      'supplier': 'OM SAI AGENCIES',
      'names': [
        {'printed': 'KK SPCL 10/-', 'product_id': 'kk40'},
      ],
    });
  });

  test('names that could not be learned stop nobody', () async {
    final service = _service((_) async => throw http.ClientException('none'));
    await service.rememberNames('S', {'KK': 'kk40'});
    // Nothing to learn, nothing to send.
    await _service((_) async => fail('nothing to say')).rememberNames('S', {});
  });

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
