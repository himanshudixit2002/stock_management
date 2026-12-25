import 'package:cloud_firestore/cloud_firestore.dart';
import '../config/permissions.dart';
import '../utils/parse_helpers.dart';

class RoleModel {
  final String id;
  final String name;
  final String description;
  final Map<String, bool> permissions;
  final bool isSystem;
  final String companyId;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Whose own key this is, or empty for a role that several people can have.
  final String personUid;

  /// The role an own key began as.
  final String basedOn;

  const RoleModel({
    required this.id,
    required this.name,
    this.description = '',
    required this.permissions,
    this.isSystem = false,
    required this.companyId,
    required this.createdAt,
    required this.updatedAt,
    this.personUid = '',
    this.basedOn = '',
  });

  bool hasPermission(String key) => permissions[key] ?? false;

  /// Made for one person, because what they may do is like no role.
  bool get isOwnKey => personUid.isNotEmpty;

  /// The two that may do everything, whatever stands in [permissions]: neither
  /// the app nor the database looks at a switch for them.
  bool get isFull => fullIds.contains(id);

  /// What another role takes over from this one. Not the rights that open all
  /// the others: a copy of Admin was one more master key, under a harmless name.
  Map<String, bool> get permissionsToCopy => {
    ...permissions,
    for (final key in AppPermissions.ownersOnly) key: false,
  };

  int get enabledCount => permissions.values.where((v) => v).length;
  int get totalCount => AppPermissions.all.length;

  factory RoleModel.fromMap(Map<String, dynamic> map, {required String id}) {
    Map<String, bool> perms = AppPermissions.allFalse();
    if (map['permissions'] is Map) {
      final raw = map['permissions'] as Map;
      for (final entry in raw.entries) {
        perms[safeString(entry.key)] = safeBool(entry.value);
      }
      perms[AppPermissions.viewCosts] = AppPermissions.costsIn(raw);
    }

    return RoleModel(
      id: id,
      name: safeString(map['name']),
      description: safeString(map['description']),
      permissions: perms,
      isSystem: safeBool(map['isSystem']),
      companyId: safeString(map['companyId']),
      createdAt: safeTimestamp(map['createdAt']),
      updatedAt: safeTimestamp(map['updatedAt']),
      personUid: safeString(map['personUid']),
      basedOn: safeString(map['basedOn']),
    );
  }

  Map<String, dynamic> toMap() => {
    'name': name,
    'description': description,
    'permissions': permissions,
    'isSystem': isSystem,
    'companyId': companyId,
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': Timestamp.fromDate(updatedAt),
    if (isOwnKey) ...{'personUid': personUid, 'basedOn': basedOn},
  };

