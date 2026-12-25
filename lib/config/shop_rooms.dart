import '../models/role_model.dart';
import 'feature_map.dart';
import 'permissions.dart';
import 'right_needs.dart';

/// How a room looks to somebody.
enum RoomLight {
  /// Theirs: all the work of this room.
  on,

  /// They can do some of it. Roles from before the rooms are often so.
  half,

  /// Closed.
  off,
}

/// A part of the shop that a key opens.
///
/// There are more than a hundred rights and nobody can say from them what a
/// helper may do. Everybody can say who goes into the godown and who opens the
/// cupboard with the money, so each right belongs to one room.
class ShopRoom {
  const ShopRoom({
    required this.id,
    required this.name,
    required this.line,
    required this.core,
    required this.more,
  });

  final String id;
  final String name;

  /// What is done there, in a few words.
  final String line;

  /// What makes somebody work here. With all of these the light is on.
  final Set<String> core;

  /// Goes with it, or is for features not every shop uses.
  final Set<String> more;

  Set<String> get rights => {...core, ...more};
}

/// Something people ask about a helper: "Can they see what I earn?"
class ShopAbility {
  const ShopAbility(this.words, this.rights);

  /// After "They can" and after "They cannot".
  final String words;

  /// One of these is enough.
  final List<String> rights;

  bool isIn(Map<String, bool> has) => rights.any((r) => has[r] ?? false);
}

/// What somebody does in the shop. The owner picks one of these pictures and
/// has never to think about a right.
///
/// Behind each is a role. The ready ones every shop has; a job with [rooms] gets
/// its role the first time somebody is given it, and from then on it is the
/// shop's own, to be changed like any other.
class ShopJob {
  const ShopJob({
    required this.roleId,
    required this.name,
    required this.line,
    this.rooms = const {},
  });

  final String roleId;
  final String name;
  final String line;

  /// The rooms it opens, for one that is no ready role.
  final Set<String> rooms;

  /// The role for it, for a shop that does not have it yet. Null for a ready
  /// role.
  RoleModel? roleIn(String companyId) {
    if (rooms.isEmpty) return null;
    final now = DateTime.now();
    return RoleModel(
      id: roleId,
      name: name,
      description: line,
      permissions: rooms.fold<Map<String, bool>>(
        AppPermissions.allFalse(),
        (rights, id) =>
            ShopRooms.switched(rights, ShopRooms.byId(id), open: true),
      ),
      companyId: companyId,
      createdAt: now,
      updatedAt: now,
    );
  }
}

class ShopRooms {
  ShopRooms._();

  /// Everybody who works here sees the goods. They say nothing about a room.
  static const Set<String> everywhere = {
    AppPermissions.viewProducts,
    AppPermissions.viewDashboard,
  };

  static const counter = ShopRoom(
    id: 'counter',
    name: 'Counter',
    line: 'Sells, and takes the money',
    core: {
      AppPermissions.useFastPos,
      AppPermissions.createInvoices,
      AppPermissions.viewInvoices,
      AppPermissions.recordPayments,
      AppPermissions.viewCustomers,
    },
    more: {
      AppPermissions.addCustomers,
      AppPermissions.viewPriceLists,
      AppPermissions.viewReturns,
      AppPermissions.createReturns,
      AppPermissions.viewRegisterSessions,
      AppPermissions.manageRegisterSessions,
      AppPermissions.viewQuotations,
      AppPermissions.manageQuotations,
      AppPermissions.convertQuotations,
      AppPermissions.viewSalesOrders,
      AppPermissions.createSalesOrders,
      AppPermissions.viewRecurringInvoices,
      AppPermissions.manageRecurringInvoices,
    },
  );

