import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/place_service.dart';
import 'product_provider.dart';
import 'settings_provider.dart';

/// Writes the goods anew after a place got another name or was closed, and brings
/// them back when it opens again.
///
/// It goes on while the person is on other pages, and when it was cut off, the
/// next one who may do it finishes it. Nobody has to wait: where goods lie is read
/// rightly all the time, see `PlaceNames`.
class PlaceWork extends ChangeNotifier {
  PlaceWork({
    required SettingsProvider settings,
    required ProductProvider products,
    PlaceService Function(String companyId)? serviceFor,
  }) : _settings = settings,
       _products = products,
       _serviceFor = serviceFor ?? ((id) => PlaceService(companyId: id));

  final SettingsProvider _settings;
  final ProductProvider _products;
  final PlaceService Function(String companyId) _serviceFor;

  Future<PlaceMoved?>? _running;
  bool _stop = false;
  bool _disposed = false;

  /// How far it is, while it runs.
  (int done, int all)? get progress => _progress;
  (int, int)? _progress;

  bool get isRunning => _running != null;

  /// Something of it takes a right this person does not have: a name slip or the
  /// rack of a category lies there too. The owner's app goes on with it.
  bool get isRefused => _refused;
  bool _refused = false;

  /// How many goods wait to be written anew, after somebody has stopped it.
  int get left => _products.withOldPlace.length;

  /// Whether there is anything to do for somebody who may do it.
  bool get isNeeded =>
      _settings.goodsToWrite ||
      _settings.placeComesBack != null ||
      _products.withOldPlace.isNotEmpty;

  /// Does all that is left. Gives back what came home to a place that is open
  /// again, or what was carried over from a closed one; null when it was stopped
  /// or cut off.
  Future<PlaceMoved?> run({
    required String userId,
    required String userName,
  }) async {
    // What was said since is not in the one that runs.
    while (_running != null) {
      await _running;
    }
    return _running = _run(userId, userName).whenComplete(() {
      _running = null;
      _progress = null;
      _tell();
    });
  }

  /// Stops after the step that is on its way. [run] goes on from there.
  Future<void> stop() async {
    _stop = true;
    await _running;
  }

  Future<PlaceMoved?> _run(String userId, String userName) async {
    final companyId = _settings.companyId;
    if (companyId.isEmpty) return null;
    _stop = _refused = false;
    final service = _serviceFor(companyId);
    bool goOn() => !_stop && companyId == _settings.companyId;
    void onStep(int done, int all) {
      _progress = (done, all);
      _tell();
    }

    final written = <String>{};
    try {
      PlaceMoved? back;
      if (_settings.placeComesBack case final open?) {
        back = await service.bringBack(
          place: open.place,
          id: open.id,
          from: open.from,
          userId: userId,
          userName: userName,
          onStep: onStep,
          goOn: goOn,
        );
        if (!goOn()) return null;
        await _settings.refresh();
        await _products.loadAnalytics(force: true);
      }
      await _products.fullCatalog();
      final ids = _products.withOldPlace;
      if (ids.isEmpty && !_settings.goodsToWrite) return back;
      final moved = await service.writeAnew(
        ids,
        userId: userId,
        userName: userName,
        onStep: (part, done, all) {
          written.addAll(part);
          onStep(done, all);
        },
        goOn: goOn,
      );
      if (!goOn()) return null;
      await _settings.refresh();
      return back ?? moved;
    } catch (e) {
      // Without internet, or somebody else is at it. Nothing is wrong, and it
      // goes on the next time.
      _refused = PlaceService.isDenied(e);
      return null;
    } finally {
      if (written.isNotEmpty && companyId == _settings.companyId) {
        _products.takeNewPlaces(written);
      }
    }
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stop = true;
    super.dispose();
  }
}
