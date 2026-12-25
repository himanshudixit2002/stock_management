import 'dart:math' as math;

import '../services/parcel_service.dart';

/// What became of a piece that is not in the parcel.
enum Missing { later, back, broken, lost }

/// The count of one of the goods in a parcel, while somebody unpacks it.
///
/// Every piece that did not come has an answer. Without one it comes later: that
/// is the only guess which writes nothing off.
class LineCount {
  const LineCount._(this.onTheWay, this.came, this._others);

  /// As it should be: all of it is there.
  const LineCount.all(int onTheWay) : this._(onTheWay, onTheWay, const {});

  final int onTheWay;

  /// Can be more than there should be.
  final int came;
  final Map<Missing, int> _others;

  int get missing => math.max(0, onTheWay - came);
  int get extra => math.max(0, came - onTheWay);
  bool get isAll => came == onTheWay;

  int of(Missing what) =>
      what == Missing.later ? missing - _settled : _others[what] ?? 0;

  int get _settled => _others.values.fold(0, (sum, many) => sum + many);

  /// The one answer for all that is missing. Null when they differ, or when
  /// nothing is missing.
  Missing? get only {
    if (missing == 0) return null;
    for (final what in Missing.values) {
      if (of(what) == missing) return what;
    }
    return null;
  }

  /// [many] came. What was said about the others stays as far as they are still
  /// missing. When all of them had one answer, a new missing one gets it too.
  LineCount withCame(int many) {
    final came = math.max(0, many);
    final missing = math.max(0, onTheWay - came);
    final same = only;
    if (same != null && same != Missing.later) {
      return LineCount._(
        onTheWay,
        came,
        missing == 0 ? const {} : {same: missing},
      );
    }
    var left = missing;
    final others = <Missing, int>{};
    for (final MapEntry(key: what, value: had) in _others.entries) {
      final keeps = math.min(had, left);
      if (keeps > 0) others[what] = keeps;
      left -= keeps;
    }
    return LineCount._(onTheWay, came, others);
  }

  /// All that is missing is [what].
  LineCount withAll(Missing what) => LineCount._(
    onTheWay,
    came,
    what == Missing.later || missing == 0 ? const {} : {what: missing},
  );

  /// [many] of the missing ones are [what]. What is left without an answer comes
  /// later; when too many have one, the other answers give some up.
  LineCount withPart(Missing what, int many) {
    if (what == Missing.later) return this;
    final wanted = many.clamp(0, missing);
    var left = missing - wanted;
    final others = <Missing, int>{};
    for (final other in const [Missing.back, Missing.broken, Missing.lost]) {
      if (other == what) {
        if (wanted > 0) others[other] = wanted;
        continue;
      }
      final keeps = math.min(_others[other] ?? 0, left);
      if (keeps > 0) others[other] = keeps;
      left -= keeps;
    }
    return LineCount._(onTheWay, came, others);
  }

  ParcelAnswer get answer => ParcelAnswer(
    came: came,
    back: of(Missing.back),
    broken: of(Missing.broken),
    lost: of(Missing.lost),
  );
}
