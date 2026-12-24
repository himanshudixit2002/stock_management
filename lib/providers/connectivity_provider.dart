import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../utils/web_device.dart';

class ConnectivityProvider extends ChangeNotifier {
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _sub;
  bool _hasNetwork = true;
  bool _siteAnswers = true;
  Timer? _askAgain;

  bool get isOnline => _hasNetwork && _siteAnswers;
  bool get isOffline => !isOnline;

  ConnectivityProvider() {
    _init();
  }

  Future<void> _init() async {
    final results = await _connectivity.checkConnectivity();
    _updateStatus(results);
    _sub = _connectivity.onConnectivityChanged.listen(_updateStatus);
  }

  void _updateStatus(List<ConnectivityResult> results) {
    final hasNetwork = results.any((r) => r != ConnectivityResult.none);
    if (hasNetwork == _hasNetwork) return;
    final before = isOnline;
    _hasNetwork = hasNetwork;
    if (hasNetwork && !_siteAnswers) unawaited(_ask());
    if (isOnline != before) notifyListeners();
  }

  /// Web only, at start, when the site did not answer. The database would wait
  /// ten seconds for the server before showing what it has, so it is told not
  /// to, until the site answers again.
  Future<void> startWithoutInternet() async {
    _siteAnswers = false;
    notifyListeners();
    _askAgain = Timer.periodic(const Duration(seconds: 5), (_) => _ask());
    await FirebaseFirestore.instance.disableNetwork();
  }

  bool _asking = false;
  Future<void> _ask() async {
    if (_asking || _siteAnswers || !_hasNetwork) return;
    _asking = true;
    final answers = await WebDevice.siteAnswers();
    _asking = false;
    if (!answers || _siteAnswers) return;
    _askAgain?.cancel();
    _siteAnswers = true;
    await FirebaseFirestore.instance.enableNetwork();
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _askAgain?.cancel();
    super.dispose();
  }
}
