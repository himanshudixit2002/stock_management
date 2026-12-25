import 'dart:convert';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../models/audit_log_model.dart';
import '../../models/brought_list.dart';
import '../../models/khata_model.dart';
import '../../utils/khata.dart' show planOldBalance, toPaise;
import '../../utils/parse_helpers.dart';
import '../change_book.dart';
import '../khata_service.dart';
import 'list_saver.dart' show ListOutcome, ListProgress, ListSaveException;
import 'people_write.dart';

/// How somebody who came with a list goes out again, by what the person who takes
/// it back may do.
enum WayOut {
  delete,

  /// Out of the lists, and found again by their name.
  hide,
  stay,
}

/// Puts the people of a list into the shop, with what stood open in the old
/// book, and takes them out again.
///
/// As with goods, the whole list is written down first and then goes in part by
/// part, each in one transaction. So nobody comes in twice and no balance is
/// added twice, when the internet goes in the middle, the button is pressed
/// again, or another phone carries on.
///
/// Taking back removes only what nobody has touched since. Somebody who paid a
/// part of the old balance meanwhile stays, and so does their money.
class PeopleSaver {
  PeopleSaver({
    required this.companyId,
    FirebaseFirestore? firestore,
    KhataService? khata,
  }) : _db = firestore ?? FirebaseFirestore.instance,
       _khata =
           khata ?? KhataService(companyId: companyId, firestore: firestore);

  final String companyId;
  final FirebaseFirestore _db;
  final KhataService _khata;

  /// People in one transaction. Each may need three writes: themselves, their
  /// khata, and a line that says who wrote the balance.
  static const int perPart = 60;

  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _db.collection('companies').doc(companyId).collection(name);
  CollectionReference<Map<String, dynamic>> get _lists => _col('imports');
  DocumentReference<Map<String, dynamic>> _part(String list, int number) =>
      _lists.doc(list).collection('parts').doc('$number');
  DocumentReference<Map<String, dynamic>> _person(
    String id, {
    required bool supplier,
  }) => _col(supplier ? 'vendors' : 'customers').doc(id);

  static KhataParty _party(String id, PersonWrite who) => KhataParty(
    id: id,
    name: who.name,
    phone: who.phone,
    side: who.supplier ? KhataSide.supplier : KhataSide.customer,
  );

  /// Writes the list down. Nothing in the shop changes by it.
  Future<BroughtList> begin({
    required String id,
    required String title,
    required List<PersonWrite> writes,
    required String mark,
    required String userId,
    required String userName,
  }) async {
    final there = (await _lists.doc(id).get()).data();
    if (there != null) return BroughtList.fromMap(there, id);
    final parts = (writes.length / perPart).ceil();
    var number = 0;
    for (var i = 0; i < parts; i++) {
      final some = writes.skip(i * perPart).take(perPart).toList();
      await _part(id, i).set({
        'by': userId,
        'count': some.length,
        'lines': jsonEncode([
          for (final write in some)
            // The id follows from the list: put in twice, it is the same person.
            {...write.toJson(), if (write.isNew) 'id': '${id}_${number++}'},
        ]),
      });
    }
    final list = BroughtList(
      id: id,
      about: ListAbout.people,
      title: title,
      at: DateTime.now(),
      byId: userId,
      byName: userName,
      count: writes.length,
      fresh: number,
      parts: parts,
      mark: mark,
    );
    final batch = _db.batch()
      ..set(_lists.doc(id), list.toMap())
      ..set(
        _col('auditLogs').doc(),
        _log('list_brought', list, userId, userName, {
          'new': list.fresh,
          'known': list.count - list.fresh,
        }),
      );
    await batch.commit();
    return list;
  }

  static Map<String, dynamic> _log(
    String action,
    BroughtList list,
    String userId,
    String userName,
    Map<String, Object?> changes,
  ) => AuditLogModel(
    id: '',
    action: action,
    entityType: 'List',
    entityId: list.id,
    entityName: list.title,
    userId: userId,
    userName: userName,
    changes: changes,
    timestamp: DateTime.now(),
  ).toMap();

