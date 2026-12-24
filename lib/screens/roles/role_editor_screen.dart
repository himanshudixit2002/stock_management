import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/role_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/role_provider.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_section.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/permission_gate.dart';
import '../../utils/dialogs.dart';
import '../../widgets/success_overlay.dart';
import '../customers/form_check.dart';

class RoleEditorScreen extends StatefulWidget {
  final RoleModel? role;
  const RoleEditorScreen({super.key, this.role});

  @override
  State<RoleEditorScreen> createState() => _RoleEditorScreenState();
}

class _RoleEditorScreenState extends State<RoleEditorScreen> {
  late TextEditingController _nameController;
  late TextEditingController _descriptionController;
  late Map<String, bool> _permissions;
  bool _saving = false;
  final _formKey = GlobalKey<FormState>();

  bool get _isEditing => widget.role != null;
  bool get _isOwnerRole => widget.role?.id == RoleModel.ownerRoleId;
  bool get _isReadOnly => _isOwnerRole;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.role?.name ?? '');
    _descriptionController = TextEditingController(
      text: widget.role?.description ?? '',
    );
    _permissions = Map<String, bool>.from(
      widget.role?.permissions ?? AppPermissions.allFalse(),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageRoles,
      featureName: 'Roles',
      child: AppScreenScaffold(
        icon: _isEditing ? Icons.edit_rounded : Icons.add_moderator_rounded,
        iconColor: AppTheme.primaryColor,
        title: _isEditing ? 'Edit Role' : 'New Role',
        subtitle: _isReadOnly ? 'This one cannot be changed' : null,
        constrainWidth: false,
        bottomNavigationBar: _isReadOnly ? null : _buildSaveBar(),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: Responsive.formMaxWidth(context),
            ),
            child: Form(
              key: _formKey,
              // Not a ListView: that lets go of the name field when it is out of
              // sight, and then nobody checks that there is a name.
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  Responsive.horizontalPadding(context),
                  8,
                  Responsive.horizontalPadding(context),
                  32,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildNameSection(),
                    FadeSlideIn(index: 1, child: _buildPermissionSections()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSaveBar() {
    return BottomActionBar(
      maxWidth: Responsive.formMaxWidth(context),
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: ShimmerButton(
        label: _saving
            ? 'Saving…'
            : (_isEditing ? 'Save Changes' : 'Create Role'),
        icon: _saving ? null : Icons.check_rounded,
        onPressed: _saving ? null : _save,
      ),
    );
  }

  Widget _buildNameSection() {
    return FormSection(
      title: 'About this role',
      icon: Icons.badge_rounded,
      children: [
        TextFormField(
          controller: _nameController,
          readOnly: _isReadOnly,
          decoration: const InputDecoration(
            labelText: 'Role Name',
            hintText: 'e.g. Warehouse Manager',
          ),
          validator: (v) =>
              (v == null || v.trim().isEmpty) ? 'Role name is required' : null,
        ),
        TextFormField(
          controller: _descriptionController,
          readOnly: _isReadOnly,
          decoration: const InputDecoration(labelText: 'What this role is for'),
          maxLines: 2,
        ),
        if (!_isReadOnly) _buildCopyFromRole(),
      ],
    );
  }

  Widget _buildCopyFromRole() {
    final roles = context.watch<RoleProvider>().roles;
    return DropdownButtonFormField<String>(
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Copy from another role',
        helperText: 'Copies everything that role can do',
      ),
      items: [
        for (final r in roles)
          DropdownMenuItem(
            value: r.id,
            child: Text(r.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (roleId) {
        if (roleId == null) return;
        final source = roles.firstWhere((r) => r.id == roleId);
        setState(() {
          _permissions = Map<String, bool>.from(source.permissions);
        });
      },
    );
  }

  Widget _buildPermissionSections() {
    final all = AppPermissions.all;
    final allowed = all.where((p) => _permissions[p.key] ?? false).length;
    final groups = [
      for (final group in AppPermissions.groups)
        (group, AppPermissions.byGroup(group.id)),
    ].where((g) => g.$2.isNotEmpty).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SectionHeader(
                title: 'What they can do',
                subtitle: allowed == all.length
                    ? 'Everything'
                    : '$allowed of ${all.length} things',
                animate: false,
              ),
            ),
            if (!_isReadOnly) ...[
              TextButton(
                onPressed: () => setState(() {
                  _permissions = AppPermissions.allTrue();
                }),
                child: const Text('All'),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _permissions = AppPermissions.allFalse();
                }),
                child: const Text('None'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        GlassPanel(
          useContentVariant: true,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
            child: Column(
              children: [
                for (final (i, (group, perms)) in groups.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  _PermissionGroupSection(
                    group: group,
                    permissions: perms,
                    values: _permissions,
                    readOnly: _isReadOnly,
                    onChanged: (key, value) {
                      setState(() => _permissions[key] = value);
                    },
                    onToggleAll: (value) {
                      setState(() {
                        for (final p in perms) {
                          _permissions[p.key] = value;
                        }
                      });
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _save() async {
    if (!checkForm(_formKey)) return;

    setState(() => _saving = true);

    final provider = context.read<RoleProvider>();
    final name = _nameController.text.trim();
    final description = _descriptionController.text.trim();

    if (_isEditing) {
      final updated = widget.role!.copyWith(
        name: name,
        description: description,
        permissions: _permissions,
        updatedAt: DateTime.now(),
      );
      if (!await provider.updateRole(updated)) {
        if (mounted) {
          showErrorSnackBar(
            context,
            provider.errorMessage ?? 'Could not update the role.',
          );
          // Re-enable the button: the change did not save, so the user needs to
          // be able to retry rather than sit on a dead "Saving..." control.
          setState(() => _saving = false);
        }
        return;
      }
    } else {
      final now = DateTime.now();
      final companyId = provider.roles.isNotEmpty
          ? provider.roles.first.companyId
          : context.read<AuthProvider>().currentUser?.companyId ?? '';
      final role = RoleModel(
        id: '',
        name: name,
        description: description,
        permissions: _permissions,
        isSystem: false,
        companyId: companyId,
        createdAt: now,
        updatedAt: now,
      );
      if (!await provider.addRole(role)) {
        if (mounted) {
          showErrorSnackBar(
            context,
            provider.errorMessage ?? 'Could not create the role.',
          );
          setState(() => _saving = false);
        }
        return;
      }
    }

    // Only reached once the write actually landed. This used to run
    // unconditionally, so a rejected permission change was reported as saved
    // and then silently reverted when the roles stream caught up.
    if (mounted) {
      await showSuccessOverlay(
        context,
        message: _isEditing ? 'Role updated' : 'Role created',
      );
    }
  }
}

class _PermissionGroupSection extends StatefulWidget {
  final PermissionGroup group;
  final List<PermissionDef> permissions;
  final Map<String, bool> values;
  final bool readOnly;
  final void Function(String key, bool value) onChanged;
  final void Function(bool value) onToggleAll;

  const _PermissionGroupSection({
    required this.group,
    required this.permissions,
    required this.values,
    required this.readOnly,
    required this.onChanged,
    required this.onToggleAll,
  });

  @override
  State<_PermissionGroupSection> createState() =>
      _PermissionGroupSectionState();
}

class _PermissionGroupSectionState extends State<_PermissionGroupSection> {
  bool _expanded = false;

  int get _enabledCount =>
      widget.permissions.where((p) => widget.values[p.key] == true).length;
  bool get _allEnabled => _enabledCount == widget.permissions.length;

  @override
  Widget build(BuildContext context) {
    final allowed = _enabledCount;
    return Column(
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
            child: Row(
              children: [
                ToyBlock(
                  icon: widget.group.icon,
                  // Without paint while they can do nothing there.
                  color: allowed == 0
                      ? AppTheme.iconMute(context)
                      : LetterBlock.paintOf(widget.group.label),
                  size: 38,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.group.label,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 1),
                      Text(
                        allowed == 0
                            ? 'Nothing'
                            : _allEnabled
                            ? 'Everything'
                            : '$allowed of ${widget.permissions.length}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!widget.readOnly)
                  TextButton(
                    onPressed: () => widget.onToggleAll(!_allEnabled),
                    child: Text(_allEnabled ? 'None' : 'All'),
                  ),
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: AppTheme.iconMute(context),
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              children: [
                for (final perm in widget.permissions)
                  SwitchListTile(
                    value: widget.values[perm.key] ?? false,
                    onChanged: widget.readOnly
                        ? null
                        : (v) => widget.onChanged(perm.key, v),
                    title: Text(perm.label),
                    subtitle: Text(perm.description),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
