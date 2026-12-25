import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/name_slip.dart';
import '../services/slip_service.dart';
import '../utils/error_helpers.dart';

/// Ties goods up for people, and lets them go again. What is kept is read from
/// `StockProvider`, which follows it for the whole app.
class SlipProvider extends ChangeNotifier {
  SlipProvider({SlipService Function(String companyId)? serviceFor})
    : _serviceFor =
          serviceFor ?? ((companyId) => SlipService(companyId: companyId));

  final SlipService Function(String companyId) _serviceFor;
  String _companyId = '';
  bool _isBusy = false;
  String? _errorMessage;

  bool get isBusy => _isBusy;

  /// Why the last thing that was tried did not work.
  String? get errorMessage => _errorMessage;

  SlipService get _service => _serviceFor(_companyId);

  /// Long enough for a slow line. Pressing again is safe after it.
  static const Duration patience = Duration(seconds: 15);

  void bind(String companyId) => _companyId = companyId;

  void reset() {
    _companyId = '';
    _isBusy = false;
    _errorMessage = null;
    notifyListeners();
  }

  /// For a slip that is about to be written.
  String newId() => _service.newId();

  Future<bool> tie(
    SlipDraft draft, {
    required String userId,
    required String userName,
  }) => _do(
    () => _service.tie(draft, userId: userId, userName: userName),
    'Could not keep it aside.',
  );

  /// Gives back how many of each line went, to [keepAgain] them. Null when it did
  /// not work.
  Future<Map<String, int>?> putBack(
    NameSlip slip, {
    Map<String, int>? only,
    required String userId,
    required String userName,
  }) async {
    Map<String, int>? went;
    await _do(
      () async => went = await _service.putBack(
        slip,
        only: only,
        userId: userId,
        userName: userName,
      ),
      'Could not put it back.',
    );
    return went;
  }

  Future<bool> keepAgain(
    NameSlip slip,
    Map<String, int> went, {
    required String userId,
    required String userName,
  }) => _do(
    () => _service.keepAgain(slip, went, userId: userId, userName: userName),
    'Could not undo it.',
  );

  Future<bool> handOver(
    NameSlip slip, {
    String place = '',
    Map<String, int>? only,
    required String userId,
    required String userName,
  }) => _do(
    () => _service.handOver(
      slip,
      place: place,
      only: only,
      userId: userId,
      userName: userName,
    ),
    'Could not take it out of the stock.',
  );

  /// The id of [slip] for a bill. Null when it could not be made one: it is from
  /// before there were slips, and the shop has to know of it before its bill does.
  Future<String?> asSlip(NameSlip slip, {required bool isOnline}) async {
    if (slip.isSlip) return slip.id;
    if (!isOnline) {
      _errorMessage = 'This needs the internet. Try again when it is back.';
      return null;
    }
    String? id;
    await _do(
      () async => id = await _service.asSlip(slip),
      'Could not put it on a bill.',
    );
    return id;
  }

  /// It is on this phone at once, and goes to the shop when there is internet. So
  /// only a refusal is waited for, and that comes soon.
  Future<bool> change(
    NameSlip slip, {
    DateTime? until,
    bool noDay = false,
    String? note,
  }) => _do(
    () => _service
        .change(slip, until: until, noDay: noDay, note: note)
        .timeout(const Duration(seconds: 3), onTimeout: () {}),
    'Could not change it.',
  );

  /// Notes that [by] told them that it waits. Whoever may not write on the slip
  /// reminds all the same, and nobody has to know that it was not noted.
  Future<void> reminded(NameSlip slip, {required String by}) async {
    try {
      await _service.change(slip, remindedBy: by).timeout(patience);
    } catch (_) {
      // The message is what counts.
    }
  }

  Future<bool> _do(Future<void> Function() what, String fallback) async {
    if (_isBusy) return false;
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await what().timeout(patience);
      return true;
    } on TimeoutException {
      _errorMessage =
          'The internet is slow. Press it again. It will not count twice.';
      return false;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: fallback);
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }
}