  /// Puts in what is not in yet. Can be called again at any time.
  Future<ListOutcome> run(
    BroughtList list, {
    required String userId,
    required String userName,
    ListProgress? onStep,
  }) async {
    var all = const ListOutcome();
    var people = 0;
    for (var i = 0; i < list.parts; i++) {
      final (outcome, count) = await _bring(list, i, userId, userName);
      all += outcome;
      people += count;
      onStep?.call(people, list.count);
    }
    return all;
  }

  Future<(ListOutcome, int)> _bring(
    BroughtList list,
    int number,
    String userId,
    String userName,
  ) => _db.runTransaction((txn) async {
    final part = (await txn.get(_part(list.id, number))).data();
    if (part == null) {
      throw const ListSaveException(
        'A part of this list is missing. Bring the file again.',
      );
    }
    final count = safeInt(part['count']);
    if (part['back'] != null) return (const ListOutcome(), 0);
    if (part['done'] != null) return (_outcomeOf(part), count);
    final lines = [
      for (final line in jsonDecode(safeString(part['lines'])) as List)
        PersonWrite.fromJson(Map<String, dynamic>.from(line as Map)),
    ];
    final known = [
      for (final line in lines)
        if (!line.isNew) line,
    ];
    final found = await Future.wait([
      for (final line in known)
        txn.get(_person(line.id, supplier: line.supplier)),
    ]);
    final balances = [
      for (final line in lines)
        if (line.old != null) line,
    ];
    final books = await Future.wait([
      for (final line in balances) txn.get(_col('khata').doc(line.id)),
    ]);
    final there = {for (final (i, line) in known.indexed) line.id: found[i]};
    final khatas = {
      for (final (i, line) in balances.indexed)
        if (books[i].data() case final data?)
          line.id: KhataModel.fromMap(data, line.id),
    };

    final now = DateTime.now();
    final stamp = Timestamp.fromDate(now);
    final was = <String, Object?>{};
    // Whose balance could not be written.
    final without = <String>[];
    var outcome = const ListOutcome();
    for (final line in lines) {
      final ref = _person(line.id, supplier: line.supplier);
      final note = <String, Object?>{
        'n': line.name,
        if (line.supplier) 's': true,
      };
      if (line.isNew) {
        txn.set(ref, {
          ...line.make,
          'createdAt': stamp,
          'updatedAt': stamp,
          'createdBy': userId,
          'createdByName': userName,
          'listId': list.id,
        });
        note['new'] = true;
        outcome += const ListOutcome(made: 1);
      } else {
        final data = there[line.id]?.data();
        if (data == null) {
          outcome += const ListOutcome(gone: 1);
          continue;
        }
        final patch = {
          for (final MapEntry(:key, :value) in line.fill.entries)
            if (key == 'isActive'
                ? data[key] == false
                : safeString(data[key]).isEmpty)
              key: value,
          for (final MapEntry(:key, :value) in line.set.entries)
            if (safeString(data[key]) != '$value') key: value,
        };
        if (patch.isNotEmpty) {
          txn.update(ref, {...patch, 'updatedAt': stamp});
          note['f'] = {
            for (final MapEntry(:key, :value) in patch.entries)
              key: [data[key], value],
          };
        }
      }
      if (line.old case final old?) {
        final khata = khatas[line.id];
        final wrote = _khata.writeOldBalance(
          txn,
          party: _party(line.id, line),
          khata: khata,
          amount: old,
          note: list.title,
          actor: KhataActor(userId: userId, userName: userName),
        );
        if (wrote) {
          final next = planOldBalance(khata, old)!;
          note['o'] = {
            'was': khata?.old ?? 0,
            'note': khata?.oldNote ?? '',
            'old': old,
            // As the list left it, to see whether money has come since.
            'left': next.oldLeft,
            'kept': next.kept,
          };
        } else {
          // Money of an older balance was used for a bill already.
          without.add(line.name);
        }
      }
      if (note.length > (line.supplier ? 2 : 1)) {
        was[line.id] = note;
        if (!line.isNew) outcome += const ListOutcome(changed: 1);
      } else {
        outcome += const ListOutcome(same: 1);
      }
    }
    outcome += ListOutcome(stayed: without);
    txn
      ..update(_part(list.id, number), {
        'done': stamp,
        'was': jsonEncode(was),
        'made': outcome.made,
        'changed': outcome.changed,
        'same': outcome.same,
        'gone': outcome.gone,
        if (without.isNotEmpty) 'kept': without,
      })
      ..update(_lists.doc(list.id), {
        'done': FieldValue.increment(1),
        'doneCount': FieldValue.increment(count),
      });
    return (outcome, count);
  });

