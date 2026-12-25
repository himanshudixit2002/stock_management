import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/register_session_model.dart';
import '../services/database_service.dart';
import '../services/register_tally_service.dart';
import '../services/unsent_changes.dart';
import '../utils/error_helpers.dart';
import 'pos_sync_provider.dart';

/// Till shifts: opening float, cash movements, and the close.
class RegisterSessionProvider extends ChangeNotifier {
  final DatabaseService _databaseService = DatabaseService();

  List<RegisterSessionModel> _sessions = [];
  bool _isLoading = false;
  bool _isBusy = false;
  String? _errorMessage;
  StreamSubscription? _subscription;

  List<RegisterSessionModel> get sessions => _sessions;

  bool get isLoading => _isLoading;

  bool get isBusy => _isBusy;

  String? get errorMessage => _errorMessage;

  List<RegisterSessionModel> get openSessions =>
      _sessions.where((s) => s.isOpen).toList(growable: false);

  /// The open shift on a register, if there is one.
  RegisterSessionModel? openSessionFor(String registerName) {
    final key = RegisterSessionModel.keyFor(registerName);
    for (final session in _sessions) {
      if (session.isOpen && session.registerKey == key) return session;
    }
    return null;
  }

  /// The shift at the counter where this person stands: the one they opened,
  /// else the only one that is open.
  ///
  /// A shift belongs to the counter. While it belonged to whoever had opened it,
  /// the bills of everybody else at the same drawer were in no shift.
  RegisterSessionModel? openSessionForUser(String userId) {
    final open = openSessions;
    for (final session in open) {
      if (userId.isNotEmpty && session.openedBy == userId) return session;
    }
    return open.length == 1 ? open.single : null;
  }

  RegisterSessionModel? byId(String id) {
    final idx = _sessions.indexWhere((s) => s.id == id);
    return idx == -1 ? null : _sessions[idx];
  }

  void reset() {
    _subscription?.cancel();
    _subscription = null;
    _sessions = [];
    _companyId = '';
    _hasLoaded = false;
    _isLoading = false;
    _isBusy = false;
    _errorMessage = null;
    notifyListeners();
  }

  String _companyId = '';

  /// Whether the shifts have come, or cannot.
  bool _hasLoaded = false;
  bool get hasLoaded => _hasLoaded;

  /// Reads the shifts, unless they are being read already.
  void ensureLoaded({required String companyId}) {
    if (companyId.isEmpty || companyId == _companyId) return;
    initialize(companyId: companyId);
  }

  void initialize({required String companyId}) {
    _databaseService.setCompanyId(companyId);
    _subscription?.cancel();
    _companyId = companyId;
    _isLoading = true;
    notifyListeners();

    _subscription = _databaseService.getRegisterSessions().listen(
      (sessions) {
        _sessions = sessions;
        _isLoading = false;
        _hasLoaded = true;
        notifyListeners();
      },
      onError: (error) {
        _errorMessage = friendlyError(
          error,
          fallback: 'Could not load register shifts.',
        );
        _isLoading = false;
        _hasLoaded = true;
        notifyListeners();
      },
    );
  }

  /// Opens a shift, or returns null with [errorMessage] set when the register
  /// already has one open.
  Future<RegisterSessionModel?> openSession({
    required String registerName,
    required double openingFloat,
    required String userId,
    required String userName,
    String notes = '',
  }) async {
    if (_isBusy) return null;
    if (openSessionFor(registerName) case final open?) {
      _errorMessage =
          '${open.registerName} already has a shift open, started by '
          '${open.openedByName.isEmpty ? 'someone else' : open.openedByName}.';
      notifyListeners();
      return null;
    }
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      return await _databaseService.openRegisterSession(
        registerName: registerName,
        openingFloat: openingFloat,
        userId: userId,
        userName: userName,
        notes: notes,
      );
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not open the shift.');
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> recordCashMovement({
    required RegisterSessionModel session,
    required double amount,
    required String reason,
    required String userId,
    required String userName,
  }) async {
    final result = await _run(
      () => _databaseService.addCashMovement(
        sessionId: session.id,
        movement: CashMovement(
          id: 'mv-${DateTime.now().microsecondsSinceEpoch}',
          amount: amount,
          reason: reason,
          userId: userId,
          userName: userName,
          at: DateTime.now(),
        ),
      ),
      'Could not save the cash in or out.',
    );
    return result != null;
  }

  /// Closes a shift against [countedCash], stamping the tally it was measured
  /// against. Without internet too: then it is sent when the line is back.
  Future<bool> closeSession({
    required RegisterSessionModel session,
    required double countedCash,
    required RegisterTally tally,
    required String userId,
    required String userName,
    Map<int, int> pad = const {},
    String notes = '',
  }) async {
    Future<void> close({bool withoutInternet = false}) =>
        _databaseService.closeRegisterSession(
          session: session.copyWith(
            lines: tally.drawer?.lines ?? const [],
            pad: pad,
          ),
          countedCash: countedCash,
          expectedCash: tally.expectedCash,
          takingsByMethod: tally.takingsByMethod,
          invoiceCount: tally.invoiceCount,
          salesTotal: tally.salesTotal,
          userId: userId,
          userName: userName,
          notes: notes,
          withoutInternet: withoutInternet,
        );

    final result = await _run(() async {
      try {
        await close().timeout(_replyLimit);
      } catch (error) {
        if (!PosSyncProvider.isConnectionError(error)) rethrow;
        // It waits on this device, and the page goes on.
        await UnsentChanges.instance.keep(
          close(withoutInternet: true).then((_) => true),
        );
      }
      return true;
    }, 'Could not close the shift.');
    return result != null;
  }

  /// Nobody stands at a counted drawer longer than this for an answer.
  static const _replyLimit = Duration(seconds: 12);

  Future<Object?> _run(
    Future<Object?> Function() action,
    String fallback,
  ) async {
    if (_isBusy) return null;
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      return await action() ?? true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: fallback);
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
