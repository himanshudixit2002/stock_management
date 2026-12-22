import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/role_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/role_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/shimmer_loading.dart';

class RoleListScreen extends StatelessWidget {
  const RoleListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageRoles,
      featureName: 'Role Management',
      child: const _RoleListBody(),
    );
  }
}

class _RoleListBody extends StatelessWidget {
  const _RoleListBody();

  @override
  Widget build(BuildContext context) {
    final roleProvider = context.watch<RoleProvider>();
    final roles = roleProvider.roles;
    final systemRoles = roles.where((r) => r.isSystem).toList();
    final customRoles = roles.where((r) => !r.isSystem).toList();

    return AppScreenScaffold(
      icon: Icons.admin_panel_settings_rounded,
      title: 'Roles & Permissions',
      actions: [
        IconButton(
          icon: const Icon(Icons.info_outline_rounded),
          tooltip: 'About Roles',
          onPressed: () => _showInfoSheet(context),
        ),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.pushNamed(context, AppRoutes.roleEditor),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Role'),
      ),
      isLoading: roleProvider.isLoading && roles.isEmpty,
      shimmerLayout: ShimmerLayout.listTile,
      isEmpty: roles.isEmpty,
      emptyState: const EmptyStateWidget(
        icon: Icons.admin_panel_settings_rounded,
        title: 'No roles found',
        subtitle: 'Roles will appear here once created.',
      ),
      body: RefreshIndicator(
        color: AppTheme.primaryColor,
        onRefresh: () => _refresh(context),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            Responsive.horizontalPadding(context),
            8,
            Responsive.horizontalPadding(context),
            100,
          ),
          children: _buildRoleSections(systemRoles, customRoles),
        ),
      ),
    );
  }

  List<Widget> _buildRoleSections(
    List<RoleModel> systemRoles,
    List<RoleModel> customRoles,
  ) {
    final children = <Widget>[];
    var index = 0;
    if (systemRoles.isNotEmpty) {
      children.add(const SectionHeader(title: 'System Roles'));
      children.add(const SizedBox(height: 4));
      for (final r in systemRoles) {
        children.add(
          AnimatedListItem(
            index: index++,
            child: _RoleCard(role: r),
          ),
        );
      }
      children.add(const SizedBox(height: 12));
    }
    if (customRoles.isNotEmpty) {
      children.add(const SectionHeader(title: 'Custom Roles'));
      children.add(const SizedBox(height: 4));
      for (final r in customRoles) {
        children.add(
          AnimatedListItem(
            index: index++,
            child: _RoleCard(role: r),
          ),
        );
      }
    }
    return children;
  }

  Future<void> _refresh(BuildContext context) async {
    final companyId = context.read<AuthProvider>().currentUser?.companyId;
    if (companyId != null) {
      context.read<RoleProvider>().initialize(companyId: companyId);
    }
    await Future.delayed(const Duration(milliseconds: 600));
  }

  void _showInfoSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: Responsive.sheetConstraints(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'About Roles',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.textPri(context),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Roles define what users can see and do in the app. '
                'System roles (Owner, Admin, Manager, Staff, Viewer) are built-in and '
                'cover common use cases. You can create custom roles with specific '
                'permission combinations for your team.',
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textTer(context),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Users can also have per-user permission overrides on top of their role.',
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textTer(context),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final RoleModel role;
  const _RoleCard({required this.role});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: AppTheme.cardDeco(context),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            gradient: _gradientForRole(role),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(_iconForRole(role), color: Colors.white, size: 22),
        ),
        title: Row(
          children: [
            Text(
              role.name,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppTheme.textPri(context),
              ),
            ),
            if (role.isSystem) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'SYSTEM',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryColor,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (role.description.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                role.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textTer(context),
                ),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              '${role.enabledCount}/${role.totalCount} permissions',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryColor,
              ),
            ),
          ],
        ),
        trailing: _buildPopupMenu(context),
        onTap: () =>
            Navigator.pushNamed(context, AppRoutes.roleEditor, arguments: role),
      ),
    );
  }

  Widget _buildPopupMenu(BuildContext context) {
    final isOwnerRole = role.id == RoleModel.ownerRoleId;
    return PopupMenuButton<String>(
      onSelected: (value) => _onMenuAction(context, value),
      itemBuilder: (_) => [
        if (!isOwnerRole)
          const PopupMenuItem(value: 'edit', child: Text('Edit')),
        const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
        if (!role.isSystem)
          const PopupMenuItem(
            value: 'delete',
            child: Text(
              'Delete',
              style: TextStyle(color: AppTheme.dangerColor),
            ),
          ),
      ],
    );
  }

  void _onMenuAction(BuildContext context, String action) {
    switch (action) {
      case 'edit':
        Navigator.pushNamed(context, AppRoutes.roleEditor, arguments: role);
        break;
      case 'duplicate':
        _duplicateRole(context);
        break;
      case 'delete':
        _confirmDelete(context);
        break;
    }
  }

  void _duplicateRole(BuildContext context) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _DuplicateRoleDialog(initialName: '${role.name} (Copy)'),
    );
    if (result != null && result.isNotEmpty && context.mounted) {
      final roles = context.read<RoleProvider>();
      final created = await roles.duplicateRole(role, result);
      if (!context.mounted) return;
      // Only claims success when the role was saved; it used to say
      // "created" either way.
      if (created != null) {
        showSuccessSnackBar(context, 'Role "$result" created');
      } else {
        showErrorSnackBar(
          context,
          roles.errorMessage ?? 'Could not create the role.',
        );
      }
    }
  }

  void _confirmDelete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Role'),
        content: Text(
          'Are you sure you want to delete "${role.name}"? '
          'Users with this role will need to be reassigned.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(88, 44),
              backgroundColor: AppTheme.dangerColor,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      final roles = context.read<RoleProvider>();
      final success = await roles.deleteRole(role.id);
      if (!context.mounted) return;
      if (success) {
        showSuccessSnackBar(context, 'Role "${role.name}" deleted');
      } else {
        // A failed delete used to say nothing at all.
        showErrorSnackBar(
          context,
          roles.errorMessage ?? 'Could not delete "${role.name}".',
        );
      }
    }
  }

  LinearGradient _gradientForRole(RoleModel role) {
    switch (role.id) {
      case RoleModel.ownerRoleId:
        return AppTheme.heroGradient;
      case RoleModel.adminRoleId:
        return AppTheme.primaryGradient;
      case RoleModel.managerRoleId:
        return AppTheme.indigoGradient;
      case RoleModel.staffRoleId:
        return AppTheme.successGradient;
      case RoleModel.viewerRoleId:
        return AppTheme.warmGradient;
      default:
        return AppTheme.warningGradient;
    }
  }

  IconData _iconForRole(RoleModel role) {
    switch (role.id) {
      case RoleModel.ownerRoleId:
        return Icons.shield_rounded;
      case RoleModel.adminRoleId:
        return Icons.admin_panel_settings_rounded;
      case RoleModel.managerRoleId:
        return Icons.manage_accounts_rounded;
      case RoleModel.staffRoleId:
        return Icons.person_rounded;
      case RoleModel.viewerRoleId:
        return Icons.visibility_rounded;
      default:
        return Icons.badge_rounded;
    }
  }
}

class _DuplicateRoleDialog extends StatefulWidget {
  final String initialName;

  const _DuplicateRoleDialog({required this.initialName});

  @override
  State<_DuplicateRoleDialog> createState() => _DuplicateRoleDialogState();
}

class _DuplicateRoleDialogState extends State<_DuplicateRoleDialog> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _nameController.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 440),
      title: const Text('Duplicate Role'),
      content: TextField(
        controller: _nameController,
        decoration: const InputDecoration(labelText: 'New Role Name'),
        textInputAction: TextInputAction.done,
        scrollPadding: const EdgeInsets.only(bottom: 100),
        onSubmitted: (_) => _submit(),
        autofocus: true,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(minimumSize: const Size(88, 44)),
          onPressed: _submit,
          child: const Text('Create'),
        ),
      ],
    );
  }
}
