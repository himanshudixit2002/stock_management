import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '../models/bill_scan_model.dart';
import 'ai_backend.dart';
import 'shop_scan/shop_media.dart' as media;

class BillScanException implements Exception {
  BillScanException(this.message, {this.code});
  final String message;
  final String? code;

  /// This device has had its AI for the month: `rag_backend/spending.py`.
  bool get isUsedUp => code == 'used_up';

  @override
  String toString() => message;
}

/// One photo of a bill, or a PDF of it.
class BillPage {
  const BillPage(this.bytes);

  final Uint8List bytes;

  /// By how it begins. What a file is called is often wrong.
  bool get isPdf =>
      bytes.length > 4 && String.fromCharCodes(bytes, 0, 4) == '%PDF';
}

/// Longest side of a photo of a bill. Small print needs more than a shelf does,
/// and more than this only costs upload time.
const int kBillPhotoSide = 2200;
const int kBillPhotoQuality = 80;

typedef BillScanFn = Future<BillScanResult> Function(List<BillPage> pages);

typedef BillCommitFn = Future<BillCommitResult> Function(BillScanResult bill);

/// Talks to `/api/bills/scan` and `/api/bills/commit`.
///
/// Scan never writes. Commit is a separate call the review screen makes only
/// after the shopkeeper taps Confirm.
class BillScanService {
  BillScanService({
    http.Client? client,
    Future<Map<String, String>> Function()? headers,
    Future<Uint8List> Function(Uint8List bytes, {int side})? shrink,
  }) : _client = client ?? http.Client(),
       _headers = headers ?? AiBackend.headers,
       _shrink = shrink ?? media.shrinkPhoto;

  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;

  /// Makes a photo small in a browser. On a phone the picker has done it.
  final Future<Uint8List> Function(Uint8List bytes, {int side}) _shrink;

  /// The most pages the server reads as one bill.
  static const int mostPages = 6;

  static const Duration scanTimeout = Duration(seconds: 90);
  static const Duration commitTimeout = Duration(seconds: 45);

  /// Reads [pages], which are one bill, in order.
  Future<BillScanResult> scan(List<BillPage> pages) async {
    try {
      final response = await _send(pages).timeout(scanTimeout);
      final decoded = _decode(response.bodyBytes);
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
      debugPrint('Bill scan failed: ${e.runtimeType}');
      throw BillScanException(
        'Could not send the bill. Check your internet and try again.',
      );
    }
  }

  /// As files, not as text inside JSON, which makes them a third larger.
  Future<http.Response> _send(List<BillPage> pages) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${AiBackend.baseUrl}/api/bills/scan'),
    );
    // The request writes its own content type, with the mark between files.
    request.headers.addAll({...await _headers()}..remove('Content-Type'));
    for (final (at, page) in pages.indexed) {
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          page.isPdf
              ? page.bytes
              : await _shrink(page.bytes, side: kBillPhotoSide),
          filename: 'page-${at + 1}',
        ),
      );
    }
    return http.Response.fromStream(await _client.send(request));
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
              'printed_supplier': bill.printedSupplier,
              'bill_number': bill.billNumber,
              'bill_date': bill.billDate,
              'idempotency_key': bill.idempotencyKey,
              'lines': bill.lines.map((l) => l.toCommitJson()).toList(),
            }),
          )
          .timeout(commitTimeout);
      final decoded = _decode(response.bodyBytes);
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
      debugPrint('Bill commit failed: ${e.runtimeType}');
      throw BillScanException('Could not reach the assistant service.');
    }
  }

  /// As UTF-8 whatever the reply says it is, or Hindi names come out as noise.
  Map<String, dynamic> _decode(Uint8List body) {
    try {
      final parsed = jsonDecode(utf8.decode(body));
      return parsed is Map<String, dynamic> ? parsed : {};
    } on FormatException {
      return {};
    }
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
