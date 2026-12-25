import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/role_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/role_provider.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/show_sheet.dart';
import '../settings/settings_page_shell.dart';
import 'role_look.dart';

class RoleListScreen extends StatelessWidget {
  const RoleListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageRoles,
      featureName: 'Roles',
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
      title: 'Roles',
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
      constrainWidth: false,
      maxWidth: settingsWidth,
      body: PageWidth(
        child: RefreshIndicator(
          color: AppTheme.primary(context),
          onRefresh: () => _refresh(context),
          child: Desk.of(context)
              ? _buildTable(context, [...systemRoles, ...customRoles])
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    Responsive.horizontalPadding(context),
                    0,
                    Responsive.horizontalPadding(context),
                    100,
                  ),
                  children: _buildRoleSections(systemRoles, customRoles),
                ),
        ),
      ),
    );
  }

  Widget _buildTable(BuildContext context, List<RoleModel> roles) =>
      Records<RoleModel>(
        records: roles,
        idOf: (role) => role.id,
        groupOf: (role) => role.isSystem ? 'Ready to use' : 'Made by you',
        onOpen: (role) =>
            Navigator.pushNamed(context, AppRoutes.roleEditor, arguments: role),
        card: (_, role) => _RoleCard(role: role),
        top: 4,
        rowHeight: 56,
        columns: [
          RecordColumn(
            'Role',
            flex: 5,
            by: (role) => role.name.toLowerCase(),
            cell: (_, role) => NameCell(
              role.name,
              picture: ToyBlock(icon: role.icon, color: role.paint, size: 36),
              line: role.description,
            ),
          ),
          RecordColumn(
            'What they can do',
            flex: 3,
            by: (role) => role.enabledCount,
            cell: (_, role) => _RoleBar(role: role),
          ),
          RecordColumn('', width: 44, cell: (_, role) => _RoleMenu(role: role)),
        ],
      );

  List<Widget> _buildRoleSections(
    List<RoleModel> systemRoles,
    List<RoleModel> customRoles,
  ) {
    final children = <Widget>[];
    var index = 0;
    if (systemRoles.isNotEmpty) {
      children.add(const SectionHeader(title: 'Ready to use'));
      children.add(const SizedBox(height: 4));
      for (final r in systemRoles) {
        children.add(
          AnimatedListItem(
            index: index++,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _RoleCard(role: r),
            ),
          ),
        );
      }
      children.add(const SizedBox(height: 12));
    }
    if (customRoles.isNotEmpty) {
      children.add(const SectionHeader(title: 'Made by you'));
      children.add(const SizedBox(height: 4));
      for (final r in customRoles) {
        children.add(
          AnimatedListItem(
            index: index++,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _RoleCard(role: r),
            ),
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
    showSheet(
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
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              Text(
                'A role decides what a person can see and do. Owner, Admin, '
                'Manager, Staff and Viewer are ready to use. You can also make '
                'your own roles.',
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textSec(context),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'You can also give special permissions to one person.',
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textSec(context),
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
    return RecordCard(
      leading: ToyBlock(icon: role.icon, color: role.paint, size: 44),
      title: role.name,
      subtitle: role.description,
      trailing: _RoleMenu(role: role),
      footer: Padding(
        // The card leaves less room on the side of its menu.
        padding: const EdgeInsets.only(right: 10),
        child: _RoleBar(role: role),
      ),
      onTap: () =>
          Navigator.pushNamed(context, AppRoutes.roleEditor, arguments: role),
    );
  }
}

/// How much of the app is open to a role.
class _RoleBar extends StatelessWidget {
  const _RoleBar({required this.role});

  final RoleModel role;

  @override
  Widget build(BuildContext context) {
    final can = role.enabledCount;
    final all = role.totalCount;
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: all == 0 ? 0 : (can / all).clamp(0.0, 1.0),
              minHeight: 6,
              color: AppTheme.adaptiveAccent(context, role.paint),
              backgroundColor: AppTheme.well(context),
            ),
          ),
        ),
        // As wide on every card, so that the bars can be compared.
        SizedBox(
          width: MediaQuery.textScalerOf(context).scale(122),
          child: Text(
            can >= all ? 'Can do everything' : 'Can do $can of $all',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              fontFeatures: AppTheme.tabular,
              color: AppTheme.textSec(context),
            ),
          ),
        ),
      ],
    );
  }
}

/// Change, copy and delete.
class _RoleMenu extends StatelessWidget {
  const _RoleMenu({required this.role});

  final RoleModel role;

  @override
  Widget build(BuildContext context) {
    final isOwnerRole = role.id == RoleModel.ownerRoleId;
    return PopupMenuButton<String>(
      tooltip: 'More',
      onSelected: (value) => _onMenuAction(context, value),
      itemBuilder: (_) => [
        if (!isOwnerRole)
          const PopupMenuItem(value: 'edit', child: Text('Edit')),
        const PopupMenuItem(value: 'duplicate', child: Text('Copy')),
        if (!role.isSystem)
          PopupMenuItem(
            value: 'delete',
            child: Text(
              'Delete',
              style: TextStyle(color: AppTheme.danger(context)),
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
          'Delete "${role.name}"? You must give a new role to the people who have it.',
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
              backgroundColor: AppTheme.danger(ctx),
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
      title: const Text('Copy role'),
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
