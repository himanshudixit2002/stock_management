import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/parse_helpers.dart';

/// What a product sells for once its old packs are gone.
///
/// The new packs say ₹12, and twenty old ones with ₹10 on them are still on the
/// shelf. Nobody may ask more than the pack says, so the old price stays until
/// they are sold.
class NextPrice {
  const NextPrice({
    required this.selling,
    required this.mrp,
    required this.old,
    required this.since,
  });

  final double selling;

  /// What is printed on the new packs.
  final double mrp;

  /// How many old packs there were on the day of [since].
  final int old;
  final DateTime since;

  static const field = 'nextPrice';

  static NextPrice? from(Object? stored) {
    final map = safeMap(stored);
    final selling = safeDouble(map['sellingPrice']);
    return selling <= 0
        ? null
        : NextPrice(
            selling: selling,
            mrp: safeDouble(map['mrp']),
            old: safeInt(map['old']),
            since: safeTimestamp(map['since']),
          );
  }

  Map<String, Object?> toMap() => {
    'sellingPrice': selling,
    'mrp': mrp,
    'old': old,
    'since': Timestamp.fromDate(since),
  };
}
