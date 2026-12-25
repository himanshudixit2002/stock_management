import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/role_provider.dart';
import '../../providers/settings_provider.dart';
import '../../models/user_model.dart';
import '../../models/role_model.dart';
import '../../models/workspace_member_model.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/success_overlay.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../utils/dialogs.dart';
import '../../utils/validators.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/show_sheet.dart';
import '../../utils/debouncer.dart';
import '../customers/form_check.dart';
import '../roles/role_look.dart';
import '../settings/settings_page_shell.dart';
import 'staff_permissions_screen.dart'
    show openPersonRights, specialPermissions;

class UserManagementScreen extends StatefulWidget {
  const UserManagementScreen({super.key});

  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  final _searchDebounce = Debouncer();
  int _usersStreamEpoch = 0;

  // Held here, so that a letter typed into the search does not ask the server
  // for everybody again.
  Stream<_Roster>? _roster;
  String _rosterKey = '';

  @override
  void dispose() {
    _searchController.dispose();
    _searchDebounce.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce.run(() {
      if (!mounted) return;
      setState(() => _searchQuery = value.trim().toLowerCase());
    });
  }

  List<UserModel> _filterUsers(List<UserModel> users) {
    if (_searchQuery.isEmpty) return users;
    return users.where((u) {
      return u.name.toLowerCase().contains(_searchQuery) ||
          u.email.toLowerCase().contains(_searchQuery) ||
          u.role.toLowerCase().contains(_searchQuery) ||
          _roleName(u).toLowerCase().contains(_searchQuery);
    }).toList();
  }

  /// The name of the role as the card shows it, "Cashier". Without one, what
  /// the account itself says.
  String _roleName(UserModel user) =>
      context.read<RoleProvider>().getRoleById(user.roleId)?.name ??
      user.roleLabel;

  List<WorkspaceMember> _filterMembers(List<WorkspaceMember> members) {
    if (_searchQuery.isEmpty) return members;
    return members.where((m) {
      return m.name.toLowerCase().contains(_searchQuery) ||
          m.email.toLowerCase().contains(_searchQuery);
    }).toList();
  }

