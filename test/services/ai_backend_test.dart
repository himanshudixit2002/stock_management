import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/ai_backend.dart';

void main() {
  test('signs in to the assistant with the standard header', () {
    expect(AiBackend.headersFor('shop1', 'abc'), {
      'Content-Type': 'application/json',
      'x-company-id': 'shop1',
      'Authorization': 'Bearer abc',
    });
    expect(
      AiBackend.headersFor('shop1', null).containsKey('Authorization'),
      isFalse,
    );
    expect(
      AiBackend.headersFor('shop1', 'abc', deviceId: 'phone1')['x-device-id'],
      'phone1',
    );
  });

  test('sends only headers the server lets a browser send', () {
    final server = File('rag_backend/main.py').readAsStringSync();
    final listed = RegExp(
      r'allow_headers=\[([^\]]*)\]',
    ).firstMatch(server)![1]!;
    final allowed = RegExp(
      '"([^"]+)"',
    ).allMatches(listed).map((m) => m[1]!.toLowerCase()).toSet();
    final sent = AiBackend.headersFor(
      'shop1',
      'abc',
      deviceId: 'phone1',
    ).keys.map((k) => k.toLowerCase());
    expect(allowed, containsAll(sent));
  });
}
