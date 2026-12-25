import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/shop_rooms.dart';
import '../../config/theme.dart';
import '../../models/person_rights.dart';
import '../../providers/auth_provider.dart';
import '../../providers/role_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/show_sheet.dart';
import 'job_sheet.dart';
import 'key_panel.dart';
import 'own_password_sheet.dart';
import 'remove_person_sheet.dart';
import 'rights_draft.dart';
import 'rooms_editor.dart';
import 'roster.dart';
import 'their_eyes_sheet.dart';

/// Everything about one person in the shop: the rooms they may go into, their
/// job, their key, and the way out.
class PersonScreen extends StatefulWidget {
  const PersonScreen({super.key, required this.uid});

  final String uid;

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen> {
  // Held here, or the people would be asked for again with every tap.
  late final Stream<Roster> _roster = Roster.of(context.read<AuthProvider>());

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.manageUsers,
    featureName: 'People',
    child: StreamBuilder<Roster>(
      stream: _roster,
      builder: (context, snapshot) {
        final person = snapshot.data?.byUid(widget.uid);
        if (person != null) return _PersonPage(person: person);
        return AppScreenScaffold(
          icon: Icons.person_rounded,
          title: 'People',
          constrainWidth: false,
          body: snapshot.hasError
              ? const EmptyStateWidget(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not load the people',
                  subtitle: 'Check the internet, then open this page again.',
                )
              : !snapshot.hasData
              ? const ShimmerLoading(layout: ShimmerLayout.listTile)
              : const EmptyStateWidget(
                  icon: Icons.person_off_rounded,
                  title: 'Not in your shop any more',
                  subtitle: 'They left, or somebody took the key back.',
                ),
        );
      },
    ),
  );
}

class _PersonPage extends StatefulWidget {
  const _PersonPage({required this.person});

  final Person person;