  static ListOutcome _outcomeOf(Map<String, dynamic> part) => ListOutcome(
    made: safeInt(part['made']),
    changed: safeInt(part['changed']),
    same: safeInt(part['same']),
    gone: safeInt(part['gone']),
    stayed: [for (final name in (part['kept'] as List?) ?? const []) '$name'],
  );

  // -------------------------------------------------------------- taking back

  /// Takes the people of [list] out again, with their old balances. Can be
  /// called again when it stopped.
  ///
  /// [seesKhata]: whoever takes it back may look at what is open.
  Future<ListOutcome> takeBack(
    BroughtList list, {
    required String userId,
    required String userName,
    required WayOut Function({required bool supplier}) wayOut,
    bool seesKhata = true,
    ListProgress? onStep,
  }) async {
    var all = const ListOutcome();
    var people = 0;
    for (var i = list.parts - 1; i >= 0; i--) {
      final (outcome, count) = await _putBack(
        list,
        i,
        KhataActor(userId: userId, userName: userName),
        wayOut,
        seesKhata,
      );
      all += outcome;
      people += count;
      onStep?.call(people, list.doneCount);
    }
    await _col('auditLogs').add(
      _log('list_taken_back', list, userId, userName, {
        'out': all.removed,
        'asBefore': all.putBack,
      }),
    );
    return all;
  }

  Future<(ListOutcome, int)> _putBack(
    BroughtList list,
    int number,
    KhataActor actor,
    WayOut Function({required bool supplier}) wayOut,
    bool seesKhata,
  ) async {
    final before = (await _part(list.id, number).get()).data();
    final busy = before == null || before['done'] == null
        ? const <String>{}
        : await _withPapers(
            safeMap(jsonDecode(safeString(before['was'], '{}'))),
          );
    return _db.runTransaction((txn) async {
      final part = (await txn.get(_part(list.id, number))).data();
      if (part == null || part['back'] != null) return (const ListOutcome(), 0);
      final stamp = Timestamp.now();
      if (part['done'] == null) {
        // It never went in, and now it never will.
        txn.update(_part(list.id, number), {'back': stamp});
        return (const ListOutcome(), 0);
      }
      final was = {
        for (final MapEntry(:key, :value) in safeMap(
          jsonDecode(safeString(part['was'], '{}')),
        ).entries)
          key: safeMap(value),
      };
      final ids = was.keys.toList();
      final people = await Future.wait([
        for (final id in ids)
          txn.get(_person(id, supplier: was[id]!['s'] == true)),
      ]);
      final looked = [
        for (final id in ids)
          if (seesKhata || was[id]!['o'] != null) id,
      ];
      final found = await Future.wait([
        for (final id in looked) txn.get(_col('khata').doc(id)),
      ]);
      final khatas = {
        for (final (i, id) in looked.indexed)
          if (found[i].data() case final data?)
            id: KhataModel.fromMap(data, id),
      };
      var outcome = const ListOutcome();
      for (final (i, id) in ids.indexed) {
        final note = was[id]!;
        final data = people[i].data();
        final supplier = note['s'] == true;
        final name = safeString(data?['name'], safeString(note['n']));
        final khata = khatas[id];
        // Money that came since, or was used, has to stay with its slip.
        var touched = false;
        if (note['o'] case final Map<String, dynamic> old) {
          final asLeft =
              khata != null &&
              toPaise(khata.old) == toPaise(safeDouble(old['old'])) &&
              toPaise(khata.oldLeft) == safeInt(old['left']) &&
              toPaise(khata.kept) == safeInt(old['kept']);
          touched =
              !asLeft ||
              !_khata.writeOldBalance(
                txn,
                party: KhataParty(
                  id: id,
                  name: name,
                  side: supplier ? KhataSide.supplier : KhataSide.customer,
                ),
                khata: khata,
                amount: safeDouble(old['was']),
                note: safeString(old['note']),
                actor: actor,
              );
        }
        if (data == null) {
          outcome += touched
              ? ListOutcome(stayed: [name])
              : const ListOutcome(putBack: 1);
          continue;
        }
        final ref = _person(id, supplier: supplier);
        if (note['new'] == true) {
          if (touched) {
            outcome += ListOutcome(stayed: [name]);
            continue;
          }
          final way = wayOut(supplier: supplier);
          final isNeeded =
              way == WayOut.stay ||
              busy.contains(id) ||
              data['updatedAt'] != data['createdAt'] ||
              // Money that lies here for them, from anywhere.
              khata != null && !_isEmptyAfter(khata, note['o']);
          if (isNeeded) {
            outcome += ListOutcome(needed: [name]);
            continue;
          }
          way == WayOut.delete
              ? txn.delete(ref)
              : txn.update(ref, {'isActive': false, 'updatedAt': stamp});
          outcome += const ListOutcome(removed: 1);
          continue;
        }
        final patch = <String, Object?>{};
        safeMap(note['f']).forEach((field, pair) {
          final [old, own] = pair as List;
          if (ChangeBook.sameValue(data[field], own)) patch[field] = old;
        });
        if (patch.isNotEmpty) txn.update(ref, {...patch, 'updatedAt': stamp});
        outcome += touched
            ? ListOutcome(stayed: [name])
            : const ListOutcome(putBack: 1);
      }
      txn
        ..update(_part(list.id, number), {'back': stamp})
        ..update(_lists.doc(list.id), {
          'back': FieldValue.increment(1),
          'backAt': stamp,
          'backBy': actor.userId,
          'backByName': actor.userName,
          'stayed': FieldValue.increment(
            outcome.stayed.length + outcome.needed.length,
          ),
        });
      return (outcome, safeInt(part['count']));
    });
  }

