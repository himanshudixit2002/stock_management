import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/audit_log_model.dart';
import '../models/commission_plan_model.dart';
import '../utils/parse_helpers.dart';
import 'change_book.dart';

/// What moving goods from shelf to shelf does beside the goods themselves: a
/// category that is made, renamed or cleared away, a name on one of the shop's
/// lists.
class Beside {
  const Beside({
    this.make = const {},
    this.change = const {},
    this.clear = const {},
    this.addNames = const {},
    this.dropNames = const {},
    this.settings = const {},
  });

  /// Categories to make, by id.
  final Map<String, Map<String, Object?>> make;

  /// Fields to change on categories, by id.
  final Map<String, Map<String, Object?>> change;

  /// Ids of categories to clear away.
  final Set<String> clear;

  /// Names to put on a list and to take off one: `{'companies': ['Tata']}`.
  final Map<String, List<String>> addNames;
  final Map<String, List<String>> dropNames;

  /// Whole values of the shop's settings.
  final Map<String, Object?> settings;

  bool get isEmpty =>
      make.isEmpty &&
      change.isEmpty &&
      clear.isEmpty &&
      addNames.isEmpty &&
      dropNames.isEmpty &&
      settings.isEmpty;

  /// The field of a product that a list of names is for.
  static const _fieldOf = {'companies': 'company', 'sizes': 'size'};
}

/// How it went: the goods, and how many shelves were to go and stay, because
/// something stands on them again.
typedef ShelvesChanged = ({String id, ChangeOutcome goods, int stillInUse});

