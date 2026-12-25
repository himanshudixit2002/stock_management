import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

/// The code people join a shop with.
///
/// It lies in two places: on the shop's own record, which says which code
/// counts, and in `joinCodeIndex`, which says which shop a code belongs to.
class ShopCodeService {
  ShopCodeService({FirebaseFirestore? firestore})
    : _injectedFirestore = firestore;

  final FirebaseFirestore? _injectedFirestore;

  FirebaseFirestore get _db => _injectedFirestore ?? FirebaseFirestore.instance;

  /// Letters and digits nobody mixes up: no I, O, 0 and 1.
  static const _signs = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  static String random() {
    final rng = Random.secure();
    return List.generate(6, (_) => _signs[rng.nextInt(_signs.length)]).join();
  }

  /// Reads what a new code for [companyId] needs, so that it can be written in
  /// one step with something else. Null when the shop has no code: then there is
  /// none to change.
  Future<CodeChange?> prepare(String companyId) async {
    final company = _db.collection('companies').doc(companyId);
    final data = (await company.get()).data();
    final old = (data?['permanentJoinCode'] as String?)?.trim() ?? '';
    if (old.isEmpty) return null;
    final index = _db.collection('joinCodeIndex');
    for (var attempt = 0; attempt < 40; attempt++) {
      final code = random();
      final entry = index.doc(code);
      if (code == old || (await entry.get()).exists) continue;
      final oldEntry = index.doc(old);
      return CodeChange._(
        code: code,
        company: company,
        entry: entry,
        companyName: (data?['companyName'] as String?)?.trim() ?? '',
        // One that is already gone cannot be deleted: the rules look at it.
        oldEntry: (await oldEntry.get()).exists ? oldEntry : null,
      );
    }
    throw Exception('Could not make a new code. Try again.');
  }

  /// A new code, at once. The old one lets nobody in any more.
  Future<String> change(String companyId) async {
    final next = await prepare(companyId);
    if (next == null) throw Exception('This shop has no code yet.');
    final batch = _db.batch();
    next.addTo(batch);
    await batch.commit();
    return next.code;
  }
}

/// A new code that is ready to be written.
class CodeChange {
  const CodeChange._({
    required this.code,
    required this.companyName,
    required DocumentReference<Map<String, dynamic>> company,
    required DocumentReference<Map<String, dynamic>> entry,
    DocumentReference<Map<String, dynamic>>? oldEntry,
  }) : _company = company,
       _entry = entry,
       _oldEntry = oldEntry;

  final String code;
  final String companyName;
  final DocumentReference<Map<String, dynamic>> _company;
  final DocumentReference<Map<String, dynamic>> _entry;
  final DocumentReference<Map<String, dynamic>>? _oldEntry;

  void addTo(WriteBatch batch) {
    batch
      ..set(_entry, {
        'companyId': _company.id,
        'companyName': companyName,
        'createdAt': FieldValue.serverTimestamp(),
      })
      ..update(_company, {'permanentJoinCode': code});
    if (_oldEntry case final old?) batch.delete(old);
  }
}
