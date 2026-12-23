import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/shop_scan_item.dart';
import '../ai_backend.dart';
import 'scan_merge.dart';

class ShopScanException implements Exception {
  const ShopScanException(this.message, {this.code = ''});

  final String message;
  final String code;

  /// This month's photos are used up; trying again will not help.
  bool get isLimit => code == 'monthly_limit';

  @override
  String toString() => message;
}

/// What came back for a few photos.
class ShopReading {
  const ShopReading({
    required this.items,
    this.problem = '',
    this.heard = '',
    this.photosLeft,
    this.monthlyPhotos,
  });

  final List<ShopScanItem> items;

  /// Why nothing was found: `blurry`, `dark`, `too_far`, `no_products`.
  final String problem;
  final String heard;
  final int? photosLeft;
  final int? monthlyPhotos;
}

/// What the shop already uses, so new products fit in beside the old ones.
class ShopContext {
  const ShopContext({
    this.shopType = '',
    this.categories = const [],
    this.units = const [],
  });

  final String shopType;
  final List<String> categories;
  final List<String> units;
}

/// Talks to `/api/products/scan`, which proposes products and saves nothing.
class ShopScanService {
  ShopScanService({
    http.Client? client,
    Future<Map<String, String>> Function()? headers,
  }) : _client = client ?? http.Client(),
       _headers = headers ?? AiBackend.headers;

  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;

  static const _timeout = Duration(seconds: 75);

  /// The sign-in token is fetched over the network too when it has run out,
  /// and on a weak signal that can wait for ever.
  static const _tokenTimeout = Duration(seconds: 15);

  Future<Map<String, String>> _signedHeaders() =>
      _headers().timeout(_tokenTimeout);

  Uri _url(String path) => Uri.parse('${AiBackend.baseUrl}$path');

  /// Starts the service, which sleeps when nobody uses it. Asking what is left
  /// this month does that and is worth knowing anyway.
  Future<({int left, int monthly})?> allowance() async {
    try {
      final reply = await _client
          .get(
            _url('/api/products/scan/allowance'),
            headers: await _signedHeaders(),
          )
          .timeout(const Duration(seconds: 20));
      final json = _decode(reply.bodyBytes);
      final left = json['photos_left'], monthly = json['monthly_photos'];
      return reply.statusCode == 200 && left is num && monthly is num
          ? (left: left.toInt(), monthly: monthly.toInt())
          : null;
    } catch (_) {
      return null;
    }
  }

  Future<ShopReading> read({
    required List<({String id, Uint8List bytes})> photos,
    Uint8List? sound,
    ShopContext context = const ShopContext(),
    required String Function() newId,
  }) async {
    final http.Response reply;
    try {
      reply = await _client
          .post(
            _url('/api/products/scan'),
            headers: await _signedHeaders(),
            body: jsonEncode({
              'photos': [
                for (final p in photos) {'data': base64Encode(p.bytes)},
              ],
              if (sound != null) 'audio': {'data': base64Encode(sound)},
              'shop_type': context.shopType,
              'categories': context.categories.take(60).toList(),
              'units': context.units.take(20).toList(),
            }),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const ShopScanException('', code: 'timeout');
    } catch (e) {
      debugPrint('Shop scan failed: ${e.runtimeType}');
      throw const ShopScanException('', code: 'offline');
    }

    final json = _decode(reply.bodyBytes);
    if (reply.statusCode != 200) {
      final detail = json['detail'];
      throw ShopScanException(
        detail is Map ? '${detail['message'] ?? ''}' : '',
        code: detail is Map
            ? '${detail['error'] ?? 'unavailable'}'
            : 'unavailable',
      );
    }
    final ids = [for (final p in photos) p.id];
    return ShopReading(
      items: [
        for (final item in json['items'] is List ? json['items'] as List : [])
          if (item is Map && '${item['name'] ?? ''}'.trim().isNotEmpty)
            checkedAgainstWords(
              ShopScanItem.fromReading(
                Map<String, dynamic>.from(item),
                id: newId(),
                photoIds: ids,
              ),
            ),
      ],
      problem: '${json['problem'] ?? ''}',
      heard: '${json['heard'] ?? ''}',
      photosLeft: (json['photos_left'] as num?)?.toInt(),
      monthlyPhotos: (json['monthly_photos'] as num?)?.toInt(),
    );
  }

  /// As UTF-8 whatever the reply's headers say. Without a charset in them the
  /// text would be read as Latin letters, and Hindi would come out as noise.
  static Map<String, dynamic> _decode(Uint8List body) {
    try {
      final parsed = jsonDecode(utf8.decode(body));
      return parsed is Map<String, dynamic> ? parsed : const {};
    } on FormatException {
      return const {};
    }
  }

  void dispose() => _client.close();
}

/// Products waiting to be checked, kept on this device between visits.
///
/// A shop gets busy. Forty products half checked must still be there after the
/// phone rang, the app was closed, or the battery ran out.
class ShopScanDraftStore {
  const ShopScanDraftStore();

  static String _key(String companyId) => 'shop_scan_draft_$companyId';

  Future<List<ShopScanItem>> load(String companyId) async {
    if (companyId.isEmpty) return const [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(companyId));
      final json = raw == null ? null : jsonDecode(raw);
      final items = json is Map ? json['items'] : null;
      return [
        for (final item in items is List ? items : const [])
          ?ShopScanItem.fromJson(item),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> save(String companyId, List<ShopScanItem> items) async {
    if (companyId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (items.isEmpty) {
        await prefs.remove(_key(companyId));
      } else {
        await prefs.setString(
          _key(companyId),
          jsonEncode({
            'v': 1,
            'items': [for (final i in items) i.toJson()],
          }),
        );
      }
    } catch (e) {
      debugPrint('Shop scan draft not saved: ${e.runtimeType}');
    }
  }
}
