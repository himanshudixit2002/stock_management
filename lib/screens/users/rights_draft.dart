import 'package:flutter/foundation.dart';

import '../../config/permissions.dart';
import '../../config/right_needs.dart';
import '../../config/shop_rooms.dart';

/// What somebody may do, while the owner is changing it on a page: by room, or by
/// a single switch. Nothing is saved before [changes] are.
class RightsDraft extends ChangeNotifier {
  RightsDraft(this._saved) : _now = _saved;

  Map<String, bool> _saved;
  Map<String, bool> _now;

  Map<String, bool> get now => _now;
  Map<String, bool> get saved => _saved;

  /// Only what was switched here. What another owner changes meanwhile stays.
  Map<String, bool> get changes => RightNeeds.changed(_saved, _now);
  bool get isChanged => changes.isNotEmpty;

  bool allows(String right) => _now[right] ?? false;

  /// Whether it allows what [rights] allow, and no more.
  bool isJust(Map<String, bool> rights) =>
      RightNeeds.changed(_now, rights).isEmpty &&
      RightNeeds.changed(rights, _now).isEmpty;

  /// It opens the cupboard now and did not before.
  bool get opensCupboard =>
      ShopRooms.cupboard.core.any((right) => changes[right] ?? false);

  /// A tap on a room. One that is only half theirs is opened first.
  void switchRoom(ShopRoom room, {required bool Function(String right) used}) {
    _now = ShopRooms.switched(
      _now,
      room,
      open: ShopRooms.lightOf(room, _now, used: used) != RoomLight.on,
    );
    notifyListeners();
  }

  /// Answers with what else was switched.
  Map<String, bool> switchRight(String right, bool on) {
    final next = RightNeeds.switched(_now, right, on);
    final others = RightNeeds.changed(_now, next)..remove(right);
    _now = next;
    notifyListeners();
    return others;
  }

  void replace(Map<String, bool> rights) {
    _now = {...AppPermissions.allFalse(), ...rights};
    notifyListeners();
  }

  void undo() {
    _now = _saved;
    notifyListeners();
  }

  /// The shop has them as [rights] now. What is half done here stays on top.
  void adopt(Map<String, bool> rights) {
    if (mapEquals(rights, _saved)) return;
    final mine = changes;
    _saved = rights;
    _now = mine.isEmpty ? rights : {...rights, ...mine};
    notifyListeners();
  }

  void wasSaved() {
    _saved = _now;
    notifyListeners();
  }
}
