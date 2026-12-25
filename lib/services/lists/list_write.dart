/// What a list does to the shop, handed from the page to the saver.
///
/// Apart from the reader and the planner, so that the start of the app does not
/// have to load those.
library;

/// What one line does to one thing in the shop, ready to be saved.
class ListWrite {
  const ListWrite({
    this.productId = '',
    required this.name,
    this.make = const {},
    this.set = const {},
    this.fill = const {},
    this.add = const {},
    this.count,
    this.unit = '',
  });

  /// A new one gets it when the list is written down.
  final String productId;
  final String name;

  /// All fields of a new one, but its stock.
  final Map<String, Object?> make;

  /// Fields that get the value of the list.
  final Map<String, Object?> set;

  /// Fields that get it only while they are empty.
  final Map<String, Object?> fill;

  /// Pieces that came in, by place.
  final Map<String, int> add;

  /// What is there now, by place. Under an empty name: in all places together.
  final Map<String, int>? count;

  /// The unit [add] and [count] are in. When somebody has changed the unit of
  /// the thing since, they are not used.
  final String unit;

  bool get isNew => make.isNotEmpty;
  bool get isEmpty =>
      !isNew && set.isEmpty && fill.isEmpty && add.isEmpty && count == null;

  Map<String, Object?> toJson() => {
    if (productId.isNotEmpty) 'id': productId,
    'n': name,
    if (make.isNotEmpty) 'make': make,
    if (set.isNotEmpty) 'set': set,
    if (fill.isNotEmpty) 'fill': fill,
    if (add.isNotEmpty) 'add': add,
    'count': ?count,
    if (unit.isNotEmpty) 'u': unit,
  };

  factory ListWrite.fromJson(Map<String, dynamic> json) {
    Map<String, Object?> map(String key) => {
      ...?(json[key] as Map?)?.cast<String, Object?>(),
    };
    Map<String, int>? counts(String key) =>
        (json[key] as Map?)?.map((k, v) => MapEntry('$k', (v as num).toInt()));
    return ListWrite(
      productId: '${json['id'] ?? ''}',
      name: '${json['n'] ?? ''}',
      make: map('make'),
      set: map('set'),
      fill: map('fill'),
      add: counts('add') ?? const {},
      count: counts('count'),
      unit: '${json['u'] ?? ''}',
    );
  }
}

/// Everything a list brings.
class ListOrder {
  const ListOrder({
    required this.count,
    this.categories = const [],
    this.suppliers = const [],
    this.companies = const [],
    this.sizes = const [],
    this.names = const {},
    required this.mainPlace,
    required this.goods,
  });

  /// Things that change or are new.
  final int count;

  /// Names that have to be made first.
  final List<String> categories;
  final List<String> suppliers;

  /// Names the new goods carry, for the lists to choose from.
  final List<String> companies;
  final List<String> sizes;

  /// What somebody has said about names: things of the shop, by what they are
  /// called in the list. The next list does not ask again.
  final Map<String, String> names;
  final String mainPlace;

  /// The goods, once the new shelves and suppliers have their ids.
  final List<ListWrite> Function({
    required Map<String, String> categories,
    required Map<String, String> suppliers,
  })
  goods;
}