  @override
  State<_PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<_PersonPage> {
  late PersonRights _rights = _read();
  late final RightsDraft _draft = RightsDraft(_rights.now);
  bool _saving = false;

  Person get _person => widget.person;
  String get _name => _person.name.isEmpty ? 'No name' : _person.name;

  PersonRights _read() =>
      _person.rights(context.read<RoleProvider>().getRoleById);

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  /// The person or their role changed, here or on another phone.
  void _catchUp() {
    final now = _read();
    if (now.job?.id == _rights.job?.id &&
        now.isFull == _rights.isFull &&
        mapEquals(_rights.now, now.now)) {
      return;
    }
    _rights = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _draft.adopt(now.now);
    });
  }

  Future<void> _save() async {
    if (_saving || !_draft.isChanged) return;
    String? password;
    if (_draft.opensCupboard) {
      password = await askOwnPassword(
        context,
        why:
            'You open your cupboard for $_name: buying prices, profit and '
            'reports.',
        button: 'Open it',
      );
      if (password == null || !mounted) return;
    }
    final changes = _draft.changes;
    final before = {
      for (final right in changes.keys) right: _draft.saved[right] ?? false,
    };
    final asTheirJob =
        _rights.job != null &&
        _draft.isJust(_rights.job!.permissions) &&
        _rights.special.isNotEmpty;
    setState(() => _saving = true);
    final auth = context.read<AuthProvider>();
    final saved = asTheirJob
        // As everybody with that job again, so they need nothing of their own.
        ? await auth.giveJob(
            uid: _person.uid,
            name: _name,
            roleId: _rights.job!.id,
            roleName: _rights.job!.name,
          )
        : await auth.changeRights(
            uid: _person.uid,
            name: _name,
            changes: changes,
            ownPassword: password,
          );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!saved) {
      showErrorSnackBar(
        context,
        auth.errorMessage ?? 'That was not saved. Try again.',
      );
      auth.clearError();
      return;
    }
    _draft.wasSaved();
    showUndoSnackBar(context, 'Saved. It counts at once.', () async {
      final back = await auth.changeRights(
        uid: _person.uid,
        name: _name,
        changes: before,
      );
      if (!mounted) return;
      if (back) {
        showSuccessSnackBar(context, 'As it was before');
      } else {
        showErrorSnackBar(context, auth.errorMessage ?? 'Try again.');
      }
    });
  }

  Future<void> _showKey() async {
    final auth = context.read<AuthProvider>();
    final found = await auth.keyOf(_person.uid);
    if (!mounted) return;
    if (found.key == null) {
      showErrorSnackBar(
        context,
        found.loaded
            ? 'This key is not written down any more. Take it back and give a '
                  'new one.'
            : 'The key did not load. Check the internet. Only an owner can see '
                  'the digits.',
      );
      return;
    }
    var key = found.key!;
    await showSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: Colors.transparent,
      builder: (_) => SlideUpSheet(
        title: '$_name’s key',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: StatefulBuilder(
            builder: (context, setSheetState) => KeyPanel(
              name: _name,
              line: _jobName,
              held: key,
              onChanged: (changed) => setSheetState(() => key = changed),
            ),
          ),
        ),
      ),
    );
  }

  String get _jobName {
    final name = context.read<RoleProvider>().nameOf(
      _person.roleId,
      role: _person.role,
    );
    return name.isEmpty ? 'No job' : name;
  }

  @override
  Widget build(BuildContext context) {
    context.watch<RoleProvider>();
    _catchUp();
    final me = context.watch<AuthProvider>().currentUser;
    final ownerUid = context.watch<SettingsProvider>().company?.adminUid ?? '';
    final isOwner = ownerUid.isEmpty
        ? _person.user?.isOwner ?? false
        : _person.uid == ownerUid;
    final isMe = _person.uid == me?.uid;
    final vis = FeatureVisibility.watch(context);
    bool used(String right) => ShopRooms.isUsed(right, vis.allows);
    final canChange = !isOwner && !isMe && !_rights.isFull;

    return ListenableBuilder(
      listenable: _draft,
      builder: (context, _) {
        final wide = FormSides.fitsIn(context);
        final changed = _draft.isChanged;
        final save = ShimmerButton(
          label: _saving ? 'Saving…' : 'Save',
          onPressed: _saving || !changed ? null : _save,
        );
        final rooms = [
          RoomsView(
            draft: _draft,
            used: used,
            name: _name,
            canChange: canChange,
          ),
          if (_person.user case final user? when canChange) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: AppTheme.flushText,
                onPressed: () =>
                    showTheirEyes(context, person: user, rights: _draft.now),
                icon: const Icon(Icons.visibility_rounded, size: 20),
                label: const Text('See what they see'),
              ),
            ),
          ],
          if (_rights.isFull) ...[
            const SizedBox(height: 10),
            Text(
              isOwner
                  ? 'The shop is theirs. Nobody can change that.'
                  : 'They are a second owner: everything you can do, they can '
                        'do. No room can be closed for them. For less, give '
                        'them another job.',
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: AppTheme.textSec(context),
              ),
            ),
          ],
        ];
        final about = [
          if (!isOwner && !isMe) ...[
            _rows(context, used),
            const SizedBox(height: 10),
          ],
          _signIn(context),
        ];
        final switches = [
          if (canChange) ...[
            const SizedBox(height: 14),
            EverySwitch(
              draft: _draft,
              used: used,
              usual: _rights.job?.permissions,
            ),
          ],
        ];
        return PopScope(
          canPop: !changed,
          onPopInvokedWithResult: (popped, _) async {
            if (popped) return;
            final leave = await confirmDiscardChanges(
              context,
              hasChanges: changed,
            );
            if (leave && context.mounted) Navigator.of(context).pop();
          },
          child: AppScreenScaffold(
            icon: Icons.person_rounded,
            title: _name,
            subtitle: _jobName,
            constrainWidth: false,
            maxWidth: FormSides.widest,
            bottomNavigationBar: wide || !changed
                ? null
                : BottomActionBar(
                    maxWidth: Responsive.formMaxWidth(context),
                    minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Row(
                      children: [
                        TextButton(
                          onPressed: _saving ? null : _draft.undo,
                          child: const Text('As before'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: save),
                      ],
                    ),
                  ),
            body: FormSides(
              sideWidth: 340,
              main: [...rooms, ...switches],
              side: [
                ...about,
                if (canChange) ...[
                  const SizedBox(height: 16),
                  save,
                  if (changed)
                    TextButton(
                      onPressed: _saving ? null : _draft.undo,
                      child: const Text('As before'),
                    ),
                ],
              ],
              narrow: [
                ...rooms,
                const SizedBox(height: 18),
                ...about,
                ...switches,
              ],
            ),
          ),
        );
      },
    );
  }

  /// How they come in, and since when.
  Widget _signIn(BuildContext context) => Text(
    [
      if (_person.signsInWith.isNotEmpty)
        'Signs in with ${_person.signsInWith}',
      if (_person.since case final since?)
        'here since ${AppDates.day.format(since)}',
    ].join(', '),
    style: TextStyle(
      fontSize: 13,
      height: 1.45,
      color: AppTheme.textSec(context),
    ),
  );

  Widget _rows(BuildContext context, bool Function(String right) used) {
    return RowPanel(
      children: [
        AppListRow(
          icon: Icons.badge_rounded,
          accent: AppTheme.primaryColor,
          title: _jobName,
          subtitle: _rights.special.isEmpty
              ? 'Give them another job'
              : specialInWords(_rights, used: used, atMost: 3),
          onTap: _draft.isChanged
              ? () => showInfoSnackBar(context, 'Save or go back first.')
              : () => showJobSheet(context, person: _person, rights: _rights),
        ),
        if (_person.hasKey)
          AppListRow(
            icon: Icons.vpn_key_rounded,
            accent: AppTheme.warningColor,
            title: 'Their key',
            subtitle: 'The six digits, the link, new digits',
            onTap: _showKey,
          ),
        AppListRow(
          icon: Icons.logout_rounded,
          accent: AppTheme.dangerColor,
          title: _person.hasKey ? 'Take the key back' : 'Remove from the shop',
          subtitle: 'They are out at once',
          onTap: () async {
            // This page goes as soon as they are out, before the sheet closes.
            final pages = Navigator.of(context);
            final gone = await showRemoveSheet(pages.context, _person);
            if (gone && pages.mounted) await pages.maybePop();
          },
        ),
      ],
    );
  }
}
