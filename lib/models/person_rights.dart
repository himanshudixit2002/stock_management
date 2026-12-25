import '../config/permissions.dart';
import '../config/right_needs.dart';
import 'role_model.dart';
import 'user_model.dart';

/// What one person may do in the shop that is open, and the role it began as.
class PersonRights {
  const PersonRights._({required this.now, required this.isFull, this.job});

  factory PersonRights.of(
    UserModel user,
    RoleModel? Function(String roleId) roleById,
  ) => PersonRights._from(
    roleId: user.roleId,
    isFull: user.isAdmin,
    // Rights another shop gave them say nothing here, and the rules do not
    // count them either.
    special: user.overridesApply ? user.permissions : const {},
    roleById: roleById,
  );

  /// For somebody whose record cannot be read, because they have another shop
  /// open: what they may do when they come back.
  factory PersonRights.ofRole(
    String roleId,
    RoleModel? Function(String roleId) roleById,
  ) => PersonRights._from(
    roleId: roleId,
    isFull: RoleModel.fullIds.contains(roleId),
    special: const {},
    roleById: roleById,
  );

  factory PersonRights._from({
    required String roleId,
    required bool isFull,
    required Map<String, bool> special,
    required RoleModel? Function(String roleId) roleById,
  }) {
    final role = roleId.isEmpty ? null : roleById(roleId);
    return PersonRights._(
      isFull: isFull,
      job: role != null && role.isOwnKey ? roleById(role.basedOn) : role,
      now: isFull
          ? AppPermissions.allTrue()
          : AppPermissions.withSpecial(
              role?.permissions ?? AppPermissions.allFalse(),
              special,
            ),
    );
  }

  /// Every right there is, on or off.
  final Map<String, bool> now;

  /// The role several people can have. Null when it is gone.
  final RoleModel? job;

  /// The owner and a second owner. No switch counts for them.
  final bool isFull;

  /// What is different from the role: true is more, false is less.
  Map<String, bool> get special => isFull
      ? const {}
      : {
          for (final e in RightNeeds.changed(
            job?.permissions ?? const {},
            now,
          ).entries)
            if (_known.contains(e.key)) e.key: e.value,
        };

  static final Set<String> _known = AppPermissions.allKeys.toSet();
}
