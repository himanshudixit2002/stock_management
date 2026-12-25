import 'package:cloud_firestore/cloud_firestore.dart';

import 'unsent_changes.dart';

/// Writes down on which rack a shelf or a product stands.
///
/// One field of one document and no transaction, so it also works in a godown
/// without internet, and never touches a number of pieces.
class RackService {
  RackService({required this.companyId, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _db;

  /// An empty [rack] takes the note away.
  Future<bool> ofCategory(String id, String place, String rack, String by) =>
      _put('categories', id, place, rack, by);

  /// Only for a product that stands elsewhere than its shelf. An empty [rack]:
  /// it stands with its shelf.
  Future<bool> ofProduct(String id, String place, String rack, String by) =>
      _put('products', id, place, rack, by);

  Future<bool> _put(
    String kind,
    String id,
    String place,
    String rack,
    String by,
  ) {
    if (id.isEmpty || place.isEmpty) return Future.value(false);
    final doc = _db
        .collection('companies')
        .doc(companyId)
        .collection(kind)
        .doc(id);
    return UnsentChanges.instance.keep(
      doc
          .update({
            // A place may have a dot in its name: "Shop No. 2".
            FieldPath(['racks', place]): rack.isEmpty
                ? FieldValue.delete()
                : rack,
            'updatedAt': Timestamp.now(),
            'updatedBy': by,
          })
          .then((_) => true),
    );
  }
}
