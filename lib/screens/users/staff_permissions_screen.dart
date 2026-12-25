import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/user_model.dart';
import '../../models/role_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/role_provider.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/success_overlay.dart';
import '../../widgets/show_sheet.dart';
import '../roles/permission_panels.dart';
import '../roles/role_look.dart';
import '../settings/settings_page_shell.dart';

/// Opens what one person may do: beside a list on a computer, or over it.
void openPersonRights(BuildContext context, String uid) =>
    openRecord(context, AppRoutes.staffPermissions, arguments: uid, id: uid);

/// How many things [user] may do that their role does not say, or the other way
/// round.
int specialPermissions(UserModel user, RoleModel? role) => user
    .permissions
    .entries
    .where((e) => e.value != (role?.permissions[e.key] ?? false))
    .length;

String specialWords(int count) =>
    count == 1 ? '1 special permission' : '$count special permissions';

/// Everybody with what they may do besides their role. Opened with the id of one
/// person, only that one: see [openPersonRights].
class StaffPermissionsScreen extends StatelessWidget {
  const StaffPermissionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = ModalRoute.of(context)?.settings.arguments;
    return PermissionGate(
      permission: AppPermissions.manageUsers,
      featureName: 'Special permissions',
      child: uid is String ? _OnePerson(uid: uid) : const _Everybody(),
    );
  }
}

class _Everybody extends StatefulWidget {
  const _Everybody();

  @override
  State<_Everybody> createState() => _EverybodyState();
}

class _EverybodyState extends State<_Everybody> {
  // Held here, or the list would be loaded again each time a person opens
  // beside it.
  late final _staff = context.read<AuthProvider>().getAllUsers();

  @override
  Widget build(BuildContext context) {
    return AppScreenScaffold(
      icon: Icons.shield_rounded,
      title: 'Special permissions',
      iconColor: AppTheme.warningColor,
      constrainWidth: false,
      maxWidth: settingsWidth,
      body: StreamBuilder<List<UserModel>>(
        stream: _staff,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const ShimmerLoading(layout: ShimmerLayout.listTile);
          }
          if (snapshot.hasError) return const _NotLoaded();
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
          return PageWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    side,
                    Desk.of(context) ? 0 : 8,
                    side,
                    8,
                  ),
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
                      await Future.delayed(const Duration(milliseconds: 300));
                    },
                    child: Desk.of(context)
                        ? _table(users)
                        : ListView.separated(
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
          );
        },
      ),
    );
  }

  Widget _table(List<UserModel> users) {
    final roles = context.watch<RoleProvider>();
    RoleModel? roleOf(UserModel user) => roles.getRoleById(user.roleId);
    int special(UserModel user) => specialPermissions(user, roleOf(user));
    return Records<UserModel>(
      records: users,
      idOf: (user) => user.uid,
      onOpen: (user) => openPersonRights(context, user.uid),
      card: (context, user) => _UserOverrideCard(user: user),
      top: 4,
      columns: [
        RecordColumn(
          'Name',
          flex: 3,
          by: (user) => user.name.trim().toLowerCase(),
          cell: (_, user) => NameCell(
            user.name.trim().isEmpty ? 'No name' : user.name,
            picture: LetterBlock(user.name, size: 36),
            line: user.email,
          ),
        ),
        RecordColumn(
          'Role',
          by: (user) => roleOf(user)?.name.toLowerCase(),
          cell: (_, user) => switch (roleOf(user)) {
            null => const TextCell('No role'),
            final role => StatusBadge(role.name, color: role.paint),
          },
        ),
        RecordColumn(
          'Besides their role',
          by: special,
          cell: (context, user) => switch (special(user)) {
            0 => const TextCell(''),
            final count => StatusBadge(
              specialWords(count),
              color: AppTheme.warningColor,
            ),
          },
        ),
      ],
    );
  }
}

class _NotLoaded extends StatelessWidget {
  const _NotLoaded();

