import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';

enum StockTakeStatus { draft, inProgress, completed }

class StockTakeItem {
  final String productId;
  final String productName;
  final int expectedQty;

  /// How many were counted. Means something only when [counted]: nothing left on
  /// the shelf is a number too, and nobody has looked yet is none.
  final int countedQty;

  /// How many too many, or too few when below zero, when it was counted.
  final int variance;
  final String notes;

  /// Somebody wrote a number for this one.
  final bool counted;

  /// What the app had for this place at the moment of counting. What was sold or
  /// came in after that is no mistake of the count. Null for a number from before
  /// the app wrote this down.
  final int? stockThen;
  final DateTime? countedAt;
  final String countedBy;

  /// Counted without internet, so [stockThen] may be old: another phone could
  /// have sold some. Then the history says what was there at [countedAt].
  final bool offline;

  /// Where the difference goes, when the count was not for one place only.
  String get place => PlaceNames.now.of(_place);
  final String _place;

  /// What saving the count has added to the stock so far, to take it back with.
  final int written;

  /// True once this line's count has been written to stock.
  ///
  /// Completing a stock take applies each line in its own transaction, so a
  /// failure partway leaves some already applied. Without this marker the whole
  /// take stayed `inProgress` and a retry re-applied every earlier line — a
  /// three-item count where item 2 threw left item 1's −5 committed, and
  /// resubmitting took another 5 off, leaving the product short of the figure
  /// that had just been physically verified.
  final bool applied;

  StockTakeItem({
    required this.productId,
    this.productName = '',
    this.expectedQty = 0,
    this.countedQty = 0,
    this.variance = 0,
    this.notes = '',
    this.counted = false,
    this.stockThen,
    this.countedAt,
    this.countedBy = '',
    this.offline = false,
    String place = '',
    this.written = 0,
    this.applied = false,
  }) : _place = place;

  /// [done]: the count it belongs to is finished. The app used to save whatever
  /// nobody had counted as 0, so there every line has a number. In a count that
  /// goes on, 0 without a mark means not counted.
  factory StockTakeItem.fromMap(Map<String, dynamic> map, {bool done = false}) {
    final countedQty = safeInt(map['countedQty']);
    final applied = map['applied'] == true;
    return StockTakeItem(
      productId: safeString(map['productId']),
      productName: safeString(map['productName']),
      expectedQty: safeInt(map['expectedQty']),
      countedQty: countedQty,
      variance: safeInt(map['variance']),
      notes: safeString(map['notes']),
      counted: switch (map['counted']) {
        final bool counted => counted,
        _ => done || applied || countedQty > 0,
      },
      stockThen: map['stockThen'] is num ? safeInt(map['stockThen']) : null,
      countedAt: map['countedAt'] == null
          ? null
          : safeTimestamp(map['countedAt']),
      countedBy: safeString(map['countedBy']),
      offline: map['offline'] == true,
      place: safeString(map['place']),
      written: safeInt(map['written']),
      applied: applied,
    );
  }

  /// How many there should have been when it was counted.
  int get shouldBe => stockThen ?? expectedQty;

  /// How many too many, or too few when below zero. None before it is counted.
  int get difference => counted ? countedQty - shouldBe : 0;
  bool get isWrong => difference != 0;

  Map<String, dynamic> toMap() => {
    'productId': productId,
    'productName': productName,
    'expectedQty': expectedQty,
    'countedQty': countedQty,
    'variance': variance,
    'notes': notes,
    'applied': applied,
    'counted': counted,
    'stockThen': ?stockThen,
    if (countedAt case final at?) 'countedAt': Timestamp.fromDate(at),
    if (countedBy.isNotEmpty) 'countedBy': countedBy,
    if (offline) 'offline': true,
    if (place.isNotEmpty) 'place': place,
    if (written != 0) 'written': written,
  };

  /// With a number that was counted just now, against [stockThen].
  StockTakeItem withCount(
    int count, {
    required int stockThen,
    required DateTime at,
    String by = '',
    String place = '',
    bool offline = false,
  }) => StockTakeItem(
    productId: productId,
    productName: productName,
    expectedQty: expectedQty,
    countedQty: count,
    variance: count - stockThen,
    notes: notes,
    counted: true,
    stockThen: stockThen,
    countedAt: at,
    countedBy: by,
    offline: offline,
    place: place,
    written: written,
  );

  /// Not counted after all.
  StockTakeItem withoutCount() => StockTakeItem(
    productId: productId,
    productName: productName,
    expectedQty: expectedQty,
    notes: notes,
    place: place,
    written: written,
  );

  StockTakeItem copyWith({
    String? productId,
    String? productName,
    int? expectedQty,
    int? countedQty,
    int? variance,
    String? notes,
    bool? counted,
    int? stockThen,
    DateTime? countedAt,
    String? countedBy,
    bool? offline,
    String? place,
    int? written,
    bool? applied,
  }) {
    return StockTakeItem(
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      expectedQty: expectedQty ?? this.expectedQty,
      countedQty: countedQty ?? this.countedQty,
      variance: variance ?? this.variance,
      notes: notes ?? this.notes,
      counted: counted ?? this.counted,
      stockThen: stockThen ?? this.stockThen,
      countedAt: countedAt ?? this.countedAt,
      countedBy: countedBy ?? this.countedBy,
      offline: offline ?? this.offline,
      place: place ?? this.place,
      written: written ?? this.written,
      applied: applied ?? this.applied,
    );
  }
}

class StockTakeModel {
  final String id;
  final String name;
  final StockTakeStatus status;
  final String _place;

