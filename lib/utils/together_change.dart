import 'dart:math' as math;

import '../models/category_model.dart';
import '../models/product_model.dart';
import '../models/unit_conversion_rule.dart';
import '../models/vendor_model.dart';
import '../services/change_book.dart';
import '../services/stock_plan.dart';
import '../services/unit_conversion_planner.dart';

/// What happens to one product.
class TogetherLine {
  const TogetherLine({
    this.fields = const {},
    this.words = const [],
    this.warns = '',
    this.keeps = '',
  });

  /// What is written, only where it differs from now. Empty leaves it alone.
  final Map<String, Object?> fields;

  /// What it was and what it will be: `("Snacks", "Biscuits")`.
  final List<(String before, String after)> words;

  /// Something that comes along and has to be known before.
  final String warns;

  /// Why something that was asked for stays as it is.
  final String keeps;

  bool get changes => fields.isNotEmpty;
}

/// The same new facts for many products: another kind, company or supplier, and
/// a low stock limit.
class TogetherChange {
  const TogetherChange({
    this.category,
    this.company,
    this.subCategory,
    this.supplier,
    this.limit,
    this.days,
    this.plan,
    this.rules = const [],
  });

  final CategoryModel? category;
  final String? company;
  final String? subCategory;
  final VendorModel? supplier;

  /// One limit for all.
  final int? limit;

  /// In place of [limit]: as much for each as goes in so many days, by [plan].
  final int? days;
  final StockPlan? plan;

  /// The shop's rules for what is in a box. A product that moves to another kind
  /// follows the rule of that kind.
  final List<UnitConversionRule> rules;

  bool get isEmpty =>
      category == null &&
      company == null &&
      subCategory == null &&
      supplier == null &&
      limit == null &&
      days == null;

  /// The limit that is enough for [days], or null when nobody can say: it does
  /// not sell, or it is too new to know.
  static int? enoughFor(ProductPlan? line, int days) =>
      line == null || !line.sells || line.daysKnown < settled
      ? null
      // A tenth of a piece is noise: 21.05 is 21, not 22.
      : math.max(1, (line.perDay * days - .1).ceil());

  /// Days a product has to be known for before its sales say anything.
  static const int settled = 14;

  TogetherLine of(ProductModel p) {
    final fields = <String, Object?>{};
    final words = <(String, String)>[];
    void put(
      String field,
      Object? now,
      Object? next, [
      String? was,
      String? is_,
    ]) {
      if (ChangeBook.sameValue(now, next)) return;
      fields[field] = next;
      if (is_ != null) words.add((was!.isEmpty ? 'none' : was, is_));
    }

    if (category case final kind?) {
      put('categoryId', p.categoryId, kind.id, p.categoryName, kind.name);
      put('categoryName', p.categoryName, kind.name);
    }
    if (company case final company?) {
      put('company', p.company, company, p.company, company);
    }
    if (subCategory case final sub?) put('size', p.size, sub, p.size, sub);
    if (supplier case final supplier?) {
      put(
        'preferredVendorId',
        p.preferredVendorId,
        supplier.id,
        p.preferredVendorName,
        supplier.name,
      );
      put('preferredVendorName', p.preferredVendorName, supplier.name);
    }

    var keeps = '';
    var next = limit;
    if (days case final days?) {
      final line = plan?[p.id];
      next = enoughFor(line, days);
      if (next == null) {
        keeps = line != null && line.daysKnown < settled
            ? 'Too new to say. Its limit stays ${p.lowStockThreshold}'
            : 'Does not sell now. Its limit stays ${p.lowStockThreshold}';
      }
    }
    if (next != null) {
      put(
        'lowStockThreshold',
        p.lowStockThreshold,
        next,
        'limit ${p.lowStockThreshold}',
        '$next',
      );
    }

    var warns = '';
    if (fields.keys.any(const {'categoryId', 'company', 'size'}.contains)) {
      final moved = p.copyWith(
        categoryId: fields['categoryId'] as String?,
        company: fields['company'] as String?,
        size: fields['size'] as String?,
      );
      final change = planUnitChange(
        moved,
        resolveUnitConversionFor(rules, moved),
      );
      if (change.kind == UnitChangeKind.repack) {
        final rule = change.rule!;
        // Its box changes with the kind, and nobody was told.
        warns = p.hasPackUnit
            ? 'Its ${p.packUnit} changes too: from ${p.unitsPerPack} to '
                  '${rule.unitsPerPack} ${rule.baseUnit}'
            : 'It comes by the ${rule.packUnit} of ${rule.unitsPerPack} then';
        fields.addAll({
          for (final MapEntry(:key, :value) in repackFields(rule).entries)
            if (!ChangeBook.sameValue(value, p.toMap()[key])) key: value,
        });
      } else if (change.kind == UnitChangeKind.convertStock) {
        // Counting it anew needs a look at open bills first. Settings does that.
        warns =
            'It is counted in ${p.baseUnit} still. Change that in Settings, '
            'Unit conversions';
      }
    }
    return TogetherLine(
      fields: fields,
      words: words,
      warns: warns,
      keeps: keeps,
    );
  }

  /// How it stands in the list of what was changed.
  String get title => [
    if (category case final category?) 'category ${category.name}',
    if (company case final company?) 'company $company',
    if (subCategory case final sub?) 'size or type $sub',
    if (supplier case final supplier?) 'supplier ${supplier.name}',
    if (limit case final limit?) 'low stock limit $limit',
    if (days case final days?) 'low stock limit for $days days',
  ].join(', ').replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase());
}
