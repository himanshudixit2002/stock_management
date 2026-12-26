// ignore_for_file: use_build_context_synchronously
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/platform_config_model.dart';
import '../../models/role_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/platform_news_provider.dart';
import '../../providers/role_provider.dart';
import '../../utils/person_key.dart';
import '../../utils/responsive.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/confirm_sign_out.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/record_card.dart';
import '../../widgets/success_overlay.dart';
import '../auth/opened_link.dart';
import '../auth/widgets/invitation_step.dart' show askingForInvitation;
import '../closed/closed_screen.dart' show ReachSupport;
import '../settings/settings_page_shell.dart';
import '../super_admin/platform_claim_card.dart';
import 'invite_code_dialog.dart';
import 'unsent_bills.dart';

class CompanySwitcherScreen extends StatefulWidget {
  const CompanySwitcherScreen({super.key});

  @override
  State<CompanySwitcherScreen> createState() => _CompanySwitcherScreenState();
}

class _CompanySwitcherScreenState extends State<CompanySwitcherScreen> {
  bool _isSwitching = false;
  bool _loadingMeta = false;

  /// Whether [_creatorCompanyIds] was ever answered. Empty can also mean that nobody
  /// has.
  bool _knowsWhose = false;
  Map<String, String> _joinCodes = {};
  Set<String> _creatorCompanyIds = {};
  UnsentBills _unsent = const UnsentBills([]);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadSwitcherMeta();
      _loadUnsent();
    });
  }

  Future<void> _loadUnsent() async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final unsent = await UnsentBills.load(
      mine: {
        user.companyId,
        for (final m in user.companyMemberships) m.companyId,
      }..remove(''),
    );
    if (mounted) setState(() => _unsent = unsent);
  }

  Future<void> _loadSwitcherMeta() async {
    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;
    if (user == null) return;

    final ids = <String>{user.companyId};
    for (final m in user.companyMemberships) {
      ids.add(m.companyId);
    }

    setState(() => _loadingMeta = true);
    try {
      final meta = await auth.getCompanySwitcherMeta(ids);
      if (!mounted) return;
      setState(() {
        _joinCodes = Map.from(meta.joinCodes);
        _creatorCompanyIds = Set.from(meta.creatorCompanyIds);
        _knowsWhose = true;
        _loadingMeta = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMeta = false);
    }
  }

  Future<void> _switchCompany(
    BuildContext context,
    CompanyMembership membership,
  ) async {
    final auth = context.read<AuthProvider>();
    if (membership.companyId == auth.currentUser?.companyId) return;

    setState(() => _isSwitching = true);
    final ok = await auth.switchCompany(membership);
    if (!mounted) return;
    setState(() => _isSwitching = false);

    if (ok) {
      showSuccessOverlay(
        context,
        message: 'Switched to ${membership.companyName}',
      );
    } else {
      showErrorSnackBar(context, auth.errorMessage ?? 'Could not switch');
    }
  }

  /// Whether a new shop needs an invitation now. Whoever has a shop of their own
  /// open was let in before. While nobody has answered yet whose it is, they are not
  /// asked for one: whoever does need it is told so when they try.
  bool _needsInvitation(AuthProvider auth) {
    final says =
        context.read<PlatformNewsProvider?>()?.config ?? const PlatformConfig();
    if (says.newShops != NewShops.byInvitation) return false;
    final open = auth.currentUser?.companyId ?? '';
    return open.isEmpty || (_knowsWhose && !_creatorCompanyIds.contains(open));
  }

  void _showCreateCompanyDialog(BuildContext context) async {
    final said = await showDialog<({String name, String invitation})>(
      context: context,
      builder: (_) => _CreateCompanyDialog(
        asksInvitation: _needsInvitation(context.read<AuthProvider>()),
      ),
    );
    if (said == null || !mounted) return;
    final name = said.name;
    final auth = context.read<AuthProvider>();
    final m = await auth.createNewCompany(name, invitation: said.invitation);
    if (!mounted) return;
    if (m != null) {
      if (said.invitation.isNotEmpty) OpenedLink.invitationUsed();
      // It can be the one they had begun, under the name it got then.
      showSuccessSnackBar(context, '"${m.companyName}" is ready');
      await _loadSwitcherMeta();
    } else {
      showErrorSnackBar(
        context,
        auth.errorMessage ?? 'Could not make the shop.',
      );
    }
  }

  void _showJoinCompanyDialog(BuildContext context) async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => const _JoinCompanyDialog(),
    );
    if (code == null || code.length < 6 || !mounted) return;
    final auth = context.read<AuthProvider>();
    final ok = await auth.joinCompany(code);
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(
        context,
        'You are in ${auth.currentUser?.companyName ?? 'the shop'}',
      );
      await _loadSwitcherMeta();
    } else {
      showErrorSnackBar(context, auth.errorMessage ?? 'Could not join');
    }
  }

  Future<void> _ensureCodeForCompany(
    BuildContext context,
    String companyId,
  ) async {
    final auth = context.read<AuthProvider>();
    final code = await auth.ensurePermanentJoinCodeForCompany(companyId);
    if (!mounted) return;
    if (code != null) {
      showSuccessSnackBar(context, 'Your shop has a code now');
      await _loadSwitcherMeta();
    } else {
      showErrorSnackBar(
        context,
        auth.errorMessage ?? 'Could not make a shop code.',
      );
    }
  }

  Future<void> _confirmRegeneratePermanentCode(BuildContext context) async {
    final auth = context.read<AuthProvider>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Make a new shop code?'),
        content: const Text(
          'The old one lets nobody in any more. New people need the new code.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ShimmerButton.inDialog(
            label: 'Make new',
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final code = await auth.regeneratePermanentJoinCode();
    if (!mounted) return;
    if (code != null) {
      showSuccessSnackBar(context, 'New shop code: $code');
      await _loadSwitcherMeta();
    } else {
      showErrorSnackBar(
        context,
        auth.errorMessage ?? 'Could not make a new code',
      );
    }
  }

  void _confirmLeave(BuildContext context, CompanyMembership membership) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Leave ${membership.companyName}?'),
        content: const Text(
          'You will not see it any more. To come back you need a new invite.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(88, 44),
              backgroundColor: AppTheme.danger(ctx),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              final auth = context.read<AuthProvider>();
              final ok = await auth.leaveCompany(membership);
              if (!mounted) return;
              if (ok) {
                showSuccessSnackBar(
                  context,
                  'Left "${membership.companyName}"',
                );
                await _loadSwitcherMeta();
              } else {
                showErrorSnackBar(
                  context,
                  auth.errorMessage ?? 'Could not leave',
                );
              }
            },
            child: const Text('Leave'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final signups =
        context.watch<PlatformNewsProvider?>()?.config.signupsOpen ?? true;
    final asksInvitation = signups && _needsInvitation(auth);
    final user = auth.currentUser;
    final activeId = user?.companyId ?? '';
    final companyName = user?.companyName ?? 'Your shop';
    final roles = context.watch<RoleProvider>();
    // The code lets anybody in, so it is for those who may let somebody in. It
    // stood here for every helper, with "It always works" beside it.
    bool mayAdd(String companyId, String role) => companyId == activeId
        ? user?.hasPermission(AppPermissions.manageUsers) ?? false
        : role == 'admin' || role == 'owner';
    // Only this shop's own roles are known here. "Staff" for a cashier of
    // another shop would be wrong, so then there is no word.
    String roleName(String companyId, String roleId, String role) =>
        companyId == activeId
        ? roles.nameOf(roleId, role: role)
        : roleId.isEmpty
        ? UserModel.labelOfRole(role)
        : RoleModel.readyName(roleId);
    final memberships = user?.companyMemberships ?? [];
    final side = Responsive.horizontalPadding(context);
    final mine = [
      if (activeId.isEmpty && user != null)
        _buildNoWorkspaceBanner(
          context,
          auth,
          hasOtherWorkspaces: memberships.isNotEmpty,
        ),
      // Who runs the platform is in no shop, and has nowhere else to say so.
      if (activeId.isEmpty && user != null) const PlatformClaimCard(),
      if (!_unsent.isEmpty) UnsentBillsPanel(_unsent),
      if (activeId.isNotEmpty || memberships.isNotEmpty) ...[
        SectionHeader(
          title: memberships.length > 1 || activeId.isEmpty
              ? 'Your shops'
              : 'Your shop',
        ),
        const SizedBox(height: 4),
      ],
      // A workspace-less account has no current company to show.
      if (memberships.isEmpty && user != null && activeId.isNotEmpty)
        AnimatedListItem(
          index: 0,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _buildCompanyCard(
              context,
              companyId: user.companyId,
              name: companyName,
              role: roleName(user.companyId, user.roleId, user.role),
              isActive: true,
              isCreator: _creatorCompanyIds.contains(user.companyId),
              mayAdd: mayAdd(user.companyId, user.role),
              permanentCode: _joinCodes[user.companyId],
              onTap: null,
              onLeave: null,
            ),
          ),
        ),
      ...memberships.asMap().entries.map(
        (entry) => AnimatedListItem(
          index: entry.key,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _buildCompanyCard(
              context,
              companyId: entry.value.companyId,
              name: entry.value.companyName,
              // The list on the account can be older than the role itself.
              role: entry.value.companyId == activeId
                  ? roleName(activeId, user!.roleId, user.role)
                  : roleName(
                      entry.value.companyId,
                      entry.value.roleId,
                      entry.value.role,
                    ),
              isActive: entry.value.companyId == activeId,
              isCreator: _creatorCompanyIds.contains(entry.value.companyId),
              mayAdd: mayAdd(entry.value.companyId, entry.value.role),
              permanentCode: _joinCodes[entry.value.companyId],
              onTap: entry.value.companyId == activeId
                  ? null
                  : () => _switchCompany(context, entry.value),
              // Not for a workspace you created: you own it,
              // and leaving would strand it.
              onLeave:
                  entry.value.companyId == activeId ||
                      _creatorCompanyIds.contains(entry.value.companyId)
                  ? null
                  : () => _confirmLeave(context, entry.value),
            ),
          ),
        ),
      ),
    ];
    final more = [
      const SectionHeader(
        title: 'More than one shop?',
        subtitle: 'One account is enough for all of them.',
      ),
      const SizedBox(height: 4),
      RowPanel(
        children: [
          AppListRow(
            icon: Icons.add_business_rounded,
            accent: AppTheme.successColor,
            title: 'Open one more shop',
            subtitle: !signups
                ? 'No new shops are taken now. Ask support.'
                : asksInvitation
                ? _creatorCompanyIds.isEmpty
                      ? 'You need an invitation for it now'
                      // The database looks at the shop that is open.
                      : 'Open your own shop first. Then you need no invitation.'
                : 'It gets its own stock, bills and people',
            enabled: signups,
            onTap: () => _showCreateCompanyDialog(context),
          ),
          AppListRow(
            icon: Icons.group_add_rounded,
            accent: AppTheme.infoColor,
            title: 'Join another shop',
            subtitle: 'With a code from the people there',
            onTap: () => _showJoinCompanyDialog(context),
          ),
        ],
      ),
    ];

    return AppScreenScaffold(
      icon: Icons.business_rounded,
      iconColor: AppTheme.indigoColor,
      title: 'Your shops',
      constrainWidth: false,
      maxWidth: settingsWidth,
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh_rounded),
          tooltip: 'Load codes again',
          onPressed: _loadingMeta ? null : () => _loadSwitcherMeta(),
        ),
        if (activeId.isNotEmpty && mayAdd(activeId, user?.role ?? ''))
          IconButton(
            icon: const Icon(Icons.person_add_rounded),
            tooltip: 'Invite somebody',
            onPressed: () => showInviteCode(context),
          ),
      ],
      body: Stack(
        children: [
          RefreshIndicator(
            color: AppTheme.primary(context),
            onRefresh: _loadSwitcherMeta,
            child: FormSides.fitsIn(context)
                ? FormSides(maxWidth: settingsWidth, main: mine, side: more)
                : PageWidth(
                    width: Responsive.formMaxWidth(context),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(side, 4, side, 32),
                      children: [...mine, const SizedBox(height: 16), ...more],
                    ),
                  ),
          ),
          if (_isSwitching || auth.isLoading)
            Positioned.fill(
              child: ColoredBox(
                color: AppTheme.textPri(context).withValues(alpha: 0.18),
                child: Center(
                  child: GlassPanel(
                    borderRadius: 16,
                    useContentVariant: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 24,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(
                          color: AppTheme.primary(context),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Opening the shop…',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Shown when the account is in no workspace, which is what this screen is
  /// when the app shell has nothing else to show. That happens after an admin
  /// removes them from the workspace they were using, after leaving their last
  /// one, or after a platform admin purges it.
  Widget _buildNoWorkspaceBanner(
    BuildContext context,
    AuthProvider auth, {
    required bool hasOtherWorkspaces,
  }) {
    final notice = auth.accessNotice;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "You're not in a shop",
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            if (notice != null) ...[
              Text(
                notice,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 6),
            ],
            Text(
              hasOtherWorkspaces
                  ? 'Open one of your shops, join another with a code from the '
                        'people there, or open your own.'
                  : 'Join a shop with a code from the people there, or open your '
                        'own.',
              style: TextStyle(
                fontSize: 13,
                color: AppTheme.textSec(context),
                height: 1.5,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: auth.isLoading
                    ? null
                    : () async {
                        if (await confirmSignOut(context, askFirst: false)) {
                          await auth.logout();
                        }
                      },
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Sign out'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompanyCard(
    BuildContext context, {
    required String companyId,
    required String name,
    required String role,
    required bool isActive,
    required bool isCreator,
    required bool mayAdd,
    String? permanentCode,
    VoidCallback? onTap,
    VoidCallback? onLeave,
  }) {
    final code = permanentCode?.trim();
    final hasCode = code != null && code.isNotEmpty;
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: AppTheme.textSec(context),
    );

    return GlassPanel(
      useContentVariant: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  LetterBlock(name, size: 56),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 5,
                          children: [
                            if (isActive)
                              const StatusBadge(
                                'You are here',
                                color: AppTheme.successColor,
                              ),
                            if (role.isNotEmpty)
                              StatusBadge(role, color: AppTheme.primaryColor),
                          ],
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<VoidCallback>(
                    tooltip: 'More',
                    icon: const Icon(Icons.more_vert_rounded),
                    onSelected: (run) => run(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: () {
                          Clipboard.setData(ClipboardData(text: companyId));
                          showSuccessSnackBar(context, 'ID copied');
                        },
                        child: const Text('Copy the ID for support'),
                      ),
                      if (mayAdd && isActive && hasCode)
                        PopupMenuItem(
                          value: () => _confirmRegeneratePermanentCode(context),
                          child: const Text('Make a new shop code'),
                        ),
                      if (onLeave != null)
                        PopupMenuItem(
                          value: onLeave,
                          child: Text(
                            'Leave this shop',
                            style: TextStyle(color: AppTheme.danger(context)),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              if (mayAdd) const SizedBox(height: 14),
              if (mayAdd && hasCode) ...[
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                  decoration: BoxDecoration(
                    color: AppTheme.well(context),
                    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Shop code', style: quiet),
                            Text(
                              code,
                              style: AppTheme.display(
                                20,
                                height: 1.25,
                                color: AppTheme.textPri(context),
                              ).copyWith(letterSpacing: 2),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy the shop code',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: code));
                          showSuccessSnackBar(context, 'Shop code copied');
                        },
                        icon: const Icon(Icons.copy_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Whoever types this code into the app is in your shop. Give it '
                  'only to people you know. When you remove somebody, you get a '
                  'new code.',
                  style: quiet,
                ),
              ] else if (mayAdd && isCreator)
                OutlinedButton.icon(
                  onPressed: () => _ensureCodeForCompany(context, companyId),
                  icon: const Icon(Icons.vpn_key_rounded, size: 18),
                  label: const Text('Make a shop code'),
                )
              else if (mayAdd)
                Text('No shop code yet. The owner can make one.', style: quiet),
              if (!isActive && onTap != null) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: onTap,
                  child: const Text('Open this one'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CreateCompanyDialog extends StatefulWidget {
  const _CreateCompanyDialog({required this.asksInvitation});

  final bool asksInvitation;

  @override
  State<_CreateCompanyDialog> createState() => _CreateCompanyDialogState();
}

class _CreateCompanyDialogState extends State<_CreateCompanyDialog> {
  final _nameCtrl = TextEditingController();
  late final _invitationCtrl = TextEditingController(
    text: switch (OpenedLink.invitation) {
      final code? => InvitationCode.shown(code),
      null => '',
    },
  );
  String? _wrong;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _invitationCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final code = InvitationCode.read(_invitationCtrl.text);
    if (widget.asksInvitation && code == null) {
      setState(() => _wrong = 'It has 8 letters and digits');
      return;
    }
    Navigator.pop(context, (name: name, invitation: code ?? ''));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 440),
      title: Text(
        widget.asksInvitation ? 'Open your shop' : 'Open one more shop',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            textInputAction: widget.asksInvitation
                ? TextInputAction.next
                : TextInputAction.done,
            scrollPadding: const EdgeInsets.only(bottom: 100),
            onSubmitted: widget.asksInvitation ? null : (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'Name of the shop',
              hintText: 'e.g. Sharma Kirana 2',
            ),
          ),
          if (widget.asksInvitation) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _invitationCtrl,
              keyboardType: TextInputType.visiblePassword,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: const [InvitationCodeFormatter()],
              textInputAction: TextInputAction.done,
              scrollPadding: const EdgeInsets.only(bottom: 100),
              onChanged: (_) {
                if (_wrong != null) setState(() => _wrong = null);
              },
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Your invitation',
                hintText: '8 letters and digits',
                errorText: _wrong,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'New shops come in by invitation now. Ask us for one.',
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: AppTheme.textSec(context),
              ),
            ),
            const SizedBox(height: 10),
            ListenableBuilder(
              listenable: _nameCtrl,
              builder: (context, _) =>
                  ReachSupport(about: askingForInvitation(_nameCtrl.text)),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ShimmerButton.inDialog(label: 'Open', onPressed: _submit),
      ],
    );
  }
}

class _JoinCompanyDialog extends StatefulWidget {
  const _JoinCompanyDialog();

  @override
  State<_JoinCompanyDialog> createState() => _JoinCompanyDialogState();
}

class _JoinCompanyDialogState extends State<_JoinCompanyDialog> {
  final _codeCtrl = TextEditingController();

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _codeCtrl.text.trim().toUpperCase();
    if (code.length < 6) return;
    Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 440),
      title: const Text('Join another shop'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Ask the owner of that shop for a code. It has 6 letters and '
            'numbers.',
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: AppTheme.textSec(context),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _codeCtrl,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.done,
            scrollPadding: const EdgeInsets.only(bottom: 100),
            maxLength: 6,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'Code',
              hintText: 'e.g. ABC123',
              counterText: '',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ShimmerButton.inDialog(label: 'Join', onPressed: _submit),
      ],
    );
  }
}