  static const godown = ShopRoom(
    id: 'godown',
    name: 'Godown',
    line: 'Goods in and out, moved and counted',
    core: {
      AppPermissions.stockIn,
      AppPermissions.stockOut,
      AppPermissions.damage,
      AppPermissions.transfer,
      AppPermissions.viewStockHolds,
    },
    more: {
      AppPermissions.bulkStockIn,
      AppPermissions.holdStock,
      AppPermissions.releaseStock,
      AppPermissions.manageStockTakes,
      AppPermissions.viewExpiryAlerts,
      AppPermissions.manageBatches,
      AppPermissions.viewSerials,
      AppPermissions.manageSerials,
      AppPermissions.viewTransferOrders,
      AppPermissions.createTransferOrders,
      AppPermissions.dispatchTransferOrders,
      AppPermissions.receiveTransferOrders,
      AppPermissions.receivePurchaseOrders,
      AppPermissions.viewRequisitions,
      AppPermissions.createRequisitions,
      AppPermissions.confirmSalesOrders,
      AppPermissions.dispatchSalesOrders,
      AppPermissions.deliverSalesOrders,
      AppPermissions.viewShipments,
      AppPermissions.manageShipments,
      AppPermissions.dispatchShipments,
      AppPermissions.viewBoms,
      AppPermissions.buildAssemblies,
      AppPermissions.viewJobWork,
      AppPermissions.issueJobWork,
      AppPermissions.receiveJobWork,
    },
  );

  static const prices = ShopRoom(
    id: 'prices',
    name: 'Price tags',
    line: 'Adds goods, and changes selling prices',
    core: {
      AppPermissions.addProducts,
      AppPermissions.editProducts,
      AppPermissions.manageCategories,
    },
    more: {
      AppPermissions.printLabels,
      AppPermissions.bulkEdit,
      AppPermissions.importData,
      AppPermissions.managePriceLists,
    },
  );

  static const khata = ShopRoom(
    id: 'khata',
    name: 'Khata',
    line: 'Who owes, and how much they may owe',
    core: {AppPermissions.viewCreditControl, AppPermissions.editCustomers},
    more: {AppPermissions.manageCreditLimits},
  );

  static const buying = ShopRoom(
    id: 'buying',
    name: 'Buying',
    line: 'Suppliers, and what to buy',
    core: {
      AppPermissions.viewVendors,
      AppPermissions.viewPurchaseOrders,
      AppPermissions.createPurchaseOrders,
      AppPermissions.viewReorderSuggestions,
    },
    more: {
      AppPermissions.editPurchaseOrders,
      AppPermissions.addVendors,
      AppPermissions.editVendors,
      AppPermissions.approvePurchaseOrders,
      AppPermissions.approveRequisitions,
      AppPermissions.viewStockForecast,
      AppPermissions.manageBoms,
      AppPermissions.manageJobWork,
    },
  );

  static const cupboard = ShopRoom(
    id: 'cupboard',
    name: 'Your cupboard',
    line: 'What you pay, what you earn, all reports',
    core: {AppPermissions.viewCosts, AppPermissions.viewReports},
    more: {
      AppPermissions.exportData,
      AppPermissions.viewTaxReports,
      AppPermissions.viewDeadStock,
      AppPermissions.viewVendorScorecard,
      AppPermissions.viewAuditLog,
      AppPermissions.viewActivityTimeline,
      AppPermissions.viewLandedCosts,
      AppPermissions.manageLandedCosts,
      AppPermissions.viewExpenses,
      AppPermissions.manageExpenses,
      AppPermissions.viewBudgets,
      AppPermissions.manageBudgets,
      AppPermissions.viewCommissions,
      AppPermissions.manageCommissions,
    },
  );

  static const eraser = ShopRoom(
    id: 'eraser',
    name: 'Eraser',
    line: 'Cancels bills, gives money back, deletes',
    core: {
      AppPermissions.editInvoices,
      AppPermissions.processReturns,
      AppPermissions.adjustStock,
    },
    more: {
      AppPermissions.deleteInvoices,
      AppPermissions.approveReturns,
      AppPermissions.rejectReturns,
      AppPermissions.editSalesOrders,
      AppPermissions.deleteSalesOrders,
      AppPermissions.cancelSalesOrders,
      AppPermissions.deletePurchaseOrders,
      AppPermissions.cancelPurchaseOrders,
      AppPermissions.deleteProducts,
      AppPermissions.deleteCustomers,
      AppPermissions.deleteVendors,
    },
  );

  static const bench = ShopRoom(
    id: 'bench',
    name: 'Repair bench',
    line: 'Takes in repairs, and gives them back',
    core: {
      AppPermissions.viewServiceJobs,
      AppPermissions.manageServiceJobs,
      AppPermissions.closeServiceJobs,
    },
    more: {},
  );

