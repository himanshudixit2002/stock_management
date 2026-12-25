import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/right_needs.dart';
import 'package:stock_management/config/shop_rooms.dart';
import 'package:stock_management/models/role_model.dart';

void main() {
  final none = AppPermissions.allFalse();
  final roles = {for (final r in RoleModel.defaultRoles('c')) r.id: r};
  Set<String> on(Map<String, bool> rights) => {
    for (final e in rights.entries)
      if (e.value) e.key,
  };
  Map<String, RoomLight> house(Map<String, bool> rights) => {
    for (final room in ShopRooms.all) room.id: ShopRooms.lightOf(room, rights),
  };
  Set<String> lit(Map<String, bool> rights) => {
    for (final e in house(rights).entries)
      if (e.value == RoomLight.on) e.key,
  };

  test('every right is in one room, or said to be in none', () {
    final places = <String, List<String>>{
      for (final key in AppPermissions.allKeys) key: [],
    };
    for (final room in ShopRooms.all) {
      expect(room.core.intersection(room.more), isEmpty, reason: room.id);
      for (final right in room.rights) {
        places[right]!.add(room.id);
      }
    }
    for (final right in {...ShopRooms.everywhere, ...ShopRooms.noRoom}) {
      places[right]!.add('-');
    }
    for (final MapEntry(:key, :value) in places.entries) {
      expect(value, hasLength(1), reason: '$key is in $value');
    }
  });

  test('a room alone holds all that its work needs', () {
    for (final room in ShopRooms.all) {
      final rights = ShopRooms.switched(none, room, open: true);
      for (final right in on(rights)) {
        expect(
          on(rights),
          containsAll(RightNeeds.neededFor(right)),
          reason: '${room.name}: $right',
        );
      }
      // No door leads into the owner's own things.
      expect(on(rights).intersection(AppPermissions.ownersOnly), isEmpty);
    }
  });

  test('opening one room lights that one and no other', () {
    for (final room in ShopRooms.all) {
      final rights = ShopRooms.switched(none, room, open: true);
      expect(lit(rights), contains(room.id));
      for (final MapEntry(:key, :value) in house(rights).entries) {
        if (key == room.id) continue;
        expect(value, RoomLight.off, reason: '${room.id} lights $key');
      }
    }
  });

  test('nobody sees buying prices without the cupboard', () {
    for (final room in ShopRooms.all) {
      final rights = ShopRooms.switched(none, room, open: true);
      expect(
        rights[AppPermissions.viewCosts],
        room.id == ShopRooms.cupboard.id,
        reason: room.name,
      );
    }
  });

  test('closing takes back what opening gave', () {
    for (final room in ShopRooms.all) {
      final open = ShopRooms.switched(none, room, open: true);
      final closed = ShopRooms.switched(open, room, open: false);
      expect(on(closed), ShopRooms.everywhere, reason: room.name);
    }
  });

  test('closing one leaves the others as they are', () {
    for (final first in ShopRooms.all) {
      for (final second in ShopRooms.all) {
        if (first.id == second.id) continue;
        final one = ShopRooms.switched(none, first, open: true);
        final both = ShopRooms.switched(one, second, open: true);
        expect(lit(both), {first.id, second.id});
        final back = ShopRooms.switched(both, second, open: false);
        expect(
          on(back),
          on(one),
          reason: '${second.name} closed, ${first.name} open',
        );
      }
    }
  });

  test('the ready roles look as an owner would say it', () {
    expect(house(roles['staff']!.permissions), {
      'counter': RoomLight.on,
      'godown': RoomLight.on,
      'prices': RoomLight.off,
      'khata': RoomLight.off,
      // Sees suppliers and orders, and can take lists away in a file.
      'buying': RoomLight.half,
      'cupboard': RoomLight.half,
      'eraser': RoomLight.off,
      'bench': RoomLight.off,
    });
    expect(house(roles['manager']!.permissions), {
      'counter': RoomLight.on,
      'godown': RoomLight.on,
      'prices': RoomLight.on,
      'khata': RoomLight.half,
      'buying': RoomLight.on,
      'cupboard': RoomLight.on,
      'eraser': RoomLight.on,
      'bench': RoomLight.off,
    });
    final viewer = house(roles['viewer']!.permissions);
    expect(viewer['cupboard'], RoomLight.on);
    expect(viewer['prices'], RoomLight.off);
    expect(viewer['eraser'], RoomLight.off);
    expect(lit(AppPermissions.allTrue()), hasLength(ShopRooms.all.length));
  });

  test('two sentences say what matters most', () {
    final staff = ShopRooms.sentences(roles['staff']!.permissions);
    expect(staff.can, [
      'sell',
      'take money',
      'add stock',
      'take lists away in a file',
    ]);
    expect(staff.cannot, [
      'see what you pay and earn',
      'cancel a bill',
      'give money back',
      'change prices',
      'correct the stock',
    ]);
    expect(ShopRooms.sentences(AppPermissions.allTrue()).cannot, isEmpty);
    final looks = {...none, AppPermissions.viewProducts: true};
    expect(ShopRooms.sentences(looks).can, ['see the goods']);
    expect(ShopRooms.sentences(none).can, isEmpty);
  });

  test('a shop that repairs nothing has no repair bench', () {
    bool shows(FeatureEntry e) =>
        !FeatureMap.hiddenForNewWorkspaces.contains(e.id);
    bool used(String right) => ShopRooms.isUsed(right, shows);

    expect(
      [for (final room in ShopRooms.of(used)) room.id],
      ['counter', 'godown', 'prices', 'khata', 'buying', 'cupboard', 'eraser'],
    );
    // Both the page itself and the work behind it.
    expect(used(AppPermissions.viewQuotations), isFalse);
    expect(used(AppPermissions.convertQuotations), isFalse);
    expect(used(AppPermissions.manageCreditLimits), isFalse);
    expect(used(AppPermissions.useFastPos), isTrue);
    expect(used(AppPermissions.viewCosts), isTrue);
    expect(
      ShopRooms.sentences(none, used: used).cannot,
      isNot(contains('repair')),
    );
  });

  test('a job opens the rooms it says', () {
    Set<String> rooms(String id) =>
        lit((ShopRooms.jobOf(id)!.roleIn('c') ?? roles[id]!).permissions);

    expect(rooms('job_counter'), {'counter'});
    expect(rooms('job_godown'), {'godown'});
    expect(rooms('staff'), {'counter', 'godown'});
    expect(rooms('job_accountant'), {'khata', 'cupboard'});
    for (final job in ShopRooms.jobs) {
      final made = job.roleIn('c');
      expect(made == null, roles.containsKey(job.roleId), reason: job.name);
      if (made == null) continue;
      expect(made.name, job.name);
      expect(made.isSystem, isFalse, reason: 'the shop may change it');
      expect(
        on(made.permissions).intersection(AppPermissions.ownersOnly),
        isEmpty,
      );
    }
    expect(
      ShopRooms.inWords(
        ShopRooms.jobOf('job_accountant')!.roleIn('c')!.permissions,
      ),
      'Khata, Your cupboard',
    );
  });
}
