import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '../models/bill_scan_model.dart';
import 'ai_backend.dart';

class BillScanException implements Exception {
  BillScanException(this.message, {this.code});
  final String message;
  final String? code;
  @override
  String toString() => message;
}

typedef BillScanFn =
    Future<BillScanResult> Function({
      required Uint8List bytes,
      required String mimeType,
      String filename,
    });

typedef BillCommitFn = Future<BillCommitResult> Function(BillScanResult bill);

/// Talks to `/api/bills/scan` and `/api/bills/commit`.
///
/// Scan never writes. Commit is a separate call the review screen makes only
/// after the shopkeeper taps Confirm.
class BillScanService {
  BillScanService({
    http.Client? client,
    Future<Map<String, String>> Function()? headers,
  }) : _client = client ?? http.Client(),
       _headers = headers ?? AiBackend.headers;

  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;

  static const Duration scanTimeout = Duration(seconds: 90);
  static const Duration commitTimeout = Duration(seconds: 45);

  static String mimeForFilename(String name, {String fallback = 'image/jpeg'}) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.heic')) return 'image/heic';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    return fallback;
  }

  Future<BillScanResult> scan({
    required Uint8List bytes,
    required String mimeType,
    String filename = 'bill.jpg',
  }) async {
    final url = Uri.parse('${AiBackend.baseUrl}/api/bills/scan');
    try {
      final response = await _client
          .post(
            url,
            headers: await _headers(),
            body: jsonEncode({
              'file_base64': base64Encode(bytes),
              'mime_type': mimeType,
              'filename': filename,
            }),
          )
          .timeout(scanTimeout);
      final decoded = _decode(response.body);
      if (response.statusCode != 200) {
        throw BillScanException(
          _messageFrom(decoded) ??
              'Could not read this bill (${response.statusCode}).',
          code: _codeFrom(decoded),
        );
      }
      return BillScanResult.fromJson(decoded);
    } on BillScanException {
      rethrow;
    } on TimeoutException {
      throw BillScanException('Reading the bill took too long. Try again.');
    } catch (e) {
      debugPrint('Bill scan failed: $e');
      throw BillScanException('Could not reach the bill scanner.');
    }
  }

  Future<BillCommitResult> commit(BillScanResult bill) async {
    final url = Uri.parse('${AiBackend.baseUrl}/api/bills/commit');
    try {
      final response = await _client
          .post(
            url,
            headers: await _headers(),
            body: jsonEncode({
              'supplier_name': bill.supplierName,
              'bill_number': bill.billNumber,
              'bill_date': bill.billDate,
              'idempotency_key': bill.idempotencyKey,
              'lines': bill.lines.map((l) => l.toCommitJson()).toList(),
            }),
          )
          .timeout(commitTimeout);
      final decoded = _decode(response.body);
      final detail = decoded['detail'] is Map
          ? Map<String, dynamic>.from(decoded['detail'] as Map)
          : null;
      final added =
          (decoded['added'] as num?)?.toInt() ??
          (detail?['added'] as num?)?.toInt() ??
          0;
      final rawResults = (decoded['results'] ?? detail?['results']) as List?;
      final results =
          rawResults
              ?.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          const <Map<String, dynamic>>[];
      if (response.statusCode != 200) {
        final msg =
            _messageFrom(decoded) ??
            'Could not add this bill to stock (${response.statusCode}).';
        return BillCommitResult(
          success: false,
          added: added,
          message: msg,
          error: _codeFrom(decoded) ?? msg,
          results: results,
        );
      }
      return BillCommitResult(
        success: decoded['success'] == true,
        added: added,
        message: '${decoded['message'] ?? detail?['message'] ?? ''}',
        error: (decoded['error'] ?? detail?['error'])?.toString(),
        results: results,
      );
    } on BillScanException {
      rethrow;
    } on TimeoutException {
      throw BillScanException(
        'It took too long. Check your stock before you try again.',
      );
    } catch (e) {
      debugPrint('Bill commit failed: $e');
      throw BillScanException('Could not reach the assistant service.');
    }
  }

  Map<String, dynamic> _decode(String body) {
    if (body.isEmpty) return {};
    try {
      final parsed = jsonDecode(body);
      if (parsed is Map<String, dynamic>) return parsed;
      if (parsed is Map) return Map<String, dynamic>.from(parsed);
    } on FormatException {
      return {};
    }
    return {};
  }

  String? _messageFrom(Map<String, dynamic> decoded) {
    final detail = decoded['detail'];
    if (detail is Map) {
      if (detail['message'] != null && '${detail['message']}'.isNotEmpty) {
        return '${detail['message']}';
      }
      if (detail['error'] != null && '${detail['error']}'.isNotEmpty) {
        return '${detail['error']}';
      }
    }
    if (detail is String && detail.isNotEmpty) return detail;
    if (decoded['message'] != null && '${decoded['message']}'.isNotEmpty) {
      return '${decoded['message']}';
    }
    if (decoded['error'] != null && '${decoded['error']}'.isNotEmpty) {
      return '${decoded['error']}';
    }
    return null;
  }

  String? _codeFrom(Map<String, dynamic> decoded) {
    final detail = decoded['detail'];
    if (detail is Map && detail['error'] != null) return '${detail['error']}';
    return decoded['error'] as String?;
  }
}