  @override
  Widget build(BuildContext context) => const EmptyStateWidget(
    icon: Icons.cloud_off_rounded,
    title: 'Could not load the staff',
    subtitle: 'Check the internet, then open this page again.',
  );
}

/// What one person may do, as a page of its own. Only a computer opens it.
class _OnePerson extends StatefulWidget {
  const _OnePerson({required this.uid});

  final String uid;

  @override
  State<_OnePerson> createState() => _OnePersonState();
}

class _OnePersonState extends State<_OnePerson> {
  late final _staff = context.read<AuthProvider>().getAllUsers();

  @override
  Widget build(BuildContext context) => StreamBuilder<List<UserModel>>(
    stream: _staff,
    builder: (context, snapshot) {
      final user = snapshot.data
          ?.where((user) => user.uid == widget.uid)
          .firstOrNull;
      if (user != null) {
        return _OverrideEditor(
          user: user,
          role: context.watch<RoleProvider>().getRoleById(user.roleId),
          asPage: true,
        );
      }
      return AppScreenScaffold(
        icon: Icons.shield_rounded,
        title: 'Special permissions',
        constrainWidth: false,
        body: snapshot.hasError
            ? const _NotLoaded()
            : !snapshot.hasData
            ? const ShimmerLoading(layout: ShimmerLayout.listTile)
            : const EmptyStateWidget(
                icon: Icons.person_off_rounded,
                title: 'Not using this business right now',
                subtitle:
                    'You can change what they may do when they open this '
                    'business again.',
              ),
      );
    },
  );
}

class _UserOverrideCard extends StatelessWidget {
  final UserModel user;
  const _UserOverrideCard({required this.user});

  @override
  Widget build(BuildContext context) {
    final roleProvider = context.watch<RoleProvider>();
    final role = roleProvider.getRoleById(user.roleId);
    final overrideCount = specialPermissions(user, role);

    return RecordCard(
      leading: LetterBlock(user.name),
      title: user.name,
      subtitle: role?.name ?? 'No role',
      badges: [
        if (overrideCount > 0)
          StatusBadge(
            specialWords(overrideCount),
            color: AppTheme.warningColor,
          ),
      ],
      onTap: () => Desk.of(context)
          ? openPersonRights(context, user.uid)
          : _showOverrideSheet(context, user, role),
    );
  }