  /// Nothing of theirs is left in [khata] once the balance [old] of the list is
  /// out of it.
  static bool _isEmptyAfter(KhataModel khata, Object? old) =>
      old != null && safeDouble(safeMap(old)['was']) == 0 ||
      toPaise(khata.oldLeft) == 0 && toPaise(khata.kept) == 0;

  /// Papers that name a person, by the field that holds their id.
  static const _customerPapers = [
    'invoices',
    'receipts',
    'salesOrders',
    'quotations',
    'stockHolds',
    'returns',
    'shipments',
    'serviceJobs',
    'recurringInvoices',
  ];
  static const _supplierPapers = [
    'invoices',
    'receipts',
    'purchaseOrders',
    'transactions',
    'returns',
    'jobWorkOrders',
    'landedCosts',
  ];

  /// Who of those that came new with the list is on a paper since. They stay: a
  /// bill without its customer is on nobody's khata.
  Future<Set<String>> _withPapers(Map<String, dynamic> was) async {
    final found = <String>{};
    for (final supplier in const [false, true]) {
      final fresh = [
        for (final MapEntry(:key, :value) in was.entries)
          if (safeMap(value) case final note
              when note['new'] == true && (note['s'] == true) == supplier)
            key,
      ];
      const together = 30;
      for (var i = 0; i < fresh.length; i += together) {
        final some = fresh.sublist(i, math.min(i + together, fresh.length));
        final papers = await Future.wait([
          for (final name in supplier ? _supplierPapers : _customerPapers)
            _papersOf(
              name,
              name == 'receipts'
                  ? 'partyId'
                  : supplier
                  ? 'vendorId'
                  : 'customerId',
              some,
            ),
        ]);
        papers.forEach(found.addAll);
      }
      if (supplier && fresh.isNotEmpty) {
        // Goods that are bought from them.
        for (var i = 0; i < fresh.length; i += together) {
          final some = fresh.sublist(i, math.min(i + together, fresh.length));
          for (final field in const ['preferredVendorId', 'lastVendorId']) {
            found.addAll(await _papersOf('products', field, some));
          }
        }
      }
    }
    return found;
  }

  Future<Set<String>> _papersOf(
    String collection,
    String field,
    List<String> ids,
  ) async {
    try {
      final some = await _col(collection).where(field, whereIn: ids).get();
      return {for (final doc in some.docs) safeString(doc.data()[field])};
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
      // Whoever may not look cannot say that there is nothing: they all stay.
      return ids.toSet();
    }
  }
}
