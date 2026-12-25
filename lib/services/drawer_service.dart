import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/audit_log_model.dart';
import '../models/day_closing_model.dart';
import '../models/drawer_move_model.dart';
import '../models/expense_model.dart';
import '../utils/error_helpers.dart';

/// Why something was not saved, in words for the person at the drawer.
class DrawerException implements UserFacingException {
  const DrawerException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// A shift that is open now: its counter, since when, and who opened it.
typedef OpenShift = ({String id, String counter, DateTime opened, String by});

/// What is written about the drawer and the end of the day.
///
/// Nearly everything here is one document with an id made on this device. It can
/// be written without internet, and written twice it is still there once.
class DrawerService {
  DrawerService({FirebaseFirestore? firestore, required this.companyId})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final String companyId;

  DocumentReference<Map<String, dynamic>> get _company =>
      _firestore.collection('companies').doc(companyId);

  /// Shifts, notes about cash and closed days, side by side. Each list asks for
  /// a field that only its own kind has, so none finds the others, and an older
  /// app does not see the new kinds at all.
  CollectionReference<Map<String, dynamic>> get _drawer =>
      _company.collection('registerSessions');

  CollectionReference<Map<String, dynamic>> get _expenses =>
      _company.collection('expenses');

  /// Expenses that were paid out of the drawer since [from], the newest first. It is
  /// all that somebody may ask for who sees the drawer and not what the shop spends.
  Stream<List<ExpenseModel>> paidOut({required DateTime from}) => _expenses
      .where('fromDrawer', isEqualTo: true)
      .where('paidAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
      .orderBy('paidAt', descending: true)
      .snapshots()
      .map(
        (s) => [for (final d in s.docs) ExpenseModel.fromMap(d.data(), d.id)],
      );

  String newNoteId() => '${DrawerMove.idPrefix}${_drawer.doc().id}';
  String newExpenseId() => _expenses.doc().id;

  /// Notes about cash since [from], the newest first.
  Stream<List<DrawerMove>> notes({required DateTime from}) => _drawer
      .where('cashAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
      .orderBy('cashAt', descending: true)
      .snapshots()
      .map(
        (s) => [for (final d in s.docs) ?DrawerMove.fromMap(d.data(), d.id)],
      );

  /// Shifts that are open now. A handful at most, where the list of all shifts is
  /// two hundred.
  Stream<List<OpenShift>> openShifts() => _drawer
      .where('status', isEqualTo: 'open')
      .snapshots()
      .map(
        (s) => [
          for (final d in s.docs)
            if (d.data()['openedAt'] case final Timestamp at)
              (
                id: d.id,
                counter: '${d.data()['registerName'] ?? 'Main'}',
                opened: at.toDate(),
                by: '${d.data()['openedBy'] ?? ''}',
              ),
        ],
      );

  /// The last [count] days that have a paper, the newest first.
  Stream<List<DayClosing>> closings({int count = 40}) => _drawer
      .orderBy('day', descending: true)
      .limit(count)
      .snapshots()
      .map((s) => [for (final d in s.docs) ?DayClosing.fromMap(d.data())]);

  /// One day, however long ago.
  Future<DayClosing?> closingOf(DateTime day) async {
    final doc = await _drawer.doc(DayClosing.idOf(day)).get();
    return switch (doc.data()) {
      null => null,
      final map => DayClosing.fromMap(map),
    };
  }

  /// The notes about cash of one day, however long ago.
  Future<List<DrawerMove>> notesOf(DateTime day) async {
    final found = await _drawer
        .where('cashAt', isGreaterThanOrEqualTo: Timestamp.fromDate(day))
        .where(
          'cashAt',
          isLessThan: Timestamp.fromDate(
            DateTime(day.year, day.month, day.day + 1),
          ),
        )
        .get();
    return [for (final d in found.docs) ?DrawerMove.fromMap(d.data(), d.id)];
  }

  /// Every note about cash that was given to a supplier, whenever it was.
  Future<List<DrawerMove>> paidToSuppliers() async {
    final found = await _drawer
        .where('kind', isEqualTo: DrawerMoveKind.supplier.name)
        .get();
    return [for (final d in found.docs) ?DrawerMove.fromMap(d.data(), d.id)];
  }

  Future<void> write(DrawerMove note) => _drawer.doc(note.id).set(note.toMap());

  Future<void> takeBack(String noteId) => _drawer.doc(noteId).delete();

  Future<void> writeExpense(ExpenseModel expense) =>
      _expenses.doc(expense.id).set(expense.toMap());

  Future<void> takeBackExpense(String id) => _expenses.doc(id).delete();

  Future<void> closeDay(DayClosing closing) =>
      _drawer.doc(DayClosing.idOf(closing.day)).set(closing.toMap());

  /// Puts a payment under the way it was really paid. The amount and everything
  /// else about it stays.
  ///
  /// Read again first: another phone may have added a payment, and the list is
  /// written whole.
  Future<void> changeWay({
    required String billId,
    required String paymentId,
    required String way,
    required String by,
    required String byName,
  }) => _firestore.runTransaction((txn) async {
    final ref = _company.collection('invoices').doc(billId);
    final bill = (await txn.get(ref)).data();
    final payments = [
      if (bill?['payments'] case final List<dynamic> all)
        for (final p in all)
          if (p is Map) Map<String, dynamic>.from(p),
    ];
    final paid = payments.where((p) => p['id'] == paymentId).firstOrNull;
    if (paid == null) {
      throw const DrawerException('This payment is not there any more.');
    }
    final before = paid['method'];
    if (before == way) return;
    paid['method'] = way;
    final now = DateTime.now();
    txn.update(ref, {
      'payments': payments,
      'updatedAt': Timestamp.fromDate(now),
    });
    final log = _company.collection('auditLogs').doc();
    txn.set(
      log,
      AuditLogModel(
        id: log.id,
        action: 'payment_way_changed',
        entityType: 'Invoice',
        entityId: billId,
        entityName: '${bill?['invoiceNumber'] ?? ''}',
        userId: by,
        userName: byName,
        changes: {'amount': paid['amount'], 'before': before, 'after': way},
        timestamp: now,
      ).toMap(),
    );
  });

  /// One line about a day, whether it is closed or not.
  Future<void> writeNote(DateTime day, String note) =>
      _drawer.doc(DayClosing.idOf(day)).set({
        'docType': 'day',
        'day': DayClosing.keyOf(day),
        'note': note,
      }, SetOptions(merge: true));
}
