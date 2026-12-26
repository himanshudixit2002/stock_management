import 'dart:convert';

import '../models/company_model.dart';
import '../utils/date_formats.dart';
import '../utils/json_timestamps.dart';
import 'super_admin_service.dart';

/// Everything one company has, as one file: its own document and every record
/// under it, as they are stored. The keys of its helpers stay in the shop.
abstract final class CompanyBackup {
  /// Reads it, a few collections at a time. [onProgress] hears how many records
  /// there are so far.
  static Future<Map<String, Object?>> read(
    SuperAdminService service,
    CompanyModel company, {
    void Function(int records)? onProgress,
  }) async {
    const atOnce = 6;
    final all = SuperAdminService.shownCollections;
    final records = <String, Object?>{};
    var count = 0;
    for (var i = 0; i < all.length; i += atOnce) {
      await Future.wait([
        for (final collection in all.skip(i).take(atOnce))
          service.wholeCollection(company.id, collection).then((docs) {
            if (docs.isEmpty) return;
            records[collection.name] = documentToJson(docs);
            count += docs.length;
            onProgress?.call(count);
          }),
      ]);
    }
    return {
      'company': {
        'id': company.id,
        ...documentToJson(await service.companyDocument(company.id))!
            as Map<String, Object?>,
      },
      'madeAt': DateTime.now().toIso8601String(),
      'records': records,
    };
  }

  /// "Asha Stores 2026-12-26.json".
  static String fileName(CompanyModel company, [DateTime? day]) {
    final name = company.displayName
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return '${name.isEmpty ? company.id : name} '
        '${AppDates.isoDay.format(day ?? DateTime.now())}.json';
  }

  static List<int> bytes(Map<String, Object?> backup) =>
      utf8.encode(const JsonEncoder.withIndent(' ').convert(backup));
}