  void _showOverrideSheet(
    BuildContext context,
    UserModel user,
    RoleModel? role,
  ) {
    showSheet(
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

  /// A page of its own on a computer, with all switches in view where there is
  /// room. Else what is in a sheet.
  final bool asPage;
  const _OverrideEditor({required this.user, this.role, this.asPage = false});

  @override
  State<_OverrideEditor> createState() => _OverrideEditorState();
}

class _OverrideEditorState extends State<_OverrideEditor> {
  late Map<String, bool> _overrides;

  /// As they were loaded or last saved.
  late Map<String, bool> _saved;
  bool _saving = false;
  final _parts = <String, GlobalKey>{};

  bool get _changed => !mapEquals(_overrides, _saved);

  @override
  void initState() {
    super.initState();
    _overrides = Map<String, bool>.from(widget.user.permissions);
    _saved = widget.user.permissions;
  }

  @override
  void didUpdateWidget(_OverrideEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final now = widget.user.permissions;
    if (mapEquals(now, oldWidget.user.permissions)) return;
    // Somebody else changed them. What is half done here stays.
    if (!_changed) _overrides = Map<String, bool>.from(now);
    _saved = now;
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
    if (ok && widget.asPage) {
      setState(() => _saved = Map.of(_overrides));
      showSuccessOverlay(
        context,
        message: 'Special permissions saved',
        popAfter: false,
      );
    } else if (ok) {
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

  Map<String, bool> get _rolePerms =>
      widget.role?.permissions ?? AppPermissions.allFalse();

  bool _allows(PermissionDef perm) =>
      _overrides[perm.key] ?? _rolePerms[perm.key] ?? false;

  void _set(PermissionDef perm, bool value) => setState(() {
    if (value == (_rolePerms[perm.key] ?? false)) {
      _overrides.remove(perm.key);
    } else {
      _overrides[perm.key] = value;
    }
  });

  /// Why this one is not as their role says. Null when it is.
  String? _special(PermissionDef perm) {
    final byRole = _rolePerms[perm.key] ?? false;
    if (_allows(perm) == byRole) return null;
    return byRole
        ? 'Special: their role allows it'
        : 'Special: their role does not allow it';
  }

  Widget _group(PermissionGroup group, List<PermissionDef> perms) {
    return ExpansionTile(
      leading: ToyBlock(
        icon: group.icon,
        color: LetterBlock.paintOf(group.label),
        size: 36,
      ),
      title: Text(group.label),
      subtitle: widget.asPage
          ? Text(partWords(perms.where(_allows).length, perms.length))
          : null,
      // What is special about them is seen without a click.
      initiallyExpanded:
          widget.asPage && perms.any((perm) => _special(perm) != null),
      children: [
        for (final perm in perms)
          SwitchListTile(
            value: _allows(perm),
            onChanged: (v) => _set(perm, v),
            title: Text(perm.label),
            subtitle: Text(
              _special(perm) ?? 'As their role says',
              style: _special(perm) == null
                  ? null
                  : TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppTheme.warning(context),
                    ),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          ),
      ],
    );
  }

  Widget get _saveButton => ShimmerButton(
    label: _saving ? 'Saving…' : 'Save',
    icon: _saving ? null : Icons.check_rounded,
    onPressed: _saving ? null : _save,
  );

  Widget _page(BuildContext context) {
    final wide = FormSides.fitsIn(context);
    final user = widget.user;
    GlobalKey keyOf(PermissionGroup group) =>
        _parts.putIfAbsent(group.id, GlobalKey.new);
    final special = AppPermissions.all.where((p) => _special(p) != null).length;
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        final leave = await confirmDiscardChanges(
          context,
          hasChanges: _changed,
        );
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: AppScreenScaffold(
        icon: Icons.shield_rounded,
        title: user.name.trim().isEmpty ? 'No name' : user.name,
        subtitle: user.email,
        constrainWidth: false,
        maxWidth: FormSides.widest,
        bottomNavigationBar: wide
            ? null
            : BottomActionBar(
                maxWidth: Responsive.formMaxWidth(context),
                minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: _saveButton,
              ),
        body: FormSides(
          sideWidth: 300,
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
          narrow: [
            _header(),
            const Divider(),
            for (final (group, perms) in permissionParts())
              _group(group, perms),
          ],
          // One child: a list would let go of the panels that are out of sight,
          // and then nothing could bring them into view.
          main: [
            Column(
              children: [
                PermissionPanels(
                  allows: _allows,
                  special: _special,
                  onChanged: _set,
                  keyOf: keyOf,
                ),
              ],
            ),
          ],
          side: [
            Text(
              widget.role == null
                  ? 'They have no role.'
                  : 'Their role is ${widget.role!.name}. Change what should be different.',
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
            const SizedBox(height: 12),
            _saveButton,
            const SizedBox(height: 4),
            TextButton(
              onPressed: _overrides.isEmpty ? null : _clearOverrides,
              child: Text(
                special == 0 ? 'Reset all' : 'Reset all ($special special)',
              ),
            ),
            const SizedBox(height: 8),
            PermissionIndex(
              allows: _allows,
              keyOf: keyOf,
              changed: (perms) => perms.any((p) => _special(p) != null),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.asPage) return _page(context);

    return SheetPages(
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
                  for (final group in AppPermissions.groups)
                    _group(group, AppPermissions.byGroup(group.id)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: _saveButton,
            ),
          ],
        );
      },
    );
  }
}