  RoleModel copyWith({
    String? id,
    String? name,
    String? description,
    Map<String, bool>? permissions,
    bool? isSystem,
    String? companyId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return RoleModel(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      permissions: permissions ?? this.permissions,
      isSystem: isSystem ?? this.isSystem,
      companyId: companyId ?? this.companyId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      personUid: personUid,
      basedOn: basedOn,
    );
  }

  // ---------------------------------------------------------------------------
  // System role IDs (well-known, used for seeding and migration)
  // ---------------------------------------------------------------------------
  static const String ownerRoleId = 'owner';
  static const String adminRoleId = 'admin';
  static const String managerRoleId = 'manager';
  static const String staffRoleId = 'staff';
  static const String viewerRoleId = 'viewer';
  static const Set<String> fullIds = {ownerRoleId, adminRoleId};

  /// What the ready roles are called. The role on an account ('admin', 'staff')
  /// does not say it: the owner's is 'admin', and every role a shop made for
  /// itself is 'staff'. Empty for one of those.
  static String readyName(String roleId) => switch (roleId) {
    ownerRoleId => 'Owner',
    adminRoleId => 'Admin',
    managerRoleId => 'Manager',
    staffRoleId => 'Staff',
    viewerRoleId => 'Viewer',
    _ => '',
  };

  /// The id of the own key of [uid].
  static String ownKeyId(String uid) => 'p_$uid';

  /// Maps a roles collection document id to the user document `role` field.
  static String userRoleFieldForRoleId(String roleId) {
    switch (roleId) {
      case ownerRoleId:
      case adminRoleId:
        return 'admin';
      case managerRoleId:
        return 'manager';
      case viewerRoleId:
        return 'viewer';
      case staffRoleId:
        return 'staff';
      default:
        return 'staff';
    }
  }

  static List<RoleModel> defaultRoles(String companyId) {
    final now = DateTime.now();
    return [
      RoleModel(
        id: ownerRoleId,
        name: 'Owner',
        description: 'Full access to everything. Cannot be edited or deleted.',
        permissions: AppPermissions.allTrue(),
        isSystem: true,
        companyId: companyId,
        createdAt: now,
        updatedAt: now,
      ),
      RoleModel(
        id: adminRoleId,
        name: 'Admin',
        description:
            'Full access except company deletion. Can manage users and roles.',
        permissions: AppPermissions.allTrue(),
        isSystem: true,
        companyId: companyId,
        createdAt: now,
        updatedAt: now,
      ),
      RoleModel(
        id: managerRoleId,
        name: 'Manager',
        description:
            'Can approve orders and returns, manage products and stock, and '
            'see reports.',
        permissions: {
          ...AppPermissions.allFalse(),
          // Dashboard & Reports
          AppPermissions.viewDashboard: true,
          AppPermissions.viewReports: true,
          AppPermissions.viewCosts: true,
          AppPermissions.viewAuditLog: true,
          AppPermissions.viewActivityTimeline: true,
          // Products & Categories
          AppPermissions.viewProducts: true,
          AppPermissions.addProducts: true,
          AppPermissions.editProducts: true,
          AppPermissions.deleteProducts: true,
          AppPermissions.manageCategories: true,
          // Stock Operations
          AppPermissions.stockIn: true,
          AppPermissions.stockOut: true,
          AppPermissions.damage: true,
          AppPermissions.transfer: true,
          AppPermissions.adjustStock: true,
          AppPermissions.bulkStockIn: true,
          AppPermissions.bulkEdit: true,
          AppPermissions.holdStock: true,
          AppPermissions.releaseStock: true,
          AppPermissions.viewStockHolds: true,
          // Purchase Orders (full)
          AppPermissions.viewPurchaseOrders: true,
          AppPermissions.createPurchaseOrders: true,
          AppPermissions.editPurchaseOrders: true,
          AppPermissions.deletePurchaseOrders: true,
          AppPermissions.approvePurchaseOrders: true,
          AppPermissions.receivePurchaseOrders: true,
          AppPermissions.cancelPurchaseOrders: true,
          // Sales Orders (full)
          AppPermissions.viewSalesOrders: true,
          AppPermissions.createSalesOrders: true,
          AppPermissions.editSalesOrders: true,
          AppPermissions.deleteSalesOrders: true,
          AppPermissions.confirmSalesOrders: true,
          AppPermissions.dispatchSalesOrders: true,
          AppPermissions.deliverSalesOrders: true,
          AppPermissions.cancelSalesOrders: true,
          // Returns (full)
          AppPermissions.viewReturns: true,
          AppPermissions.createReturns: true,
          AppPermissions.approveReturns: true,
          AppPermissions.rejectReturns: true,
          AppPermissions.processReturns: true,
          // Customers
          AppPermissions.viewCustomers: true,
          AppPermissions.addCustomers: true,
          AppPermissions.editCustomers: true,
          AppPermissions.deleteCustomers: true,
          // Vendors
          AppPermissions.viewVendors: true,
          AppPermissions.addVendors: true,
          AppPermissions.editVendors: true,
          AppPermissions.deleteVendors: true,
          // Inventory
          AppPermissions.manageBatches: true,
          AppPermissions.manageStockTakes: true,
          AppPermissions.viewExpiryAlerts: true,
          AppPermissions.viewReorderSuggestions: true,
          AppPermissions.viewStockForecast: true,
          // Billing
          AppPermissions.viewInvoices: true,
          AppPermissions.createInvoices: true,
          AppPermissions.editInvoices: true,
          AppPermissions.deleteInvoices: true,
          AppPermissions.recordPayments: true,
          AppPermissions.viewPriceLists: true,
          AppPermissions.useFastPos: true,
          // Import / Export
          AppPermissions.importData: true,
          AppPermissions.exportData: true,
          // No user management or settings
        },
        isSystem: true,
        companyId: companyId,
        createdAt: now,
        updatedAt: now,
      ),
      RoleModel(
        id: staffRoleId,
        name: 'Staff',
        description:
            'Can do daily stock work and see products. Cannot approve or manage.',
        permissions: {
          ...AppPermissions.allFalse(),
          AppPermissions.viewDashboard: true,
          AppPermissions.viewProducts: true,
          AppPermissions.stockIn: true,
          AppPermissions.stockOut: true,
          AppPermissions.damage: true,
          AppPermissions.transfer: true,
          AppPermissions.holdStock: true,
          AppPermissions.viewPurchaseOrders: true,
          AppPermissions.viewSalesOrders: true,
          AppPermissions.viewStockHolds: true,
          AppPermissions.viewReturns: true,
          AppPermissions.viewCustomers: true,
          // Name and phone: somebody new stands at the counter.
          AppPermissions.addCustomers: true,
          AppPermissions.viewVendors: true,
          AppPermissions.viewExpiryAlerts: true,
          AppPermissions.viewInvoices: true,
          AppPermissions.createInvoices: true,
          AppPermissions.recordPayments: true,
          AppPermissions.viewPriceLists: true,
          AppPermissions.useFastPos: true,
          AppPermissions.exportData: true,
        },
        isSystem: true,
        companyId: companyId,
        createdAt: now,
        updatedAt: now,
      ),
      RoleModel(
        id: viewerRoleId,
        name: 'Viewer',
        description: 'Read-only access to products, reports, and dashboards.',
        permissions: {
          ...AppPermissions.allFalse(),
          AppPermissions.viewDashboard: true,
          AppPermissions.viewReports: true,
          AppPermissions.viewCosts: true,
          AppPermissions.viewProducts: true,
          AppPermissions.viewPurchaseOrders: true,
          AppPermissions.viewSalesOrders: true,
          AppPermissions.viewStockHolds: true,
          AppPermissions.viewReturns: true,
          AppPermissions.viewCustomers: true,
          AppPermissions.viewVendors: true,
          AppPermissions.viewInvoices: true,
          AppPermissions.viewExpiryAlerts: true,
          AppPermissions.viewReorderSuggestions: true,
          AppPermissions.viewStockForecast: true,
          AppPermissions.viewActivityTimeline: true,
        },
        isSystem: true,
        companyId: companyId,
        createdAt: now,
        updatedAt: now,
      ),
    ];
  }
}