/// Changes goods together with the shelves they stand on, and brings both back.
///
/// The goods go through [ChangeBook]. What is done beside them is kept next to
/// it in the audit log (`beside_change_…`, without a time, so the audit page
/// never loads it).
///
/// New shelves are made before the goods move, and old ones cleared away after,
/// when nothing stands on them any more. Cut off in between, a shop has one
/// shelf too many, and no product without one. The same change once more, with
/// the same id, goes on where it stopped.
class ShelfBook {
  ShelfBook({required this.companyId, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance,
      _book = ChangeBook(companyId: companyId, firestore: firestore);

  final String companyId;
  final FirebaseFirestore _db;
  final ChangeBook _book;

  /// The sort of change this is, in the list of changes.
  static const String kind = ChangeKind.shelf;
  static const _beside = 'beside_';

  /// How [ChangeBook] begins the line of a change that was put back.
  static const _back = 'Put back: ';

  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _db.collection('companies').doc(companyId).collection(name);
  DocumentReference<Map<String, dynamic>> get _shop =>
      _db.collection('companies').doc(companyId);

  String newId() => _book.newId();

  /// What sellers get for their sales, by shelf. Empty for somebody who may not
  /// see that, and without internet: it is only told beside a change.
  Future<List<CommissionPlanModel>> sellersPlans() async {
    try {
      final plans = await _col('commissionPlans').get();
      return [
        for (final doc in plans.docs)
          if (CommissionPlanModel.fromMap(doc.data(), doc.id) case final plan
              when plan.isActive)
            plan,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// The latest changes to shelves, the newest first. That one was put back is
  /// said at its own line, and has none of its own here.
  Future<List<ProductChange>> latest({int limit = 40}) async => [
    for (final change in await _book.latest(limit: limit))
      if (change.kind == kind && !change.title.startsWith(_back)) change,
  ];

  /// Gives the goods in [productIds] the [fields], and does [beside]. Where not
  /// all get the same, [fieldsOf] says what each one gets.
  Future<ShelvesChanged> change({
    required String title,
    Iterable<String> productIds = const [],
    Map<String, Object?> fields = const {},
    Map<String, Object?>? Function(String id, Map<String, dynamic> now)?
    fieldsOf,
    Beside beside = const Beside(),
    required String userId,
    required String userName,
    String? changeId,
    void Function(int done, int all)? onStep,
  }) async {
    final id = changeId ?? newId();
    if (!beside.isEmpty) await _open(id, beside, userId);
    var goods = ChangeOutcome(id: id);
    if (productIds.isNotEmpty) {
      goods = await _book.change(
        kind: kind,
        title: title,
        productIds: productIds,
        next: fieldsOf ?? (_, _) => fields,
        userId: userId,
        userName: userName,
        changeId: id,
        onStep: onStep,
      );
    }
    if (goods.changed.isEmpty && !beside.isEmpty) {
      await _write(id, title, userId, userName);
    }
    return (id: id, goods: goods, stillInUse: await _close(beside));
  }

  /// Gives the goods and the shelves of a change what they had before it, where
  /// nobody has changed them again since.
  Future<ShelvesChanged> putBack(
    String changeId, {
    required String userId,
    required String userName,
  }) async {
    final done = await _col('auditLogs').doc('$_beside$changeId').get();
    final beside = await _backwards(safeMap(done.data()));
    final id = newId();
    if (!beside.isEmpty) await _open(id, beside, userId);
    final goods = await _book.putBack(
      changeId,
      userId: userId,
      userName: userName,
    );
    if (goods.alreadyDone) return (id: id, goods: goods, stillInUse: 0);
    if (goods.id == null && !beside.isEmpty) {
      final line = await _col('auditLogs').doc(changeId).get();
      await _write(
        id,
        '$_back${safeString(line.data()?['entityName'])}',
        userId,
        userName,
      );
    } else if (goods.id case final other? when !beside.isEmpty) {
      // Its line stands under the id the goods were given.
      final own = await _col('auditLogs').doc('$_beside$id').get();
      await _col(
        'auditLogs',
      ).doc('$_beside$other').set({...?own.data(), 'of': other});
    }
    return (id: goods.id ?? id, goods: goods, stillInUse: await _close(beside));
  }

  /// What comes before the goods: remembers how it was, makes what is new. Once.
  Future<void> _open(
    String id,
    Beside beside,
    String userId,
  ) => _db.runTransaction<void>((txn) async {
    final note = _col('auditLogs').doc('$_beside$id');
    if ((await txn.get(note)).exists) return;
    final had = <String, Map<String, dynamic>?>{};
    for (final shelf in {...beside.change.keys, ...beside.clear}) {
      had[shelf] = (await txn.get(_col('categories').doc(shelf))).data();
    }
    final settings = beside.settings.isEmpty
        ? const <String, dynamic>{}
        : safeMap((await txn.get(_shop)).data()?['settings']);
    for (final MapEntry(key: shelf, value: data) in beside.make.entries) {
      txn.set(_col('categories').doc(shelf), {...data});
    }
    final now = Timestamp.now();
    for (final MapEntry(key: shelf, value: fields) in beside.change.entries) {
      if (had[shelf] == null) continue;
      txn.update(_col('categories').doc(shelf), {
        for (final MapEntry(:key, :value) in fields.entries)
          key: value ?? FieldValue.delete(),
        'updatedAt': now,
        'updatedBy': userId,
      });
    }
    if (beside.addNames.isNotEmpty) {
      txn.update(_shop, {
        for (final MapEntry(key: list, value: names) in beside.addNames.entries)
          'settings.$list': FieldValue.arrayUnion(names),
      });
    }
    txn.set(note, {
      'userId': userId,
      'of': id,
      'made': [...beside.make.keys],
      'changed': {
        for (final MapEntry(key: shelf, value: fields) in beside.change.entries)
          if (had[shelf] case final before?)
            shelf: {
              for (final MapEntry(:key, :value) in fields.entries)
                key: {'was': before[key], 'is': value},
            },
      },
      'cleared': {for (final shelf in beside.clear) shelf: ?had[shelf]},
      'added': beside.addNames,
      'dropped': beside.dropNames,
      'settings': {
        for (final MapEntry(:key, :value) in beside.settings.entries)
          key: {'was': settings[key], 'is': value},
      },
    });
  });

  /// The line for people, for a change in which no goods moved.
  Future<void> _write(
    String id,
    String title,
    String userId,
    String userName,
  ) async {
    final line = _col('auditLogs').doc(id);
    if ((await line.get()).exists) return;
    await line.set({
      ...AuditLogModel(
        id: id,
        action: ChangeBook.action,
        entityType: 'Product',
        entityId: id,
        entityName: title,
        userId: userId,
        userName: userName,
        changes: const {'kind': kind, 'count': 0},
        timestamp: DateTime.now(),
      ).toMap(),
      'change': id,
      'steps': 0,
    });
  }

  /// What comes after the goods: clears away what nothing stands on. Gives back
  /// how many had to stay.
  Future<int> _close(Beside beside) async {
    var stayed = 0;
    Future<bool> free(String field, String value) async => (await _col(
      'products',
    ).where(field, isEqualTo: value).limit(1).get()).docs.isEmpty;
    for (final shelf in beside.clear) {
      if (await free('categoryId', shelf)) {
        await _col('categories').doc(shelf).delete();
      } else {
        stayed++;
      }
    }
    final fields = <String, Object?>{};
    for (final MapEntry(key: list, value: names) in beside.dropNames.entries) {
      final gone = <String>[];
      for (final name in names) {
        final unused = await free(Beside._fieldOf[list] ?? list, name);
        unused ? gone.add(name) : stayed++;
      }
      if (gone.isNotEmpty) {
        fields['settings.$list'] = FieldValue.arrayRemove(gone);
      }
    }
    for (final MapEntry(:key, :value) in beside.settings.entries) {
      fields['settings.$key'] = value;
    }
    if (fields.isNotEmpty) await _shop.update(fields);
    return stayed;
  }

  /// The other way round of what [note] says was done.
  Future<Beside> _backwards(Map<String, dynamic> note) async {
    if (note.isEmpty) return const Beside();
    final make = <String, Map<String, Object?>>{};
    for (final MapEntry(key: shelf, value: had) in safeMap(
      note['cleared'],
    ).entries) {
      if (!(await _col('categories').doc(shelf).get()).exists) {
        make[shelf] = safeMap(had);
      }
    }
    final change = <String, Map<String, Object?>>{};
    for (final MapEntry(key: shelf, value: fields) in safeMap(
      note['changed'],
    ).entries) {
      final now = (await _col('categories').doc(shelf).get()).data();
      if (now == null) continue;
      final back = _undo(safeMap(fields), now);
      if (back.isNotEmpty) change[shelf] = back;
    }
    final kept = safeMap(note['settings']);
    final settings = kept.isEmpty
        ? const <String, Object?>{}
        : _undo(kept, safeMap((await _shop.get()).data()?['settings']));
    Map<String, List<String>> names(Object? lists) => {
      for (final MapEntry(key: list, value: names) in safeMap(lists).entries)
        if (names is List && names.isNotEmpty)
          list: [for (final name in names) '$name'],
    };
    final made = note['made'];
    return Beside(
      make: make,
      change: change,
      clear: {if (made is List) ...made.map((id) => '$id')},
      addNames: names(note['dropped']),
      dropNames: names(note['added']),
      settings: settings,
    );
  }

  /// What was there before, for the fields that still say what the change wrote.
  static Map<String, Object?> _undo(
    Map<String, dynamic> fields,
    Map<String, dynamic> now,
  ) => {
    for (final MapEntry(:key, :value) in fields.entries)
      if (ChangeBook.sameValue(now[key], safeMap(value)['is']))
        key: safeMap(value)['was'],
  };
}