  /// The workspace's user docs together with its member docs.
  ///
  /// A user doc is only readable here while its active workspace is this one,
  /// so someone who has switched to another workspace is missing from the
  /// user list, yet still holds a member doc and can switch back at any time.
  /// The member docs are the only way to see, and remove, them. Users drive
  /// the stream (and its errors). Members are best-effort, so a failure there
  /// only hides that section.
  Stream<_Roster> _rosterStream(AuthProvider auth) {
    // Broadcast, because the page can be taken away and come back while it
    // holds on to this.
    late final StreamController<_Roster> controller;
    StreamSubscription<List<UserModel>>? usersSub;
    StreamSubscription<List<WorkspaceMember>>? membersSub;
    List<UserModel>? users;
    var members = const <WorkspaceMember>[];
    void emit() {
      final u = users;
      if (u != null) controller.add(_Roster(u, members));
    }

    controller = StreamController<_Roster>.broadcast(
      onListen: () {
        usersSub = auth.getAllUsers().listen((u) {
          users = u;
          emit();
        }, onError: controller.addError);
        membersSub = auth.getWorkspaceMembers().listen((m) {
          members = m;
          emit();
        }, onError: (Object _) {});
      },
      onCancel: () async {
        await usersSub?.cancel();
        await membersSub?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final companyId = auth.currentUser?.companyId ?? '';
    final companyName = auth.currentUser?.companyName ?? '';
    // The company doc's adminUid is who actually owns the workspace, and the
    // security rules refuse anyone else's attempt to remove or change them.
    // The owner's user doc reads role 'admin' like any other admin's.
    final ownerUid = context.watch<SettingsProvider>().company?.adminUid ?? '';
    final rosterKey = '$companyId-$_usersStreamEpoch';
    if (_rosterKey != rosterKey) {
      _rosterKey = rosterKey;
      _roster = companyId.isEmpty ? null : _rosterStream(auth);
    }

    return PermissionGate(
      permission: AppPermissions.manageUsers,
      featureName: 'User Management',
      child: PageScaffold(
        backgroundColor: AppTheme.bg(context),
        maxWidth: FormSides.widest,
        appBar: AppBar(
          title: AppBarTitleRow(
            icon: Icons.people_rounded,
            color: AppTheme.primary(context),
            title: 'User Management',
            subtitle: companyName.isEmpty ? null : companyName,
          ),
        ),
        body: Container(
          decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
          child: StreamBuilder<_Roster>(
            key: ValueKey<String>(rosterKey),
            stream: _roster,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const ShimmerLoading(
                  itemCount: 4,
                  layout: ShimmerLayout.listTile,
                );
              }

              if (snapshot.hasError) {
                return EmptyStateWidget(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not load the staff',
                  subtitle: 'Check the internet, then try again.',
                  buttonText: 'Try again',
                  onButtonPressed: () => setState(() => _usersStreamEpoch++),
                );
              }

              final allUsers = snapshot.data?.users ?? const <UserModel>[];
              final elsewhere =
                  snapshot.data?.elsewhere ?? const <WorkspaceMember>[];

              if (allUsers.isEmpty && elsewhere.isEmpty) {
                return EmptyStateWidget(
                  icon: Icons.people_rounded,
                  title: 'No staff yet',
                  subtitle:
                      'Add the people who work here. Each gets a sign-in.',
                  buttonText: 'Add Staff',
                  onButtonPressed: () => _showAddUserDialog(context),
                );
              }

              final filteredUsers = _filterUsers(allUsers);
              final filteredElsewhere = _filterMembers(elsewhere);
              final elsewhereRows = filteredElsewhere.isEmpty
                  ? 0
                  : filteredElsewhere.length + 1;

              final side = Responsive.horizontalPadding(context);
              final search = TextField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  hintText: 'Search by name, email or role',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.clear, size: 20),
                          onPressed: () {
                            _searchController.clear();
                            setState(() {
                              _searchQuery = '';
                            });
                          },
                        )
                      : null,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
              );
              final counted = Text(
                '${filteredUsers.length + filteredElsewhere.length} '
                'of ${allUsers.length + elsewhere.length} people',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.textSec(context),
                ),
              );
              final nobody = EmptyStateWidget(
                icon: Icons.search_off_rounded,
                title: 'Nobody found',
                subtitle: 'Nobody matches "$_searchQuery".',
              );

              if (Desk.of(context)) {
                final people = [
                  for (final user in filteredUsers) _Person(user: user),
                  for (final member in filteredElsewhere)
                    _Person(member: member),
                ];
                return PageWidth(
                  width: FormSides.widest,
                  child: Column(
                    children: [
                      ListTools(
                        search: search,
                        end: _searchQuery.isEmpty ? null : counted,
                      ),
                      Expanded(
                        child: people.isEmpty
                            ? nobody
                            : _buildTable(
                                context,
                                people,
                                companyName: companyName,
                                ownerUid: ownerUid,
                              ),
                      ),
                    ],
                  ),
                );
              }

              return Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: Responsive.formMaxWidth(context),
                  ),
                  child: Column(
                    children: [
                      // Search bar
                      Padding(
                        padding: EdgeInsets.fromLTRB(side, 8, side, 8),
                        child: search,
                      ),
                      // Results count
                      if (_searchQuery.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: side + 4,
                            vertical: 2,
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: counted,
                          ),
                        ),
                      // User list
                      Expanded(
                        child:
                            filteredUsers.isEmpty && filteredElsewhere.isEmpty
                            ? nobody
                            : RefreshIndicator(
                                color: AppTheme.primary(context),
                                onRefresh: () async {
                                  await Future.delayed(
                                    const Duration(milliseconds: 300),
                                  );
                                  // Stream auto-refreshes; delay provides visual feedback
                                },
                                child: ListView.builder(
                                  // Room at the end for the Add Staff button.
                                  padding: EdgeInsets.fromLTRB(
                                    side,
                                    8,
                                    side,
                                    96,
                                  ),
                                  itemCount:
                                      filteredUsers.length + elsewhereRows,
                                  itemBuilder: (context, index) {
                                    if (index >= filteredUsers.length) {
                                      final i = index - filteredUsers.length;
                                      return i == 0
                                          ? _buildElsewhereHeader(context)
                                          : Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 10,
                                              ),
                                              child: _buildElsewhereMember(
                                                context,
                                                filteredElsewhere[i - 1],
                                                companyName: companyName,
                                                ownerUid: ownerUid,
                                              ),
                                            );
                                    }
                                    final user = filteredUsers[index];
                                    final card = Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 10,
                                      ),
                                      child: _buildUserCard(
                                        context,
                                        user,
                                        companyName: companyName,
                                        ownerUid: ownerUid,
                                      ),
                                    );
                                    // Cap entrance animations for large lists.
                                    return index < 15
                                        ? AnimatedListItem(
                                            index: index,
                                            child: card,
                                          )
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
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _showAddUserDialog(context),
          tooltip: 'Add Staff',
          icon: const Icon(Icons.person_add),
          label: const Text('Add Staff'),
        ),
      ),
    );
  }

  bool _isMe(UserModel user) =>
      user.uid == context.read<AuthProvider>().currentUser?.uid;

  static const _elsewhereTitle = 'Not using this business right now';

  /// Everybody in one table, with what a person may do beside it.
  Widget _buildTable(
    BuildContext context,
    List<_Person> people, {
    required String companyName,
    required String ownerUid,
  }) {
    final roles = context.watch<RoleProvider>();
    final someElsewhere = people.any((p) => p.member != null);
    return Records<_Person>(
      records: people,
      idOf: (p) => p.uid,
      onOpen: (p) => _openPerson(context, p),
      groupOf: someElsewhere
          ? (p) => p.member == null ? 'Using this business' : _elsewhereTitle
          : null,
      card: (context, p) => switch (p) {
        _Person(:final user?) => _buildUserCard(
          context,
          user,
          companyName: companyName,
          ownerUid: ownerUid,
          onTap: () => _openPerson(context, p),
        ),
        _ => _buildElsewhereMember(
          context,
          p.member!,
          companyName: companyName,
          ownerUid: ownerUid,
        ),
      },
      columns: [
        RecordColumn(
          'Name',
          flex: 3,
          by: (p) => p.name.toLowerCase(),
          cell: (context, p) => NameCell(
            p.name.isEmpty ? 'No name' : p.name,
            picture: LetterBlock(p.name, size: 36),
            line: [
              if (p.user case final user? when _isMe(user)) 'You',
              if (!Records.roomFor(context, 800)) p.email,
            ].where((s) => s.isNotEmpty).join(' · '),
          ),
        ),
        RecordColumn(
          'Email',
          flex: 3,
          from: 800,
          by: (p) => p.email.toLowerCase(),
          cell: (_, p) => TextCell(p.email),
        ),
        RecordColumn(
          'Role',
          flex: 3,
          by: (p) => _roleOf(p, roles).$1.toLowerCase(),
          cell: (context, p) {
            final (name, role) = _roleOf(p, roles);
            final special = p.user == null
                ? 0
                : specialPermissions(p.user!, role);
            return Row(
              spacing: 8,
              children: [
                Flexible(
                  child: StatusBadge(
                    name,
                    color: role?.paint ?? AppTheme.primaryColor,
                  ),
                ),
                if (special > 0)
                  Text(
                    '+ $special special',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
              ],
            );
          },
        ),
        if (people.any((p) => p.user?.phone.isNotEmpty ?? false))
          RecordColumn(
            'Phone',
            width: 116,
            from: 1080,
            cell: (_, p) => TextCell(p.user?.phone ?? ''),
          ),
        RecordColumn(
          'Since',
          width: 100,
          from: 700,
          by: (p) => p.user?.createdAt,
          cell: (_, p) => TextCell(
            p.user == null ? '' : AppDates.day.format(p.user!.createdAt),
          ),
        ),
        RecordColumn(
          '',
          width: 44,
          cell: (context, p) =>
              switch (p) {
                _Person(:final user?) => _userMenu(
                  user,
                  companyName: companyName,
                  ownerUid: ownerUid,
                ),
                _ => _memberMenu(
                  p.member!,
                  companyName: companyName,
                  ownerUid: ownerUid,
                ),
              } ??
              const SizedBox.shrink(),
        ),
      ],
    );
  }

  /// The words for the role of [person], and the role when it is still there.
  (String, RoleModel?) _roleOf(_Person person, RoleProvider roles) {
    final role = roles.getRoleById(
      person.user?.roleId ?? person.member!.roleId,
    );
    return (
      role?.name ??
          person.user?.roleLabel ??
          UserModel.labelOfRole(person.member!.role),
      role,
    );
  }

  /// What they may do. One's own is not for oneself to change, so that opens
  /// one's account.
  void _openPerson(BuildContext context, _Person person) {
    if (person.user case final user? when _isMe(user)) {
      openRecord(context, AppRoutes.profile, id: person.uid);
    } else {
      openPersonRights(context, person.uid);
    }
  }

  Widget _buildUserCard(
    BuildContext context,
    UserModel user, {
    required String companyName,
    required String ownerUid,
    VoidCallback? onTap,
  }) {
    final role = context.watch<RoleProvider>().getRoleById(user.roleId);
    return RecordCard(
      leading: LetterBlock(user.name),
      title: user.name,
      subtitle: user.email,
      badges: [
        StatusBadge(
          _roleName(user),
          color: role?.paint ?? AppTheme.primaryColor,
        ),
        if (_isMe(user)) StatusBadge('You', color: AppTheme.textMute(context)),
      ],
      trailing: _userMenu(user, companyName: companyName, ownerUid: ownerUid),
      onTap: onTap,
    );
  }

  /// Change role and remove. Null for oneself and for the owner: nobody can
  /// remove or re-role the owner. Until the company doc loads, fall back to
  /// whoever holds the Owner role.
  Widget? _userMenu(
    UserModel user, {
    required String companyName,
    required String ownerUid,
  }) {
    final isWorkspaceOwner = ownerUid.isNotEmpty
        ? user.uid == ownerUid
        : user.isOwner;
    if (_isMe(user) || isWorkspaceOwner) return null;
    return PopupMenuButton<String>(
      tooltip: 'More',
      onSelected: (value) {
        if (value == 'delete') {
          _confirmRemoveMember(
            uid: user.uid,
            name: user.name,
            email: user.email,
            companyName: companyName,
            activeHere: true,
          );
        } else if (value == 'assign_role') {
          _showRoleAssignSheet(user);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'assign_role',
          child: Row(
            children: [
              Icon(
                Icons.badge_rounded,
                size: 20,
                color: AppTheme.textSec(context),
              ),
              const SizedBox(width: 12),
              const Text('Change role'),
            ],
          ),
        ),
        if (!user.isOwner) ...[const PopupMenuDivider(), _removeItem(context)],
      ],
    );
  }

  PopupMenuItem<String> _removeItem(BuildContext context) => PopupMenuItem(
    value: 'delete',
    child: Row(
      children: [
        Icon(Icons.delete_rounded, size: 20, color: AppTheme.danger(context)),
        const SizedBox(width: 12),
        Text('Remove User', style: TextStyle(color: AppTheme.danger(context))),
      ],
    ),
  );

  // The sheets below use the page's own context. The card that opened them is
  // built again, or gone, by the time the answer comes.
  void _showRoleAssignSheet(UserModel user) {
    String? selectedRoleId = user.roleId.isNotEmpty ? user.roleId : null;
    bool isChanging = false;
    showSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final roles = context.read<RoleProvider>().roles;
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) => SlideUpSheet(
            title: 'Change role',
            subtitle: 'What may ${user.name} do?',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    // The rows draw their ripple on it.
                    child: Material(
                      type: MaterialType.transparency,
                      child: RadioGroup<String>(
                        groupValue: selectedRoleId,
                        onChanged: (v) =>
                            setSheetState(() => selectedRoleId = v),
                        child: Column(
                          children: [
                            for (final role in roles)
                              RadioListTile<String>(
                                value: role.id,
                                title: Text(role.name),
                                subtitle: Text(
                                  role.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                secondary: ToyBlock(
                                  icon: role.icon,
                                  color: role.paint,
                                  size: 36,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: ShimmerButton(
                    label: isChanging ? 'Saving…' : 'Save',
                    onPressed: (isChanging || selectedRoleId == null)
                        ? null
                        : () async {
                            setSheetState(() => isChanging = true);
                            final auth = context.read<AuthProvider>();
                            final ok = await auth.updateUserRoleId(
                              user.uid,
                              selectedRoleId!,
                            );
                            if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                            if (!ok) {
                              if (mounted) {
                                showErrorSnackBar(
                                  context,
                                  auth.errorMessage ??
                                      'Could not change the role.',
                                );
                              }
                              return;
                            }
                            if (mounted) {
                              setState(() => _usersStreamEpoch++);
                              final roleName = roles
                                  .firstWhere(
                                    (r) => r.id == selectedRoleId,
                                    orElse: () => roles.first,
                                  )
                                  .name;
                              showSuccessOverlay(
                                context,
                                message: '${user.name} is now $roleName',
                                popAfter: false,
                              );
                            }
                          },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Header over the members who are not using this workspace right now.
  Widget _buildElsewhereHeader(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: 8, bottom: 4),
      child: SectionHeader(
        title: _elsewhereTitle,
        subtitle: 'They can still open this business and come back any time.',
      ),
    );
  }

  /// A member whose user doc does not point at this workspace: they are using
  /// another one, or their account record is gone. Their role and permissions
  /// cannot be edited from here, only their membership removed, and not even
  /// that for the owner.
  Widget _buildElsewhereMember(
    BuildContext context,
    WorkspaceMember member, {
    required String companyName,
    required String ownerUid,
  }) {
    return RecordCard(
      leading: LetterBlock(member.displayName),
      title: member.displayName,
      subtitle: member.email == member.displayName ? null : member.email,
      trailing: _memberMenu(
        member,
        companyName: companyName,
        ownerUid: ownerUid,
      ),
    );
  }

  Widget? _memberMenu(
    WorkspaceMember member, {
    required String companyName,
    required String ownerUid,
  }) {
    final isWorkspaceOwner = ownerUid.isNotEmpty
        ? member.uid == ownerUid
        : member.roleId == RoleModel.ownerRoleId;
    if (isWorkspaceOwner) return null;
    return PopupMenuButton<String>(
      tooltip: 'More',
      onSelected: (value) {
        if (value == 'delete') {
          _confirmRemoveMember(
            uid: member.uid,
            name: member.displayName,
            email: member.email,
            companyName: companyName,
            activeHere: false,
          );
        }
      },
      itemBuilder: (context) => [_removeItem(context)],
    );
  }

  /// Confirms, then removes [uid] from this workspace only.
  ///
  /// [activeHere] says whether this is the member's active workspace, which
  /// changes what removal does to their open session.
  void _confirmRemoveMember({
    required String uid,
    required String name,
    required String email,
    required String companyName,
    required bool activeHere,
  }) {
    bool isDeleting = false;
    final who = email.isNotEmpty && email != name ? '$name ($email)' : name;
    final where = companyName.isNotEmpty ? companyName : 'this business';
    showSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) => SlideUpSheet(
          title: 'Remove User',
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  activeHere
                      ? 'Remove $who from $where?\n\nThey will not see its data any more. If '
                            'the app is open, it takes them out and tells them why. Their '
                            'account and their other businesses do not change.\n\nThe company '
                            'code will not let them back in. To take them back, send a new '
                            'invite.'
                      : 'Remove $who from $where?\n\nThey are not using this business now, so '
                            'their screen does not change. They cannot come back to it.\n\nTo '
                            'take them back, send a new invite.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppTheme.textPri(context),
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(sheetCtx),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: isDeleting
                            ? null
                            : () async {
                                setSheetState(() => isDeleting = true);
                                final auth = context.read<AuthProvider>();
                                final ok = await auth.removeMember(
                                  uid: uid,
                                  name: name,
                                  email: email,
                                );
                                if (sheetCtx.mounted) {
                                  Navigator.pop(sheetCtx);
                                }
                                if (mounted) {
                                  if (ok) {
                                    setState(() => _usersStreamEpoch++);
                                    showSuccessOverlay(
                                      context,
                                      message: '$name has been removed',
                                      popAfter: false,
                                    );
                                  } else {
                                    showErrorSnackBar(
                                      context,
                                      auth.errorMessage ??
                                          'Could not remove user',
                                    );
                                    auth.clearError();
                                  }
                                }
                              },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.danger(context),
                          side: BorderSide(color: AppTheme.danger(context)),
                        ),
                        child: isDeleting
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Remove'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showAddUserDialog(BuildContext context) {
    final nameController = TextEditingController();
    final emailController = TextEditingController();
    final passwordController = TextEditingController();
    final adminPasswordController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    String selectedRoleId = RoleModel.staffRoleId;
    // Why the last attempt failed, shown inside the sheet. The sheet used to
    // close on any failure, so a mistyped password threw away the whole form.
    final submitError = ValueNotifier<String?>(null);

    showSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => DisposeWith(
        these: [
          nameController,
          emailController,
          passwordController,
          adminPasswordController,
          submitError,
        ],
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
          ),
          child: SlideUpSheet(
            title: 'Add Staff',
            subtitle: 'They sign in with this email and password.',
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Form(
                key: formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CustomTextField(
                      controller: nameController,
                      label: 'Full Name',
                      validator: (v) =>
                          v?.isEmpty ?? true ? 'Enter name' : null,
                    ),
                    CustomTextField(
                      controller: emailController,
                      label: 'Email',
                      keyboardType: TextInputType.emailAddress,
                      validator: validateEmail,
                    ),
                    CustomTextField(
                      controller: passwordController,
                      label: 'Password for them',
                      obscureText: true,
                      validator: (v) {
                        if (v?.isEmpty ?? true) return 'Enter password';
                        if (v!.length < 6) return 'At least 6 characters';
                        return null;
                      },
                    ),
                    StatefulBuilder(
                      builder: (ctx, setLocalState) {
                        final roles = ctx.watch<RoleProvider>().roles;
                        return DropdownButtonFormField<String>(
                          initialValue: selectedRoleId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Role'),
                          items: roles
                              .map(
                                (r) => DropdownMenuItem(
                                  value: r.id,
                                  child: Text(
                                    r.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setLocalState(() => selectedRoleId = v);
                            }
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    CustomTextField(
                      controller: adminPasswordController,
                      label: 'Your own password',
                      helperText: 'To be safe. The one you sign in with.',
                      obscureText: true,
                      validator: (v) {
                        if (v?.isEmpty ?? true) {
                          return 'Enter your password';
                        }
                        return null;
                      },
                    ),
                    ValueListenableBuilder<String?>(
                      valueListenable: submitError,
                      builder: (_, error, _) => error == null
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.error_outline_rounded,
                                    size: 18,
                                    color: AppTheme.danger(context),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      error,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: AppTheme.danger(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                    Consumer<AuthProvider>(
                      builder: (context, auth, _) => ShimmerButton(
                        label: auth.isLoading ? 'Saving…' : 'Add Staff',
                        onPressed: auth.isLoading
                            ? null
                            : () async {
                                if (!checkForm(formKey)) return;
                                submitError.value = null;
                                final success = await auth.addStaffUser(
                                  name: nameController.text.trim(),
                                  email: emailController.text.trim(),
                                  password: passwordController.text,
                                  adminPassword: adminPasswordController.text,
                                  roleId: selectedRoleId,
                                );

                                if (!sheetCtx.mounted) return;
                                if (!success) {
                                  submitError.value =
                                      auth.errorMessage ??
                                      'Could not create user';
                                  return;
                                }
                                Navigator.pop(sheetCtx);
                                setState(() => _usersStreamEpoch++);
                                showSuccessOverlay(
                                  context,
                                  message:
                                      'Done! They can sign in now with this '
                                      'email and password',
                                  popAfter: false,
                                );
                              },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What User Management lists: the workspace's user docs, plus the members
/// whose user doc is not readable here because they are not using this
/// workspace right now.
class _Roster {
  const _Roster(this.users, List<WorkspaceMember> members) : _members = members;

  final List<UserModel> users;
  final List<WorkspaceMember> _members;

  List<WorkspaceMember> get elsewhere {
    final here = {for (final u in users) u.uid};
    return _members.where((m) => !here.contains(m.uid)).toList();
  }
}

/// One line of the table: somebody who uses this business, or a member who is
/// using another one.
class _Person {
  const _Person({this.user, this.member});

  final UserModel? user;
  final WorkspaceMember? member;

  String get uid => user?.uid ?? member!.uid;
  String get name => (user?.name ?? member!.displayName).trim();
  String get email => user?.email ?? member!.email;
}
