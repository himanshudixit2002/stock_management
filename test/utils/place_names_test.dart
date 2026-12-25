import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/place_names.dart';

/// What the places of a shop are called now. The server has the same rules, see
/// `rag_backend/tests/test_places_renamed.py`.
void main() {
  PlaceNames names(
    Map<String, String> old,
    List<String> places, {
    Map<String, String> closed = const {},
  }) => PlaceNames.from({
    'locations': places,
    'oldPlaceNames': old,
    'closedPlaces': {
      for (final MapEntry(:key, :value) in closed.entries)
        key: {'id': 'x', 'to': value, 'at': Timestamp(1, 0), 'pieces': 4},
    },
  });

  test('a new name, two in a row, and one that is not known', () {
    final now = names({'Godown': 'Shed', 'Shed': 'Attic'}, ['Shop', 'Attic']);
    expect(now.of('Godown'), 'Attic');
    expect(now.of('Shed'), 'Attic');
    expect(now.of('Shop'), 'Shop');
    expect(now.of('Main'), 'Main');
    expect(now.of(''), '');
    expect(now.said('Godown → Shop'), 'Attic → Shop');
    expect(now.isOld('Shed'), isTrue);
    expect(now.isOld('Main'), isFalse);
    expect(now.meant(' godown '), 'Attic');
    expect(now.meant('shop'), isNull);
  });

  test('round in a circle, or to nothing, it ends', () {
    expect(names({'A': 'B', 'B': 'A'}, []).of('A'), isIn(['A', 'B']));
    expect(names({'A': ' '}, ['B']).of('A'), 'A');
    // There is a place of that name again.
    expect(names({'A': 'B'}, ['A', 'B']).of('A'), 'A');
  });

  test('a closed place: its goods are elsewhere, its past is its own', () {
    final now = names(
      {'Old shop': 'Shop 2', 'Shop 2': 'Shop'},
      ['Shop'],
      closed: {'Shop 2': 'Shop'},
    );
    expect(now.of('Shop 2'), 'Shop');
    expect(now.said('Shop 2 → Shop'), 'Shop 2 → Shop');
    // What it was called when it was closed.
    expect((now.of('Old shop'), now.said('Old shop')), ('Shop', 'Shop 2'));
    final closed = now.closed['Shop 2']!;
    expect((closed.to, closed.pieces, closed.wasMain), ('Shop', 4, false));
    expect(ClosedPlace.fromMap('Shop 2', {...closed.toMap()}).at, closed.at);
  });

  test('pieces are added up, and racks go along with a new name only', () {
    final now = names(
      {'Godown': 'Shed', 'Shop 2': 'Shop'},
      ['Shop', 'Shed'],
      closed: {'Shop 2': 'Shop'},
    );
    final counts = {'Godown': 4, 'Shed': 2, 'Shop': 1, 'Shop 2': 5};
    expect(now.join(counts), {'Shed': 6, 'Shop': 6});
    expect(now.racks({'Godown': 'B1', 'Shop 2': 'C2'}), {'Shed': 'B1'});
    // Said since, it counts.
    expect(now.racks({'Godown': 'B1', 'Shed': 'A4'}), {'Shed': 'A4'});
    final same = {'Shop': 1};
    expect(identical(now.join(same), same), isTrue);
  });

  test('settings that are not there, or are something else', () {
    for (final stored in <Map<String, dynamic>>[
      const {},
      const {'oldPlaceNames': null, 'locations': null, 'closedPlaces': 'x'},
      const {'oldPlaceNames': [], 'locations': 'Shop'},
    ]) {
      final now = PlaceNames.from(stored);
      expect(now.of('Shop'), 'Shop');
      expect(now.said('A → B'), 'A → B');
      expect(now.closed, isEmpty);
    }
  });

  test('a product from the database', () {
    PlaceNames.now = names({'Godown': 'Shed'}, ['Shop', 'Shed']);
    addTearDown(() => PlaceNames.now = PlaceNames(const {}, const []));
    expect(
      countsOf({'Godown': 4.0, 'Shed': '3', 'Shop': 0, 'x': -2, 'y': null}),
      {'Shed': 7},
    );
    expect(countsOf(null), isEmpty);
    expect(countsOf('x'), isEmpty);
  });
}
