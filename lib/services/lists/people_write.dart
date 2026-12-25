/// What a list of people does to the shop, handed from the page to the saver.
///
/// Apart from the reader, so that the start of the app does not have to load it.
library;

/// What a list does to one person, ready to be saved.
class PersonWrite {
  const PersonWrite({
    this.id = '',
    required this.name,
    this.phone = '',
    required this.supplier,
    this.make = const {},
    this.fill = const {},
    this.set = const {},
    this.old,
  });

  /// A new one gets it when the list is written down.
  final String id;
  final String name;
  final String phone;

  /// Somebody the shop buys from, and no customer.
  final bool supplier;

  /// All that is known of a new one.
  final Map<String, Object?> make;

  /// Fields of a known one that get this while they are empty.
  final Map<String, Object?> fill;

  /// Fields of a known one that somebody has changed in a file of ours.
  final Map<String, Object?> set;

  /// What stood in the old book, as the khata keeps it: above nought a customer
  /// owes the shop, and the shop owes a supplier. Null when the list says none.
  final double? old;

  bool get isNew => make.isNotEmpty;
  bool get isEmpty => !isNew && fill.isEmpty && set.isEmpty && old == null;

  Map<String, Object?> toJson() => {
    if (id.isNotEmpty) 'id': id,
    'n': name,
    if (phone.isNotEmpty) 'p': phone,
    if (supplier) 's': true,
    if (make.isNotEmpty) 'make': make,
    if (fill.isNotEmpty) 'fill': fill,
    if (set.isNotEmpty) 'set': set,
    'old': ?old,
  };

  factory PersonWrite.fromJson(Map<String, dynamic> json) => PersonWrite(
    id: '${json['id'] ?? ''}',
    name: '${json['n'] ?? ''}',
    phone: '${json['p'] ?? ''}',
    supplier: json['s'] == true,
    make: {...?(json['make'] as Map?)?.cast<String, Object?>()},
    fill: {...?(json['fill'] as Map?)?.cast<String, Object?>()},
    set: {...?(json['set'] as Map?)?.cast<String, Object?>()},
    old: (json['old'] as num?)?.toDouble(),
  );
}
