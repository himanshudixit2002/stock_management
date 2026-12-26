import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/theme.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/role_provider.dart';
import '../../utils/person_key.dart';
import '../../utils/responsive.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/confirm_sign_out.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/record_card.dart';
import '../../widgets/success_overlay.dart';
import '../../widgets/show_sheet.dart';
import '../../config/app_navigation.dart';
import '../customers/form_check.dart';
import '../settings/settings_focus.dart';
import '../settings/settings_page_shell.dart';
import '../../utils/date_formats.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.focusId});

  /// Section to scroll to and flash, when arrived at from settings search.
  final String? focusId;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> with SettingsFocusMixin {
  static const double _width = PageWidths.form;

  bool _isEditingName = false;
  bool _resolvedFocus = false;
  late TextEditingController _nameCtrl;
  late TextEditingController _phoneCtrl;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider>().currentUser;
    _nameCtrl = TextEditingController(text: user?.name ?? '');
    _phoneCtrl = TextEditingController(text: user?.phone ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;
    if (user == null) return const SizedBox.shrink();

    if (!_resolvedFocus) {
      _resolvedFocus = true;
      focusAfterLayout(widget.focusId ?? settingsAnchorOf(context));
    }

    final hPad = Responsive.horizontalPadding(context);
    // Both of these act on the signed-in account, not the workspace being
    // looked at, so an inspecting super-admin must not be offered them here.
    final inspecting = auth.isInspecting;

    final wide = FormSides.fitsIn(context);
    final name = KeyedSubtree(
      key: keyFor('account.profile'),
      child: FadeSlideIn(index: 0, child: _buildAvatarHeader(context, user)),
    );
    final logOut = Align(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: Responsive.isMobile(context) ? double.infinity : 320,
        ),
        child: OutlinedButton.icon(
          onPressed: () => _confirmLogout(context),
          icon: const Icon(Icons.logout_rounded, size: 20),
          label: const Text('Log out'),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppTheme.danger(context),
          ),
        ),
      ),
    );
    final account = [
      KeyedSubtree(
        key: keyFor('account.info'),
        child: FadeSlideIn(
          index: 1,
          child: _buildAccountInfoSection(context, user),
        ),
      ),
      if (!inspecting) ...[
        const SizedBox(height: 12),
        RowPanel(
          children: [
            KeyedSubtree(
              key: keyFor('account.security'),
              // The digits of a key are the owner's to change: they are asked for
              // them when somebody forgets, and have to know them then.
              child: PersonKey.isKey(user.email)
                  ? AppListRow(
                      icon: Icons.vpn_key_rounded,
                      accent: AppTheme.indigoColor,
                      title: 'Your six digits',
                      subtitle: '${auth.askOwner} when you want new ones',
                      index: 2,
                      highlighted: isFlashing('account.security'),
                      showChevron: false,
                    )
                  : AppListRow(
                      icon: Icons.lock_rounded,
                      accent: AppTheme.indigoColor,
                      title: 'Change password',
                      subtitle: 'Choose a new one for this account',
                      index: 2,
                      highlighted: isFlashing('account.security'),
                      onTap: () => _showChangePasswordSheet(context),
                    ),
            ),
            KeyedSubtree(
              key: keyFor('account.danger'),
              child: AppListRow(
                icon: Icons.delete_forever_rounded,
                accent: AppTheme.dangerColor,
                title: PersonKey.isKey(user.email)
                    ? 'Give the key back'
                    : 'Delete account',
                subtitle: PersonKey.isKey(user.email)
                    ? 'You will not see the shop any more'
                    : 'Removes your account and data forever',
                index: 3,
                highlighted: isFlashing('account.danger'),
                onTap: () => _showDeleteAccountSheet(context),
              ),
            ),
          ],
        ),
      ],
    ];

    return AppScreenScaffold(
      icon: Icons.person_rounded,
      title: 'Profile',
      constrainWidth: !wide,
      maxWidth: wide ? _width : null,
      // A form's width, like the settings pages. At the shared 1600 px cap
      // the sign-out button ran 1312 px wide on a desktop.
      body: wide
          ? PageWidth(
              width: _width,
              child: ListView(
                padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 40),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 20,
                    children: [
                      SizedBox(
                        width: 280,
                        child: GlassPanel(
                          useContentVariant: true,
                          padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
                          child: Column(
                            children: [
                              name,
                              if (!inspecting) ...[
                                const SizedBox(height: 20),
                                logOut,
                              ],
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: account,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            )
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: Responsive.formMaxWidth(context),
                ),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 40),
                  children: [
                    name,
                    const SizedBox(height: 20),
                    ...account,
                    if (!inspecting) ...[const SizedBox(height: 20), logOut],
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildAvatarHeader(BuildContext context, dynamic user) {
    return Column(
      children: [
        LetterBlock(user.name, size: 84),
        const SizedBox(height: 14),
        if (_isEditingName)
          _buildNameEditor(context)
        else
          Tooltip(
            message: 'Change your name',
            // An InkWell, so that the keyboard of a computer gets there too.
            child: InkWell(
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
              onTap: () => setState(() {
                _nameCtrl.text = user.name;
                _isEditingName = true;
              }),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        user.name,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.edit_rounded,
                      size: 18,
                      color: AppTheme.primary(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 4),
        if (context.watch<RoleProvider>().nameOf(user.roleId, role: user.role)
            case final role when role.isNotEmpty)
          StatusBadge(role, color: AppTheme.primaryColor),
      ],
    );
  }

  Widget _buildNameEditor(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _nameCtrl,
              autofocus: true,
              textAlign: TextAlign.center,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPri(context),
              ),
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
              onSubmitted: (_) => _saveName(),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: Icon(Icons.check_rounded, color: AppTheme.success(context)),
            onPressed: _saveName,
            tooltip: 'Save',
          ),
          IconButton(
            icon: Icon(Icons.close_rounded, color: AppTheme.textMute(context)),
            onPressed: () => setState(() => _isEditingName = false),
            tooltip: 'Cancel',
          ),
        ],
      ),
    );
  }

  Future<void> _saveName() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;

    final auth = context.read<AuthProvider>();
    final ok = await auth.updateProfile(name: name);
    if (mounted) {
      setState(() => _isEditingName = false);
      HapticFeedback.mediumImpact();
      if (ok) {
        showSuccessOverlay(context, message: 'Name updated!', popAfter: false);
      } else {
        showErrorSnackBar(
          context,
          auth.errorMessage ?? 'Could not update name',
        );
        auth.clearError();
      }
    }
  }

  Widget _buildAccountInfoSection(BuildContext context, dynamic user) {
    return GlassSectionCard(
      title: 'About you',
      child: Column(
        children: [
          if (PersonKey.numberOf(user.email) case final number?)
            _InfoRow(label: 'Key', value: PersonKey.shown(number))
          else
            _InfoRow(label: 'Email', value: user.email),
          _InfoRow(
            label: 'Phone',
            value: user.phone.isNotEmpty ? user.phone : 'Not added',
          ),
          _InfoRow(
            label: 'Company',
            value: user.companyName.isNotEmpty ? user.companyName : 'None',
          ),
          _InfoRow(
            label: 'Member since',
            value: AppDates.day.format(user.createdAt),
          ),
        ],
      ),
    );
  }

  void _showChangePasswordSheet(BuildContext context) {
    final currentPw = TextEditingController();
    final newPw = TextEditingController();
    final confirmPw = TextEditingController();
    final formKey = GlobalKey<FormState>();

    showSheet<void>(
      context: context,
      constraints: Responsive.sheetConstraints(context),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => DisposeWith(
        these: [currentPw, newPw, confirmPw],
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
          ),
          child: SlideUpSheet(
            title: 'Change password',
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Form(
                key: formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: Column(
                  children: [
                    TextFormField(
                      controller: currentPw,
                      decoration: const InputDecoration(
                        labelText: 'Current password',
                      ),
                      obscureText: true,
                      validator: (v) =>
                          (v == null || v.isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: newPw,
                      decoration: const InputDecoration(
                        labelText: 'New password',
                      ),
                      obscureText: true,
                      onChanged: (_) => formKey.currentState?.validate(),
                      validator: (v) {
                        if (v == null || v.isEmpty) return 'Required';
                        if (v.length < 6) return 'At least 6 characters';
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: confirmPw,
                      decoration: const InputDecoration(
                        labelText: 'New password again',
                      ),
                      obscureText: true,
                      validator: (v) {
                        if (v == null || v.isEmpty) {
                          return 'Type the new password again';
                        }
                        if (v != newPw.text) {
                          return 'Passwords do not match';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 20),
                    Consumer<AuthProvider>(
                      builder: (context, auth, _) => ShimmerButton(
                        label: auth.isLoading ? 'Saving…' : 'Save',
                        onPressed: auth.isLoading
                            ? null
                            : () async {
                                if (!formKey.currentState!.validate()) {
                                  return;
                                }
                                final ok = await auth.changePassword(
                                  currentPw.text,
                                  newPw.text,
                                );
                                if (sheetCtx.mounted) {
                                  Navigator.pop(sheetCtx);
                                  HapticFeedback.mediumImpact();
                                  if (ok) {
                                    showSuccessSnackBar(
                                      context,
                                      'Password changed!',
                                    );
                                  } else {
                                    showErrorSnackBar(
                                      context,
                                      auth.errorMessage ??
                                          'Could not change the password.',
                                    );
                                  }
                                  auth.clearError();
                                }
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

  /// The shops that go with this account: those it opened itself. Being an
  /// admin of somebody's shop deletes nothing of it, and the text said it did.
  /// Null when that could not be read.
  Future<List<String>?> _shopsThatGo(AuthProvider auth, UserModel user) async {
    final names = {
      if (user.companyId.isNotEmpty) user.companyId: user.companyName,
      for (final m in user.companyMemberships) m.companyId: m.companyName,
    }..remove('');
    try {
      final meta = await auth.getCompanySwitcherMeta(names.keys);
      return [
        for (final id in meta.creatorCompanyIds)
          if (names[id] case final name?) name.isEmpty ? 'your shop' : name,
      ];
    } catch (_) {
      return null;
    }
  }

  static String _whatGoes(List<String>? shops) => switch (shops) {
    null =>
      'Your account will be deleted forever. If you opened a shop yourself, it '
          'is deleted too, with its goods, bills and customers.',
    [] =>
      'Your account will be deleted forever. The shop you work in stays as it '
          'is, and you will not see it again.',
    _ =>
      'Your account will be deleted forever, and with it ${shops.join(' and ')}: '
          'all goods, bills, customers and history.',
  };

  Future<void> _showDeleteAccountSheet(BuildContext context) async {
    final auth = context.read<AuthProvider>();
    final user = auth.currentUser!;
    final hasKey = PersonKey.isKey(user.email);
    final whatGoes = hasKey
        ? 'The key opens nothing any more. The shop stays as it is. To come '
              'back you need a new key from the owner.'
        : _whatGoes(await _shopsThatGo(auth, user));
    if (!context.mounted) return;
    final passwordCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    showSheet<void>(
      context: context,
      constraints: Responsive.sheetConstraints(context),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => DisposeWith(
        these: [passwordCtrl],
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
          ),
          child: SlideUpSheet(
            title: hasKey ? 'Give the key back?' : 'Delete account',
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Form(
                key: formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'You cannot undo this',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppTheme.danger(context),
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      whatGoes,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.textPri(context),
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 20),
                    TextFormField(
                      controller: passwordCtrl,
                      decoration: InputDecoration(
                        labelText: hasKey ? 'Your six digits' : 'Your password',
                        helperText: 'So that we know it is you',
                      ),
                      obscureText: true,
                      keyboardType: hasKey ? TextInputType.number : null,
                      validator: (v) => (v == null || v.isEmpty)
                          ? hasKey
                                ? 'Type your six digits'
                                : 'Password is required'
                          : null,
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
                          child: Consumer<AuthProvider>(
                            builder: (context, auth, _) => OutlinedButton(
                              onPressed: auth.isLoading
                                  ? null
                                  : () async {
                                      if (!formKey.currentState!.validate()) {
                                        return;
                                      }
                                      final ok = await auth.deleteAccount(
                                        passwordCtrl.text,
                                      );
                                      if (sheetCtx.mounted) {
                                        Navigator.pop(sheetCtx);
                                      }
                                      if (ok && context.mounted) {
                                        Navigator.of(
                                          context,
                                        ).popUntil((route) => route.isFirst);
                                      } else if (context.mounted) {
                                        showErrorSnackBar(
                                          context,
                                          auth.errorMessage ??
                                              'Could not delete account',
                                        );
                                        auth.clearError();
                                      }
                                    },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.danger(context),
                                side: BorderSide(
                                  color: AppTheme.danger(context),
                                ),
                              ),
                              child: auth.isLoading
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(hasKey ? 'Give back' : 'Delete'),
                            ),
                          ),
                        ),
                      ],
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

  void _confirmLogout(BuildContext context) async {
    final confirmed = await confirmSignOut(context);
    if (confirmed && context.mounted) {
      await context.read<AuthProvider>().logout();
      if (context.mounted) {
        context.goAppRoute('/');
      }
    }
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: AppTheme.textTer(context)),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
