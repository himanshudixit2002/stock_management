import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show mapEquals, setEquals;

import 'parse_helpers.dart';
import 'stock_places.dart';

/// A place that was closed. Its goods went to another one, and can come back.
class ClosedPlace {
  const ClosedPlace({
    required this.name,
    required this.id,
    required this.to,
    required this.at,
    this.byName = '',
    this.pieces = 0,
    this.wasMain = false,
    this.spot = -1,
  });

  factory ClosedPlace.fromMap(String name, Map<String, dynamic> map) =>
      ClosedPlace(
        name: name,
        id: safeString(map['id']),
        to: safeString(map['to']),
        at: safeTimestamp(map['at']),
        byName: safeString(map['by']),
        pieces: safeInt(map['pieces']),
        wasMain: safeBool(map['main']),
        spot: safeInt(map['spot'], -1),
      );

  final String name;

  /// What went where is written down under this.
  final String id;

  /// The place that took its goods, by the name it had then.
  final String to;
  final DateTime at;
  final String byName;

  /// How much lay there on that day.
  final int pieces;

  /// Bills took their goods from here.
  final bool wasMain;

  /// Where it stood among the places, to stand there again. Below zero when
  /// nobody wrote it down.
  final int spot;

  Map<String, Object> toMap() => {
    'id': id,
    'to': to,
    'at': Timestamp.fromDate(at),
    'by': byName,
    if (pieces > 0) 'pieces': pieces,
    if (wasMain) 'main': true,
    if (spot >= 0) 'spot': spot,
  };
}

/// The names places had before, and what they are called now.
///
/// "Godown" is called "Back room" from one moment to the next, but a bill that
/// waits for the internet, a parcel on the way, an open count and a product that
/// was not written anew yet still say Godown. So the shop keeps "Godown is called
/// Back room now" (`settings.oldPlaceNames`), and everything that is read or
/// written asks here. Nothing is wrong while the goods are being written anew,
/// however long that takes.
class PlaceNames {
  PlaceNames(
    this._old,
    Iterable<String> places, {
    Iterable<ClosedPlace> closed = const [],
  }) : _places = places.toSet(),
       _closed = {for (final place in closed) place.name: place};

  /// From the `settings` of a shop, as they are stored.
  factory PlaceNames.from(Map<String, dynamic> settings) => PlaceNames(
    {
      for (final MapEntry(:key, :value) in safeMap(
        settings['oldPlaceNames'],
      ).entries)
        if (safeString(value).trim() case final now when now.isNotEmpty)
          key: now,
    },
    [
      if (settings['locations'] case final List<dynamic> places)
        for (final place in places) '$place',
    ],
    closed: [
      for (final MapEntry(:key, :value) in safeMap(
        settings['closedPlaces'],
      ).entries)
        ClosedPlace.fromMap(key, safeMap(value)),
    ],
  );

  /// Those of the shop that is open. `SettingsProvider` keeps them.
  static PlaceNames now = PlaceNames(const {}, const []);

  /// Told when [learn] found newer names than the app had, with the settings of
  /// the shop they stand in.
  static void Function(String shopId, Map<String, dynamic> settings)? onLearned;

  final Map<String, String> _old;
  final Set<String> _places;
  final Map<String, ClosedPlace> _closed;

  /// Places nobody could tell anything of: goods can lie in one that was only
  /// taken off the list. Asked once.
  final _asked = <String>{};

  /// Those that were closed, by their name.
  Map<String, ClosedPlace> get closed => _closed;

  /// Whether [name] is one from before, for goods that are somewhere else now.
  bool isOld(String name) => !_places.contains(name) && _old.containsKey(name);

  /// Where goods of [place] stand now: under its new name, or in the place that
  /// took them when it was closed.
  String of(String place) {
    var name = place;
    // Step by step, since a place can be called what another was called once.
    for (var i = 0; i < _old.length && !_places.contains(name); i++) {
      final next = _old[name];
      if (next == null) break;
      name = next;
    }
    return name;
  }

  /// What a line of the past says. A place with a new name is read by that; one
  /// that was closed keeps its own, since that is where it happened.
  String said(String stored) =>
      _old.isEmpty ? stored : stored.split(' → ').map(_then).join(' → ');

  String _then(String place) {
    var name = place;
    for (var i = 0; i < _old.length && !_places.contains(name); i++) {
      final next = _old[name];
      if (next == null || _closed.containsKey(name)) break;
      name = next;
    }
    return name;
  }

  /// The place that is meant by [said], written any way, when that is a name
  /// from before.
  String? meant(String said) {
    String plain(String name) =>
        name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final name = plain(said);
    final old = _old.keys.where((place) => plain(place) == name).firstOrNull;
    return old == null ? null : of(old);
  }

