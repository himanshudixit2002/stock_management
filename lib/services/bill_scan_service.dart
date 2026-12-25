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

/// Has a photo of a supplier's bill read. Scanning never writes: its lines are put on
/// the list of a delivery, for a person to look at.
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
  static const Duration namesTimeout = Duration(seconds: 20);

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

  /// Tells the server which product each printed name was, so that the next bill
  /// of [supplier] needs no choosing. Never fails: at worst it asks again.
  Future<void> rememberNames(
    String supplier,
    Map<String, String> productOf,
  ) async {
    if (productOf.isEmpty) return;
    try {
      await _client
          .post(
            Uri.parse('${AiBackend.baseUrl}/api/bills/names'),
            headers: await _headers(),
            body: jsonEncode({
              'supplier': supplier,
              'names': [
                for (final MapEntry(:key, :value) in productOf.entries)
                  {'printed': key, 'product_id': value},
              ],
            }),
          )
          .timeout(namesTimeout);
    } catch (e) {
      debugPrint('Bill names were not kept: ${e.runtimeType}');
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
