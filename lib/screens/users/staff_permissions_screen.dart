import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/user_model.dart';
import '../../models/role_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/role_provider.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../utils/responsive.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/record_card.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/success_overlay.dart';

class StaffPermissionsScreen extends StatelessWidget {
  const StaffPermissionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageUsers,
      featureName: 'Special permissions',
      child: AppScreenScaffold(
        icon: Icons.shield_rounded,
        title: 'Special permissions',
        iconColor: AppTheme.warningColor,
        constrainWidth: false,
        body: StreamBuilder<List<UserModel>>(
          stream: context.read<AuthProvider>().getAllUsers(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const ShimmerLoading(layout: ShimmerLayout.listTile);
            }
            if (snapshot.hasError) {
              return const EmptyStateWidget(
                icon: Icons.cloud_off_rounded,
                title: 'Could not load the staff',
                subtitle: 'Check the internet, then open this page again.',
              );
            }
            final currentUid = context.read<AuthProvider>().currentUser?.uid;
            final users = (snapshot.data ?? [])
                .where((u) => u.uid != currentUid)
                .toList();

            if (users.isEmpty) {
              return const EmptyStateWidget(
                icon: Icons.people_rounded,
                title: 'Nobody else yet',
                subtitle:
                    'People you add show here. You can give them special permissions.',
              );
            }

            final side = Responsive.horizontalPadding(context);
            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: Responsive.formMaxWidth(context),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(side, 8, side, 8),
                      child: Text(
                        'Give one person more or less than their role allows.',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                    Expanded(
                      child: RefreshIndicator(
                        color: AppTheme.primary(context),
                        onRefresh: () async {
                          await Future.delayed(
                            const Duration(milliseconds: 300),
                          );
                        },
                        child: ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(side, 8, side, 32),
                          itemCount: users.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, i) {
                            final card = _UserOverrideCard(user: users[i]);
                            return i < 15
                                ? AnimatedListItem(index: i, child: card)
                                : card;
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _UserOverrideCard extends StatelessWidget {
  final UserModel user;
  const _UserOverrideCard({required this.user});

  @override
  Widget build(BuildContext context) {
    final roleProvider = context.watch<RoleProvider>();
    final role = roleProvider.getRoleById(user.roleId);

    final overrideCount = user.permissions.entries.where((e) {
      final roleVal = role?.permissions[e.key] ?? false;
      return e.value != roleVal;
    }).length;

    return RecordCard(
      leading: LetterBlock(user.name),
      title: user.name,
      subtitle: role?.name ?? 'No role',
      badges: [
        if (overrideCount > 0)
          StatusBadge(
            overrideCount == 1
                ? '1 special permission'
                : '$overrideCount special permissions',
            color: AppTheme.warningColor,
          ),
      ],
      onTap: () => _showOverrideSheet(context, user, role),
    );
  }

  void _showOverrideSheet(
    BuildContext context,
    UserModel user,
    RoleModel? role,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: Responsive.sheetConstraints(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _OverrideEditor(user: user, role: role),
    );
  }
}

class _OverrideEditor extends StatefulWidget {
  final UserModel user;
  final RoleModel? role;
  const _OverrideEditor({required this.user, this.role});

  @override
  State<_OverrideEditor> createState() => _OverrideEditorState();
}

class _OverrideEditorState extends State<_OverrideEditor> {
  late Map<String, bool> _overrides;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _overrides = Map<String, bool>.from(widget.user.permissions);
  }

  void _clearOverrides() {
    setState(() {
      _overrides = {};
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final auth = context.read<AuthProvider>();
    final ok = await auth.updateStaffPermissions(widget.user.uid, _overrides);
    if (!mounted) return;
    // _saving was only ever cleared by popping on failure, so a *successful*
    // save left the sheet open with a permanently disabled "Saving..." button
    // and no way to save again.
    setState(() => _saving = false);
    if (ok) {
      showSuccessOverlay(context, message: 'Special permissions saved');
      Navigator.pop(context);
    } else {
      showErrorSnackBar(
        context,
        auth.errorMessage ?? 'Could not save the special permissions.',
      );
    }
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 16, 12, 4),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'What ${widget.user.name} can do',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 2),
              Text(
                widget.role == null
                    ? 'They have no role.'
                    : 'Their role is ${widget.role!.name}. Change what should be different.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
        TextButton(onPressed: _clearOverrides, child: const Text('Reset all')),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rolePerms = widget.role?.permissions ?? AppPermissions.allFalse();

    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      expand: false,
      builder: (context, scrollCtrl) {
        return Column(
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.emptyIcon(context),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  // It scrolls along: a long name in big letters left no room
                  // for the list under it.
                  _header(),
                  const Divider(),
                  ...AppPermissions.groups.map((group) {
                    final perms = AppPermissions.byGroup(group.id);
                    return ExpansionTile(
                      leading: ToyBlock(
                        icon: group.icon,
                        color: LetterBlock.paintOf(group.label),
                        size: 36,
                      ),
                      title: Text(group.label),
                      children: perms.map((perm) {
                        final roleVal = rolePerms[perm.key] ?? false;
                        final overrideVal = _overrides[perm.key];
                        final effectiveVal = overrideVal ?? roleVal;
                        final isOverridden =
                            overrideVal != null && overrideVal != roleVal;

                        return SwitchListTile(
                          value: effectiveVal,
                          onChanged: (v) {
                            setState(() {
                              if (v == roleVal) {
                                _overrides.remove(perm.key);
                              } else {
                                _overrides[perm.key] = v;
                              }
                            });
                          },
                          title: Text(perm.label),
                          subtitle: Text(
                            !isOverridden
                                ? 'As their role says'
                                : roleVal
                                ? 'Special: their role allows it'
                                : 'Special: their role does not allow it',
                            style: isOverridden
                                ? TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.warning(context),
                                  )
                                : null,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                          ),
                        );
                      }).toList(),
                    );
                  }),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: ShimmerButton(
                label: _saving ? 'Saving…' : 'Save',
                icon: _saving ? null : Icons.check_rounded,
                onPressed: _saving ? null : _save,
              ),
            ),
          ],
        );
      },
    );
  }
}
