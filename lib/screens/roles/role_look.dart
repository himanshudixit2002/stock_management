import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../models/role_model.dart';

/// The block a role is drawn with, the same on every page that names it.
extension RoleLook on RoleModel {
  Color get paint => switch (id) {
    RoleModel.ownerRoleId => AppTheme.primaryColor,
    RoleModel.adminRoleId => AppTheme.infoColor,
    RoleModel.managerRoleId => AppTheme.indigoColor,
    RoleModel.staffRoleId => AppTheme.successColor,
    RoleModel.viewerRoleId => AppTheme.cyanColor,
    _ => AppTheme.warningColor,
  };

  IconData get icon => switch (id) {
    RoleModel.ownerRoleId => Icons.storefront_rounded,
    RoleModel.adminRoleId => Icons.admin_panel_settings_rounded,
    RoleModel.managerRoleId => Icons.manage_accounts_rounded,
    RoleModel.staffRoleId => Icons.person_rounded,
    RoleModel.viewerRoleId => Icons.visibility_rounded,
    _ => Icons.badge_rounded,
  };
}
