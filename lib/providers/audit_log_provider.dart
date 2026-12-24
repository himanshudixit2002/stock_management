import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/audit_log_model.dart';
import '../services/database_service.dart';
import '../utils/error_helpers.dart';

class AuditLogProvider extends ChangeNotifier {
  /// [database] is for tests.
  AuditLogProvider({DatabaseService? database})
    : _databaseService = database ?? DatabaseService();

  final DatabaseService _databaseService;

  List<AuditLogModel> _logs = [];
  String _companyId = '';
  bool _hasLoaded = false;
  bool _isLoading = false;
  String? _errorMessage;
  StreamSubscription? _logsSubscription;

  List<AuditLogModel> get logs => _logs;
  bool get isLoading => _isLoading;

  /// The log has arrived at least once, also when it is empty.
  bool get hasLoaded => _hasLoaded;
  String? get errorMessage => _errorMessage;

  /// Starts listening the first time a page shows this list. Nothing did: the
  /// page waited for a pull that an empty list does not take.
  void open(String companyId) {
    if (companyId.isEmpty) return;
    if (_logsSubscription != null && _companyId == companyId) return;
    initialize(companyId: companyId);
  }

  void initialize({required String companyId}) {
    _companyId = companyId;
    _databaseService.setCompanyId(companyId);
    _logsSubscription?.cancel();
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    _logsSubscription = _databaseService
        .getAuditLogs(limit: 500)
        .listen(
          (logs) {
            _logs = logs;
            _hasLoaded = true;
            _isLoading = false;
            _errorMessage = null;
            notifyListeners();
          },
          onError: (error) {
            _errorMessage = friendlyError(
              error,
              fallback: 'Could not load the audit log.',
            );
            // Nothing more comes after an error, so the next [open] asks again.
            _logsSubscription?.cancel();
            _logsSubscription = null;
            _isLoading = false;
            notifyListeners();
          },
        );
  }

  void reset() {
    _logsSubscription?.cancel();
    _logsSubscription = null;
    _logs = [];
    _hasLoaded = false;
    _isLoading = false;
    _errorMessage = null;
    notifyListeners();
  }

  Future<void> logAction({
    required String action,
    required String entityType,
    String entityId = '',
    String entityName = '',
    String userId = '',
    String userName = '',
    Map<String, dynamic> changes = const {},
  }) async {
    try {
      final log = AuditLogModel(
        id: '',
        action: action,
        entityType: entityType,
        entityId: entityId,
        entityName: entityName,
        userId: userId,
        userName: userName,
        changes: changes,
        timestamp: DateTime.now(),
      );
      await _databaseService.addAuditLog(log);
    } catch (e) {
      if (kDebugMode) debugPrint('Failed to write audit log: $e');
    }
  }

  @override
  void dispose() {
    _logsSubscription?.cancel();
    super.dispose();
  }
}