  static const List<ShopRoom> all = [
    counter,
    godown,
    prices,
    khata,
    buying,
    cupboard,
    eraser,
    bench,
  ];

  /// In no room: for the owner and a second owner. See
  /// [AppPermissions.ownersOnly].
  static const Set<String> noRoom = {
    ...AppPermissions.ownersOnly,
    AppPermissions.viewUsers,
    AppPermissions.manageNotificationSettings,
    AppPermissions.manageWarehouseZones,
  };

  static ShopRoom byId(String id) => all.firstWhere((room) => room.id == id);

  // --- What the shop uses -------------------------------------------------

  /// Whether [right] is for something this shop has switched on. [shows] says
  /// so for one page of the app.
  static bool isUsed(String right, bool Function(FeatureEntry entry) shows) {
    bool? asked(String key) {
      final pages = [
        ...FeatureMap.all.where((e) => e.permissionKey == key),
        // Who owes is on the page of a shop that sets no limits.
        ...FeatureMap.parts.where(
          (e) => e.permissionKey == key || e.orPermissions.contains(key),
        ),
      ];
      return pages.isEmpty ? null : pages.any(shows);
    }

    return asked(right) ??
        !RightNeeds.neededFor(right).any((need) => asked(need) == false);
  }

  /// The rooms of a shop that uses [used]. A shop that repairs nothing has no
  /// repair bench.
  static List<ShopRoom> of(bool Function(String right) used) => [
    for (final room in all)
      if (room.core.any(used)) room,
  ];

  // --- Lights -------------------------------------------------------------

  static bool _always(String _) => true;

  /// How [room] looks to somebody with [has].
  ///
  /// Rights that are only there because another room cannot do without them do
  /// not light it: whoever sells takes goods out of stock, and is not in the
  /// godown.
  static RoomLight lightOf(
    ShopRoom room,
    Map<String, bool> has, {
    bool Function(String right) used = _always,
  }) {
    final here = {
      for (final right in room.rights)
        if (used(right) && (has[right] ?? false)) right,
    };
    if (here.isEmpty) return RoomLight.off;
    final core = room.core.where(used);
    if (core.every(here.contains)) return RoomLight.on;
    final neededElsewhere = {
      for (final other in all)
        if (other.id != room.id)
          for (final right in other.rights)
            if (has[right] ?? false) ...RightNeeds.neededFor(right),
    };
    return neededElsewhere.containsAll(here) ? RoomLight.off : RoomLight.half;
  }

  /// [has] with [room] opened or closed.
  ///
  /// Opening gives all of it, with what it needs. Closing takes away what is of
  /// this room, but nothing the other rooms cannot do without. What was only
  /// there for this room goes with it.
  static Map<String, bool> switched(
    Map<String, bool> has,
    ShopRoom room, {
    required bool open,
  }) {
    var next = {...has};
    if (open) {
      for (final right in {...everywhere, ...room.rights}) {
        next = RightNeeds.switched(next, right, true);
      }
      return next;
    }
    final keep = <String>{};
    final wereDark = <ShopRoom>[];
    for (final other in all) {
      if (other.id == room.id) continue;
      if (lightOf(other, has) == RoomLight.off) {
        wereDark.add(other);
        continue;
      }
      for (final right in other.rights) {
        if (has[right] ?? false) {
          keep.addAll([right, ...RightNeeds.neededFor(right)]);
        }
      }
    }
    for (final right in room.rights.difference(keep)) {
      next = RightNeeds.switched(next, right, false);
    }
    // What is left in the dark rooms was needed here, or by something that was.
    for (var more = true; more;) {
      final needed = {
        for (final e in next.entries)
          if (e.value) ...RightNeeds.neededFor(e.key),
      };
      final idle = [
        for (final other in wereDark)
          for (final right in other.rights)
            if ((next[right] ?? false) && !needed.contains(right)) right,
      ];
      for (final right in idle) {
        next[right] = false;
      }
      more = idle.isNotEmpty;
    }
    return next;
  }

  /// "Counter, Godown". Empty when every room is dark.
  static String inWords(
    Map<String, bool> has, {
    bool Function(String right) used = _always,
  }) => [
    for (final room in of(used))
      if (lightOf(room, has, used: used) == RoomLight.on) room.name,
  ].join(', ');

