import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../config/permissions.dart';
import '../config/shop_rooms.dart';
import '../models/role_model.dart';
import '../models/user_model.dart';
import '../utils/error_helpers.dart';

class RoleProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  List<RoleModel> _roles = [];
  bool _isLoading = false;
  bool _isBackfilling = false;
  String? _errorMessage;
  String _companyId = '';
  StreamSubscription? _subscription;

  List<RoleModel> get roles => _roles;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  /// The roles somebody can be given. The ones made for one person only are not
  /// among them.
  List<RoleModel> get jobs => [
    for (final role in roles)
      if (!role.isOwnKey) role,
  ];

  /// What somebody does here: "At the counter", or "Cashier" when the owner named
  /// a role so. Empty when it is not one of this shop's.
  String nameOf(String roleId, {String role = ''}) {
    if (roleId.isEmpty) return role.isEmpty ? '' : UserModel.labelOfRole(role);
    var found = getRoleById(roleId);
    if (found != null && found.isOwnKey) {
      found = getRoleById(found.basedOn) ?? found;
    }
    return ShopRooms.nameOf(found?.id ?? roleId, found?.name ?? '');
  }

  RoleModel? getRoleById(String roleId) {
    final idx = _roles.indexWhere((r) => r.id == roleId);
    return idx == -1 ? null : _roles[idx];
  }

  CollectionReference get _rolesRef =>
      _firestore.collection('companies').doc(_companyId).collection('roles');

  void initialize({required String companyId}) {
    if (_companyId == companyId && _subscription != null) return;
    _subscription?.cancel();
    _subscription = null;
    if (_companyId != companyId) {
      _roles = [];
    }
    _companyId = companyId;
    // No workspace, no roles collection to watch. _rolesRef would be
    // companies//roles, which throws on an empty document id — and that throw
    // propagated out of app.dart's _initializeProviders into the permanent
    // "Could Not Load Data" screen, whose Retry re-ran the same failing call.
    // Reachable for real: leaveCompany writes companyId '' when you leave your
    // last workspace.
    if (companyId.isEmpty) {
      _roles = [];
      _errorMessage = null;
      notifyListeners();
      return;
    }
    _backfillSystemRolePermissions();
    _subscription = _rolesRef
        .orderBy('createdAt')
        .snapshots()
        .listen(
          (snapshot) {
            _roles = snapshot.docs
                .map(
                  (doc) => RoleModel.fromMap(
                    doc.data() as Map<String, dynamic>,
                    id: doc.id,
                  ),
                )
                .toList();
            notifyListeners();
          },
          onError: (e) {
            _errorMessage = e.toString();
            notifyListeners();
          },
        );
  }

  Future<void> _backfillSystemRolePermissions() async {
    if (_companyId.isEmpty || _isBackfilling) return;
    _isBackfilling = true;
    try {
      final defaults = {
        for (final role in RoleModel.defaultRoles(_companyId)) role.id: role,
      };
      final roleIds = [
        RoleModel.ownerRoleId,
        RoleModel.adminRoleId,
        RoleModel.managerRoleId,
        RoleModel.staffRoleId,
        RoleModel.viewerRoleId,
      ];
      for (final roleId in roleIds) {
        final roleDoc = await _rolesRef.doc(roleId).get();
        if (!roleDoc.exists) continue;
        final data = roleDoc.data() as Map<String, dynamic>? ?? {};
        final rawPerms = data['permissions'];
        if (rawPerms is! Map) continue;
        final currentPerms = rawPerms.map(
          (k, v) => MapEntry(k.toString(), v == true),
        );
        final defaultPerms = defaults[roleId]?.permissions ?? const {};
        var changed = false;
        final merged = Map<String, bool>.from(currentPerms);
        for (final key in AppPermissions.allKeys) {
          if (!merged.containsKey(key)) {
            merged[key] = key == AppPermissions.viewCosts
                ? AppPermissions.costsIn(merged)
                : defaultPerms[key] ?? false;
            changed = true;
          }
        }
        if (changed) {
          await _rolesRef.doc(roleId).update({
            'permissions': merged,
            'updatedAt': Timestamp.now(),
          });
        }
      }
    } catch (_) {
      // Best-effort backfill only; stream initialization should continue.
    } finally {
      _isBackfilling = false;
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    super.dispose();
  }

  void reset() {
    _subscription?.cancel();
    _subscription = null;
    _roles = [];
    _companyId = '';
    _isLoading = false;
    _errorMessage = null;
    notifyListeners();
  }

  /// Seed default system roles if the collection is empty.
  Future<void> seedDefaultRoles(String companyId) async {
    final snapshot = await _firestore
        .collection('companies')
        .doc(companyId)
        .collection('roles')
        .limit(1)
        .get();

    if (snapshot.docs.isNotEmpty) return;

    final batch = _firestore.batch();
    for (final role in RoleModel.defaultRoles(companyId)) {
      final ref = _firestore
          .collection('companies')
          .doc(companyId)
          .collection('roles')
          .doc(role.id);
      batch.set(ref, role.toMap());
    }
    await batch.commit();
  }

  /// Returns false when the write was refused; [errorMessage] says why.
  ///
  /// These used to return void and swallow the exception into [_errorMessage],
  /// so the editor showed "Role created" regardless — and the roles stream then
  /// quietly reverted the change a moment later. A user whose canManageRoles
  /// had been withdrawn, or an admin on a suspended workspace, was told their
  /// permission edit had saved when the server had rejected it.
  Future<bool> addRole(RoleModel role) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    var ok = false;
    try {
      await _rolesRef.add(role.toMap());
      ok = true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not create the role.');
    }
    _isLoading = false;
    notifyListeners();
    return ok;
  }

  Future<RoleModel?> duplicateRole(RoleModel source, String newName) async {
    final now = DateTime.now();
    final dup = RoleModel(
      id: '',
      name: newName,
      description: 'Copy of ${source.name}',
      permissions: source.permissionsToCopy,
      isSystem: false,
      companyId: _companyId,
      createdAt: now,
      updatedAt: now,
    );
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final docRef = await _rolesRef.add(dup.toMap());
      _isLoading = false;
      notifyListeners();
      return dup.copyWith(id: docRef.id);
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not create the role.');
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  /// Returns permissions for a role, with all keys present.
  Map<String, bool> resolvePermissions({
    required String roleId,
    Map<String, bool>? overrides,
  }) {
    final role = getRoleById(roleId);
    return withSpecial(
      role?.permissions ?? AppPermissions.allFalse(),
      overrides,
    );
  }

  /// The rights of a role, with what was allowed or stopped for one person.
  static Map<String, bool> withSpecial(
    Map<String, bool> base,
    Map<String, bool>? overrides,
  ) {
    return AppPermissions.withSpecial(base, overrides);
  }
}