  /// [counts] of a product by place, under the names of today. The same map when
  /// nothing in it has another name.
  Map<String, int> join(Map<String, int> counts) {
    if (!counts.keys.any(isOld)) return counts;
    final joined = <String, int>{};
    counts.forEach((place, n) {
      joined.update(of(place), (had) => had + n, ifAbsent: () => n);
    });
    return joined;
  }

  /// The racks of a product or a category. Those of a closed place are gone: B1
  /// in the godown says nothing about the shop.
  Map<String, String> racks(Map<String, String> racks) => !racks.keys.any(isOld)
      ? racks
      : {
          for (final MapEntry(key: place, value: rack) in racks.entries)
            if (isOld(place) && _then(place) == of(place)) of(place): rack,
          // Said since, so it counts.
          for (final MapEntry(key: place, value: rack) in racks.entries)
            if (!isOld(place)) place: rack,
        };

  /// Reads the names anew inside [txn] when a product lies somewhere this phone
  /// has never heard of: a place got another name since the app was opened here.
  /// Taken for an empty shelf, a sale would have corrected the count first, and
  /// the shop had the goods twice.
  ///
  /// [from] is where the goods are to be taken. One that has none there may have
  /// been carried away: the place was closed, and nothing in the product tells of
  /// it.
  ///
  /// [always] for what was written down some time ago and is only sent now.
  static Future<void> learn(
    Transaction txn,
    DocumentReference<Map<String, dynamic>> shop,
    Iterable<Map<String, dynamic>?> products, {
    Iterable<String> from = const [],
    bool always = false,
  }) async {
    final wanted = {
      for (final place in from)
        if (place.isNotEmpty && isShelf(place)) now.of(place),
    };
    bool isNews(Map<String, dynamic>? product) {
      if (_newIn(product).isNotEmpty) return true;
      final lies = countsOf(product?['locationQuantities']);
      return lies.isNotEmpty && wanted.any((p) => !lies.containsKey(p));
    }

    if (!always && (now._places.isEmpty || !products.any(isNews))) return;
    _hear(shop, (await txn.get(shop)).data());
  }

  /// The same for a page that listens to its goods while somebody else gives
  /// their place another name. Before the numbers are shown: looked up under the
  /// old name there are none, and whoever counted 35 where "0 should be" would
  /// have written 35 up.
  static Future<void> learnNow(
    DocumentReference<Map<String, dynamic>> shop,
    Iterable<Map<String, dynamic>?> products,
  ) async {
    if (now._places.isEmpty) return;
    final asked = now._asked;
    final strange = {for (final product in products) ..._newIn(product)}
      ..removeAll(asked);
    if (strange.isEmpty) return;
    asked.addAll(strange);
    try {
      final doc = await shop
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 6));
      _hear(shop, doc.data());
    } catch (_) {
      asked.removeAll(strange);
    }
  }

  /// Places of [product] that this phone has never heard of.
  static Iterable<String> _newIn(Map<String, dynamic>? product) =>
      safeMap(product?['locationQuantities']).keys.where(
        (place) =>
            isShelf(place) &&
            !now._places.contains(place) &&
            !now._old.containsKey(place),
      );

  static void _hear(
    DocumentReference<Map<String, dynamic>> shop,
    Map<String, dynamic>? data,
  ) {
    final settings = safeMap(data?['settings']);
    if (settings.isEmpty) return;
    final fresh = PlaceNames.from(settings);
    if (fresh.isLike(now)) return;
    now = fresh;
    // Not in the middle of the booking: a page that is drawn anew has no
    // business in there.
    scheduleMicrotask(() => onLearned?.call(shop.id, settings));
  }

  /// Why nothing can be counted in [place] any more, or sent there: it was
  /// closed, and its goods are among those of another one. Null when it is open.
  String? whyClosed(String place) =>
      !_places.contains(place) && _then(place) != of(place)
      ? '$place is closed. Its goods are in ${of(place)} now.'
      : null;

  /// Whether the places are called the same in both.
  bool isLike(PlaceNames other) =>
      setEquals(_places, other._places) &&
      mapEquals(_old, other._old) &&
      setEquals(_closed.keys.toSet(), other._closed.keys.toSet());
}

/// How many pieces of a product are where, from its record. Empty places are
/// left out.
Map<String, int> countsOf(Object? places) => PlaceNames.now.join({
  for (final MapEntry(:key, :value) in safeMap(places).entries)
    if (safeInt(value) > 0) key: safeInt(value),
});