  // --- In two sentences ---------------------------------------------------

  /// In the order in which an owner asks.
  static const List<ShopAbility> abilities = [
    ShopAbility('sell', [
      AppPermissions.useFastPos,
      AppPermissions.createInvoices,
    ]),
    ShopAbility('take money', [AppPermissions.recordPayments]),
    ShopAbility('see what you pay and earn', [AppPermissions.viewCosts]),
    ShopAbility('cancel a bill', [AppPermissions.editInvoices]),
    ShopAbility('give money back', [AppPermissions.processReturns]),
    ShopAbility('add stock', [AppPermissions.stockIn]),
    ShopAbility('change prices', [
      AppPermissions.editProducts,
      AppPermissions.bulkEdit,
      AppPermissions.managePriceLists,
    ]),
    ShopAbility('correct the stock', [AppPermissions.adjustStock]),
    ShopAbility('order from suppliers', [AppPermissions.createPurchaseOrders]),
    ShopAbility('see the reports', [AppPermissions.viewReports]),
    ShopAbility('see who owes', [
      AppPermissions.viewCreditControl,
      AppPermissions.viewReports,
    ]),
    ShopAbility('take lists away in a file', [AppPermissions.exportData]),
    ShopAbility('delete things', [
      AppPermissions.deleteProducts,
      AppPermissions.deleteInvoices,
      AppPermissions.deleteCustomers,
      AppPermissions.deleteVendors,
      AppPermissions.deleteSalesOrders,
    ]),
    ShopAbility('repair', [AppPermissions.manageServiceJobs]),
    ShopAbility('see the goods', [AppPermissions.viewProducts]),
  ];

  /// What somebody can and cannot do, the most asked first.
  static ({List<String> can, List<String> cannot}) sentences(
    Map<String, bool> has, {
    bool Function(String right) used = _always,
    int atMost = 5,
  }) {
    final asked = [
      for (final ability in abilities)
        if (ability.rights.any(used)) ability,
    ];
    final can = [
      for (final ability in asked)
        if (ability.isIn(has)) ability.words,
    ];
    return (
      can: [
        for (final words in can.take(atMost))
          // Goes without saying when there is anything else.
          if (words != 'see the goods' || can.length == 1) words,
      ],
      cannot: [
        for (final ability in asked)
          if (!ability.isIn(has)) ability.words,
      ].take(atMost).toList(),
    );
  }

  // --- Jobs ---------------------------------------------------------------

  static const List<ShopJob> jobs = [
    ShopJob(
      roleId: 'job_counter',
      name: 'At the counter',
      line: 'Sells, and takes the money',
      rooms: {'counter'},
    ),
    ShopJob(
      roleId: 'job_godown',
      name: 'In the godown',
      line: 'Goods in, out, moved and counted',
      rooms: {'godown'},
    ),
    ShopJob(
      roleId: RoleModel.staffRoleId,
      name: 'Counter and godown',
      line: 'Sells, and does the stock',
    ),
    ShopJob(
      roleId: RoleModel.managerRoleId,
      name: 'Runs the shop',
      line: 'Everything but people and settings',
    ),
    ShopJob(
      roleId: 'job_accountant',
      name: 'My accountant',
      line: 'Reports, tax, and who owes',
      rooms: {'khata', 'cupboard'},
    ),
    ShopJob(
      roleId: RoleModel.viewerRoleId,
      name: 'Only looks',
      line: 'Sees it all, and changes nothing',
    ),
  ];

  /// What a role is called on a page: the owner's own word for it, or else what
  /// one does with it. "Staff" and "Viewer" said nothing about that.
  static String nameOf(String roleId, String stored) {
    if (stored.isNotEmpty && stored != RoleModel.readyName(roleId)) {
      return stored;
    }
    return jobOf(roleId)?.name ??
        switch (roleId) {
          RoleModel.ownerRoleId => 'Owner',
          RoleModel.adminRoleId => 'Second owner',
          _ => stored,
        };
  }

  static ShopJob? jobOf(String roleId) =>
      jobs.where((job) => job.roleId == roleId).firstOrNull;
}
