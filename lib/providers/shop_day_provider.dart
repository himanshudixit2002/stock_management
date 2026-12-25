import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/day_closing_model.dart';
import '../models/drawer_move_model.dart';
import '../models/expense_model.dart';
import '../services/drawer_service.dart';
import '../services/unsent_changes.dart';
import '../utils/error_helpers.dart';
import '../utils/shop_clock.dart';

/// Cash that went out of the drawer without a bill, and how the days ended.
class ShopDayProvider extends ChangeNotifier {
  ShopDayProvider({DrawerService Function(String companyId)? serviceFor})
    : _serviceFor =
          serviceFor ?? ((companyId) => DrawerService(companyId: companyId));

  final DrawerService Function(String companyId) _serviceFor;

  /// How far back the notes about cash are read. The last count is hardly ever
  /// longer ago, and the Day book asks for older days by itself.
  static const int _days = 40;

  DrawerService? _service;
  String _companyId = '';
  bool _reads = false;
  List<DrawerMove> _notes = const [];
  List<DayClosing> _closings = const [];
  List<OpenShift> _openShifts = const [];
  bool _notesCame = false;
  bool _closingsCame = false;
  String? _errorMessage;
  StreamSubscription<Object?>? _notesListener;
  StreamSubscription<Object?>? _closingsListener;
  StreamSubscription<Object?>? _shiftsListener;

  /// What was written on this device since the app was opened. Whoever may not
  /// read the notes of the shop still sees their own.
  final Map<String, DrawerMove> _own = {};
  final Map<String, ExpenseModel> _ownExpenses = {};

  /// Of the others, what was paid out of the drawer. Null until it was asked for
  /// and has come.
  List<ExpenseModel>? _paidOut;
  StreamSubscription<Object?>? _paidOutListener;
  bool _paidOutFailed = false;
  List<ExpenseModel> _knownExpenses = const [];

  List<DrawerMove> _before = const [];
  bool _askedBefore = false;
  DateTime? _from;

  /// Cash given to suppliers before the days in [notes], for a list of all
  /// payments. Empty until [loadPaidBefore] was asked for it.
  List<DrawerMove> get paidBefore => _before;

  /// The newest first. A note is in it the moment it is written: the database
  /// tells of its own changes before they are sent.
  List<DrawerMove> get notes =>
      _reads ? _notes : [..._own.values.toList().reversed];

  /// What somebody knows of the expenses who may not see those of the shop: what
  /// they wrote at the counter themselves, and once [askWhatWasPaidOut] was called
  /// all that was paid out of the drawer.
  List<ExpenseModel> get knownExpenses => _knownExpenses;

  /// Whether nothing is missing in [knownExpenses] that left the drawer.
  bool get knowsWhatWasPaidOut => _paidOut != null && !_paidOutFailed;

  /// The drawer cannot be counted without the tea somebody else paid out of it.
  /// Asked for by a page about the drawer, once, for whoever may see the drawer and
  /// not the expenses.
  void askWhatWasPaidOut() {
    final service = _service, from = _from;
    if (!_reads || service == null || from == null) return;
    if (_paidOutListener != null) return;
    _paidOutListener = service
        .paidOut(from: from)
        .listen(
          (expenses) {
            _paidOut = expenses;
            _paidOutFailed = false;
            _tellExpenses();
          },
          onError: (Object _) {
            _paidOut ??= const [];
            _paidOutFailed = true;
            _tellExpenses();
          },
        );
  }

  void _tellExpenses() {
    final theirs = _paidOut ?? const <ExpenseModel>[];
    final there = {for (final e in theirs) e.id};
    _knownExpenses = [
      ...theirs,
      for (final e in _ownExpenses.values)
        if (!there.contains(e.id)) e,
    ];
    notifyListeners();
  }

  /// Days with a paper, the newest first.
  List<DayClosing> get closings => _closings;

  /// Shifts that are open now.
  List<OpenShift> get openShifts => _openShifts;

  /// The shift that money belongs to which [userId] takes: the one they opened,
  /// else the only one that is open. Empty when there is none.
  String shiftFor(String userId) {
    final open = openShifts;
    for (final shift in open) {
      if (userId.isNotEmpty && shift.by == userId) return shift.id;
    }
    return open.length == 1 ? open.single.id : '';
  }

  /// Whether both lists have come. True also for somebody who may not read them:
  /// nothing more will come.
  bool get hasLoaded =>
      !_reads ||
      _notesCame &&
          _closingsCame &&
          (_paidOutListener == null || _paidOut != null);
  String? get errorMessage => _errorMessage;

  DayClosing? closingOf(DateTime day) {
    for (final c in _closings) {
      if (c.day.year == day.year &&
          c.day.month == day.month &&
          c.day.day == day.day) {
        return c;
      }
    }
    return null;
  }

  /// The last evening the drawer was counted.
  DayClosing? get lastCount => _closings.where((c) => c.isCounted).firstOrNull;

  /// Starts reading, once. [mayRead] is the right to see the shifts.
  void ensureLoaded({required String companyId, required bool mayRead}) {
    if (companyId.isEmpty) return;
    if (companyId == _companyId && mayRead == _reads) return;
    if (companyId != _companyId) {
      _own.clear();
      _ownExpenses.clear();
      _knownExpenses = const [];
    }
    _companyId = companyId;
    _reads = mayRead;
    final service = _service = _serviceFor(companyId);
    _stop();
    if (!mayRead) return;
    final today = ShopClock.today;
    final from = _from = DateTime(today.year, today.month, today.day - _days);
    _notesListener = service.notes(from: from).listen((notes) {
      _notes = notes;
      _notesCame = true;
      notifyListeners();
    }, onError: _failed);
    _closingsListener = service.closings(count: _days).listen((closings) {
      _closings = closings;
      _closingsCame = true;
      notifyListeners();
    }, onError: _failed);
    _shiftsListener = service.openShifts().listen((shifts) {
      _openShifts = shifts;
      notifyListeners();
    }, onError: _failed);
  }

