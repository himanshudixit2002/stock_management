import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/invitation_model.dart';

/// Looks at an invitation and uses it up. Making them is the console's work
/// (`SuperAdminService`).
class InvitationService {
  InvitationService({FirebaseFirestore? firestore})
    : _injectedFirestore = firestore;

  final FirebaseFirestore? _injectedFirestore;

  FirebaseFirestore get _db => _injectedFirestore ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _doc(String code) =>
      _db.collection(Invitation.collection).doc(code);

  /// The invitation with this [code], or null when there is none. Throws when
  /// nobody answers. It asks the server: a copy on this device can be from before
  /// it was used.
  Future<Invitation?> find(String code) async {
    final snap = await _doc(code)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 12));
    final data = snap.data();
    return data == null ? null : Invitation.fromMap(data, code);
  }

  /// Takes one place of [code] for the shop [companyId], which opens in the same
  /// [step] and names the code in its field `invitation`. The rules want both or
  /// neither.
  void use(
    WriteBatch step, {
    required String code,
    required String companyId,
  }) => step.update(_doc(code), {
    'used': FieldValue.increment(1),
    'lastCompany': companyId,
    'lastUsedAt': FieldValue.serverTimestamp(),
  });
}