  /// The place that is counted, under the name it has today, or empty for the
  /// whole shop. A count that is done tells what was counted then.
  String get locationFilter =>
      isDone ? PlaceNames.now.said(_place) : PlaceNames.now.of(_place);
  final String categoryFilter;
  final String createdBy;
  final String createdByName;
  final DateTime startedAt;
  final DateTime? completedAt;
  final List<StockTakeItem> items;

  /// Who saved it. Often somebody else than who began it.
  final String completedByName;

  /// How often it was saved and taken back. Each time it is saved anew, its
  /// changes to the stock are new ones too.
  final int round;

  StockTakeModel({
    required this.id,
    required this.name,
    this.status = StockTakeStatus.draft,
    String locationFilter = '',
    this.categoryFilter = '',
    this.createdBy = '',
    this.createdByName = '',
    required this.startedAt,
    this.completedAt,
    this.items = const [],
    this.completedByName = '',
    this.round = 0,
  }) : _place = locationFilter;

  /// Where numbers land while people are counting, by product. Two phones can
  /// write into one count without one wiping out what the other wrote, and
  /// without internet too. [items] holds them all once the count is left or
  /// saved, for app versions that know nothing of this field.
  static const String typedField = 'typed';

  bool get isDone => status == StockTakeStatus.completed;

  /// The count somebody has begun and not saved, for a place that reminds of
  /// it: "Front shelf, 20 of 52 counted". Opens with `AppRoutes.stockTakeCount`
  /// and the count as its argument. One nobody touched for a month is forgotten.
  static ({StockTakeModel count, String words})? waiting(
    Iterable<StockTakeModel> counts, {
    DateTime? now,
  }) {
    final monthAgo = (now ?? DateTime.now()).subtract(const Duration(days: 30));
    StockTakeModel? last;
    for (final count in counts) {
      if (count.isDone || count.countedItems == 0) continue;
      if (count.startedAt.isBefore(monthAgo)) continue;
      if (last == null || count.startedAt.isAfter(last.startedAt)) last = count;
    }
    return last == null
        ? null
        : (
            count: last,
            words:
                '${last.name}, ${last.countedItems} of ${last.items.length} '
                'counted',
          );
  }

  int get countedItems => items.where((i) => i.counted).length;
  int get wrongItems => items.where((i) => i.isWrong).length;

  String get statusLabel => switch (status) {
    StockTakeStatus.draft => 'Draft',
    StockTakeStatus.inProgress => 'In Progress',
    StockTakeStatus.completed => 'Completed',
  };

  static StockTakeStatus _statusFromString(String s) => switch (s) {
    'inProgress' => StockTakeStatus.inProgress,
    'completed' => StockTakeStatus.completed,
    _ => StockTakeStatus.draft,
  };

  static String _statusToString(StockTakeStatus s) => switch (s) {
    StockTakeStatus.draft => 'draft',
    StockTakeStatus.inProgress => 'inProgress',
    StockTakeStatus.completed => 'completed',
  };

  factory StockTakeModel.fromMap(Map<String, dynamic> map, String docId) {
    final status = _statusFromString(safeString(map['status'], 'draft'));
    final done = status == StockTakeStatus.completed;
    final items = [
      if (map['items'] case final List<dynamic> all)
        for (final item in all)
          if (item is Map) StockTakeItem.fromMap(safeMap(item), done: done),
    ];
    if (!done) {
      final typed = {
        for (final MapEntry(:key, :value) in safeMap(map[typedField]).entries)
          key: StockTakeItem.fromMap(safeMap(value)),
      };
      for (final (i, item) in items.indexed) {
        if (typed.remove(item.productId) case final newer?) items[i] = newer;
      }
      // Found on the shelf, and not on the list.
      items.addAll(typed.values.where((i) => i.productId.isNotEmpty));
    }
    return StockTakeModel(
      id: docId,
      name: safeString(map['name']),
      status: status,
      locationFilter: safeString(map['locationFilter']),
      categoryFilter: safeString(map['categoryFilter']),
      createdBy: safeString(map['createdBy']),
      createdByName: safeString(map['createdByName']),
      startedAt: safeTimestamp(map['startedAt']),
      completedAt: map['completedAt'] != null
          ? safeTimestamp(map['completedAt'])
          : null,
      items: items,
      completedByName: safeString(map['completedByName']),
      round: safeInt(map['round']),
    );
  }

  Map<String, dynamic> toMap() => {
    'name': name,
    'status': _statusToString(status),
    'locationFilter': locationFilter,
    'categoryFilter': categoryFilter,
    'createdBy': createdBy,
    'createdByName': createdByName,
    'startedAt': Timestamp.fromDate(startedAt),
    if (completedAt != null) 'completedAt': Timestamp.fromDate(completedAt!),
    'items': items.map((e) => e.toMap()).toList(),
    if (completedByName.isNotEmpty) 'completedByName': completedByName,
    if (round != 0) 'round': round,
  };

  StockTakeModel copyWith({
    String? id,
    String? name,
    StockTakeStatus? status,
    String? locationFilter,
    String? categoryFilter,
    String? createdBy,
    String? createdByName,
    DateTime? startedAt,
    DateTime? completedAt,
    List<StockTakeItem>? items,
    String? completedByName,
    int? round,
  }) {
    return StockTakeModel(
      id: id ?? this.id,
      name: name ?? this.name,
      status: status ?? this.status,
      locationFilter: locationFilter ?? this.locationFilter,
      categoryFilter: categoryFilter ?? this.categoryFilter,
      createdBy: createdBy ?? this.createdBy,
      createdByName: createdByName ?? this.createdByName,
      startedAt: startedAt ?? this.startedAt,
      completedAt: completedAt ?? this.completedAt,
      items: items ?? this.items,
      completedByName: completedByName ?? this.completedByName,
      round: round ?? this.round,
    );
  }
}