  /// Asks for [paidBefore], once. The Day book asks for old days one by one; the
  /// payments have them all, and must come to the same.
  Future<void> loadPaidBefore() async {
    final service = _service, from = _from;
    if (!_reads || service == null || from == null || _askedBefore) return;
    _askedBefore = true;
    try {
      final all = await service.paidToSuppliers();
      if (service != _service) return;
      _before = [
        for (final note in all)
          if (note.at.isBefore(from)) note,
      ];
      if (_before.isNotEmpty) notifyListeners();
    } catch (_) {
      // Without internet an old day is what its bills say. Asked again next time.
      _askedBefore = false;
    }
  }

  void _failed(Object error) {
    _errorMessage = friendlyError(
      error,
      fallback: 'Could not load the drawer.',
    );
    // Not knowing is no reason to wait for ever.
    _notesCame = _closingsCame = true;
    notifyListeners();
  }

  void _stop() {
    _notesListener?.cancel();
    _closingsListener?.cancel();
    _shiftsListener?.cancel();
    _paidOutListener?.cancel();
    _notesListener = _closingsListener = _shiftsListener = null;
    _paidOutListener = null;
    _paidOut = null;
    _paidOutFailed = false;
    _openShifts = const [];
    _notes = const [];
    _before = const [];
    _askedBefore = false;
    _from = null;
    _closings = const [];
    _notesCame = _closingsCame = false;
    _errorMessage = null;
  }

  void reset() {
    _stop();
    _companyId = '';
    _reads = false;
    _service = null;
    _own.clear();
    _ownExpenses.clear();
    _tellExpenses();
  }

  String newNoteId() => _service!.newNoteId();
  String newExpenseId() => _service!.newExpenseId();

  /// True once it is saved, or kept here and on its way.
  Future<bool> write(DrawerMove note) async {
    final service = _service;
    if (service == null) return false;
    _own[note.id] = note;
    final saved = await _keep(
      service.write(note),
      'Could not save this.',
      undo: () => _own.remove(note.id),
    );
    notifyListeners();
    return saved;
  }

  Future<bool> writeExpense(ExpenseModel expense) async {
    final service = _service;
    if (service == null) return false;
    _ownExpenses[expense.id] = expense;
    final saved = await _keep(
      service.writeExpense(expense),
      'Could not save this.',
      undo: () => _ownExpenses.remove(expense.id),
    );
    _tellExpenses();
    return saved;
  }

  Future<bool> takeBack(DrawerMove note) async {
    final service = _service;
    if (service == null) return false;
    final gone = await _keep(
      service.takeBack(note.id),
      'Could not take this back.',
    );
    if (gone) _own.remove(note.id);
    notifyListeners();
    return gone;
  }

  Future<bool> takeBackExpense(String id) async {
    final service = _service;
    if (service == null) return false;
    final gone = await _keep(
      service.takeBackExpense(id),
      'Could not take this back.',
    );
    if (gone) _ownExpenses.remove(id);
    _tellExpenses();
    return gone;
  }

  /// Needs the internet: the bill is read again first.
  Future<bool> changeWay({
    required String billId,
    required String paymentId,
    required String way,
    required String by,
    required String byName,
  }) async {
    final service = _service;
    if (service == null) return false;
    _errorMessage = null;
    try {
      await service
          .changeWay(
            billId: billId,
            paymentId: paymentId,
            way: way,
            by: by,
            byName: byName,
          )
          .timeout(const Duration(seconds: 15));
      return true;
    } catch (error) {
      _errorMessage = friendlyError(
        error,
        fallback: 'Could not change this. Try again when you have internet.',
      );
      notifyListeners();
      return false;
    }
  }

  Future<bool> closeDay(DayClosing closing) async {
    final service = _service;
    if (service == null) return false;
    return _keep(service.closeDay(closing), 'Could not close the day.');
  }

  Future<bool> writeDayNote(DateTime day, String note) async {
    final service = _service;
    if (service == null) return false;
    return _keep(service.writeNote(day, note.trim()), 'Could not save this.');
  }

  /// Whether [day] is one of those that are loaded, so that no paper in
  /// [closings] and no note in [notes] means that there is none.
  bool knows(DateTime day) {
    final today = ShopClock.today;
    return !day.isBefore(
          DateTime(today.year, today.month, today.day - _days),
        ) &&
        (_closings.length < _days || !day.isBefore(_closings.last.day));
  }

  /// What there is about a day from before those that are loaded.
  Future<(DayClosing?, List<DrawerMove>)> olderDay(DateTime day) async {
    final service = _service;
    if (!_reads || service == null) return (null, const <DrawerMove>[]);
    try {
      return (await service.closingOf(day), await service.notesOf(day));
    } catch (_) {
      // Without internet an old day is what its bills say.
      return (null, const <DrawerMove>[]);
    }
  }

  Future<bool> _keep(Future<void> save, String fallback, {VoidCallback? undo}) {
    _errorMessage = null;
    void refused() {
      undo?.call();
      notifyListeners();
    }

    return UnsentChanges.instance.keep(
      save.then((_) => true).catchError((Object error) {
        _errorMessage = friendlyError(error, fallback: fallback);
        undo?.call();
        return false;
      }),
      refused: refused,
    );
  }

  @override
  void dispose() {
    _notesListener?.cancel();
    _closingsListener?.cancel();
    _shiftsListener?.cancel();
    super.dispose();
  }
}
