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

typedef BillScanFn = Future<BillScanResult> Function({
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
  BillScanService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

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
      final response = await _client.post(
        url,
        headers: await AiBackend.headers(),
        body: jsonEncode({
          'file_base64': base64Encode(bytes),
          'mime_type': mimeType,
          'filename': filename,
        }),
      );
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
    } catch (e) {
      debugPrint('Bill scan failed: $e');
      throw BillScanException('Could not reach the bill scanner.');
    }
  }

  Future<BillCommitResult> commit(BillScanResult bill) async {
    final url = Uri.parse('${AiBackend.baseUrl}/api/bills/commit');
    try {
      final response = await _client.post(
        url,
        headers: await AiBackend.headers(),
        body: jsonEncode({
          'supplier_name': bill.supplierName,
          'bill_number': bill.billNumber,
          'bill_date': bill.billDate,
          'lines': bill.lines.map((l) => l.toCommitJson()).toList(),
        }),
      );
      final decoded = _decode(response.body);
      if (response.statusCode != 200) {
        throw BillScanException(
          _messageFrom(decoded) ??
              'Could not add this bill to stock (${response.statusCode}).',
          code: _codeFrom(decoded),
        );
      }
      return BillCommitResult(
        success: decoded['success'] == true,
        added: (decoded['added'] as num?)?.toInt() ?? 0,
        message: '${decoded['message'] ?? ''}',
      );
    } on BillScanException {
      rethrow;
    } catch (e) {
      debugPrint('Bill commit failed: $e');
      throw BillScanException('Could not reach the assistant service.');
    }
  }

  Map<String, dynamic> _decode(String body) {
    if (body.isEmpty) return {};
    final parsed = jsonDecode(body);
    if (parsed is Map<String, dynamic>) return parsed;
    if (parsed is Map) return Map<String, dynamic>.from(parsed);
    return {};
  }

  String? _messageFrom(Map<String, dynamic> decoded) {
    final detail = decoded['detail'];
    if (detail is Map && detail['message'] != null) {
      return '${detail['message']}';
    }
    if (detail is String) return detail;
    if (decoded['message'] != null) return '${decoded['message']}';
    return null;
  }

  String? _codeFrom(Map<String, dynamic> decoded) {
    final detail = decoded['detail'];
    if (detail is Map && detail['error'] != null) return '${detail['error']}';
    return decoded['error'] as String?;
  }
}
