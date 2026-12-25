import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/parse_helpers.dart';

/// What a list was about.
enum ListAbout {
  /// Goods of the shop.
  goods,

  /// The prices of a supplier. Stored as `rates`.
  rates,

  /// Customers or suppliers, with what stood in the old book.
  people,
}

/// A list somebody brought into the shop: a file, or a text that was pasted.
///
/// On the page it lies there as a tied bundle with a paper slip: what it was,
/// when, how much, who. It can be untied, and then its goods go out again.
class BroughtList {
  const BroughtList({
    required this.id,
    required this.title,
    required this.at,
    this.about = ListAbout.goods,
    this.byId = '',
    this.byName = '',
    this.count = 0,
    this.fresh = 0,
    this.parts = 0,
    this.done = 0,
    this.doneCount = 0,
    this.back = 0,
    this.backAt,
    this.backByName = '',
    this.stayed = 0,
    this.mark = '',
    this.mainPlace = '',
    this.made = const BroughtNames(),
    this.supplierId = '',
    this.supplierName = '',
    this.gstInside,
    this.layout = '',
    this.columns = const {},
    this.changes = const [],
  });

  final String id;
  final ListAbout about;

  /// "Stock Dec.xlsx"
  final String title;
  final DateTime at;
  final String byId;
  final String byName;

  /// Things in it, and how many of them were new.
  final int count;
  final int fresh;

  /// It goes in part by part. [done] of [parts] went through, with [doneCount]
  /// things.
  final int parts;
  final int done;
  final int doneCount;

  /// Parts that were taken back.
  final int back;
  final DateTime? backAt;
  final String backByName;

  /// Things that stayed when it was taken back, because somebody had sold or
  /// changed them since.
  final int stayed;

  /// The same for the same rows, whatever the file is called.
  final String mark;

  /// Where goods went that the list had no place for.
  final String mainPlace;

  /// What was made for it beside the goods.
  final BroughtNames made;

  /// Only for the prices of a supplier: whose they are, and whether GST is in
  /// them, so that the next list of theirs asks nothing.
  final String supplierId;
  final String supplierName;
  final bool? gstInside;

  /// The headings of the file. The next one of the same supplier has them too.
  final String layout;

  /// What a person said about a heading of theirs, by the heading.
  final Map<String, String> columns;

  /// What it did to the prices, as it stands in the book of changes.
  final List<String> changes;

  bool get isRates => about == ListAbout.rates;

  /// Not all of it is in the shop.
  bool get stopped => back == 0 && done < parts;
  bool get isBack => isRates ? back > 0 : done > 0 && back >= done;

  /// Taking back stopped half way.
  bool get backStopped => back > 0 && back < done;

  factory BroughtList.fromMap(Map<String, dynamic> map, String id) {
    final backAt = map['backAt'];
    return BroughtList(
      id: id,
      about:
          ListAbout.values.asNameMap()[safeString(map['about'])] ??
          ListAbout.goods,
      title: safeString(map['title']),
      at: safeTimestamp(map['at']),
      byId: safeString(map['by']),
      byName: safeString(map['byName']),
      count: safeInt(map['count']),
      fresh: safeInt(map['fresh']),
      parts: safeInt(map['parts']),
      done: safeInt(map['done']),
      doneCount: safeInt(map['doneCount']),
      back: safeInt(map['back']),
      backAt: backAt == null ? null : safeTimestamp(backAt),
      backByName: safeString(map['backByName']),
      stayed: safeInt(map['stayed']),
      mark: safeString(map['mark']),
      mainPlace: safeString(map['mainPlace']),
      made: BroughtNames.fromMap(map['made']),
      supplierId: safeString(map['supplierId']),
      supplierName: safeString(map['supplierName']),
      gstInside: map['gstInside'] is bool ? map['gstInside'] as bool : null,
      layout: safeString(map['layout']),
      columns: {
        for (final MapEntry(:key, :value) in safeMap(map['columns']).entries)
          key: safeString(value),
      },
      changes: [
        for (final id in (map['changes'] as List?) ?? const []) safeString(id),
      ],
    );
  }

  Map<String, dynamic> toMap() => {
    if (about != ListAbout.goods) 'about': about.name,
    'title': title,
    'at': Timestamp.fromDate(at),
    'by': byId,
    'byName': byName,
    'count': count,
    'fresh': fresh,
    'parts': parts,
    'done': done,
    'doneCount': doneCount,
    'back': back,
    'stayed': stayed,
    'mark': mark,
    'mainPlace': mainPlace,
    'made': made.toMap(),
    if (supplierId.isNotEmpty) 'supplierId': supplierId,
    if (supplierName.isNotEmpty) 'supplierName': supplierName,
    'gstInside': ?gstInside,
    if (layout.isNotEmpty) 'layout': layout,
    if (columns.isNotEmpty) 'columns': columns,
    if (changes.isNotEmpty) 'changes': changes,
  };
}

/// Names that came into the shop with a list, so that they can go again when
/// nothing uses them.
class BroughtNames {
  const BroughtNames({
    this.categories = const {},
    this.suppliers = const {},
    this.companies = const [],
    this.places = const [],
    this.sizes = const [],
  });

  /// Names by id.
  final Map<String, String> categories;
  final Map<String, String> suppliers;
  final List<String> companies;
  final List<String> places;
  final List<String> sizes;

  factory BroughtNames.fromMap(Object? raw) {
    final map = safeMap(raw);
    Map<String, String> named(String key) => {
      for (final MapEntry(key: id, value: name) in safeMap(map[key]).entries)
        id: safeString(name),
    };
    List<String> list(String key) => [
      for (final name in (map[key] as List?) ?? const []) safeString(name),
    ];
    return BroughtNames(
      categories: named('categories'),
      suppliers: named('suppliers'),
      companies: list('companies'),
      places: list('places'),
      sizes: list('sizes'),
    );
  }

  Map<String, dynamic> toMap() => {
    if (categories.isNotEmpty) 'categories': categories,
    if (suppliers.isNotEmpty) 'suppliers': suppliers,
    if (companies.isNotEmpty) 'companies': companies,
    if (places.isNotEmpty) 'places': places,
    if (sizes.isNotEmpty) 'sizes': sizes,
  };
}
