import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/shop_rooms.dart';
import '../../config/theme.dart';
import '../../models/role_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/role_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/permission_gate.dart';
import 'job_card.dart';
import 'own_password_sheet.dart';
import 'rights_draft.dart';
import 'rooms_editor.dart';

/// One job: the rooms it opens for everybody who has it. Without [role] it is a
/// new one.
class JobScreen extends StatefulWidget {
  const JobScreen({super.key, this.role});

  final RoleModel? role;

  @override
  State<JobScreen> createState() => _JobScreenState();
}

class _JobScreenState extends State<JobScreen> {
  late final _name = TextEditingController(text: _shownName);
  late final _draft = RightsDraft(
    widget.role?.permissions ?? AppPermissions.allFalse(),
  );
  late Future<List<String>?> _people = _whoHasIt();
  bool _nameMissing = false;
  bool _saving = false;

  /// Owner and second owner: no switch counts for them.
  bool get _isFull => widget.role?.isFull ?? false;

  String get _shownName => switch (widget.role) {
    null => '',
    final role => ShopRooms.nameOf(role.id, role.name),
  };

  /// It lies in the shop already. A job of `ShopRooms` that nobody was given yet
  /// does not.
  bool get _exists =>
      widget.role != null &&
      context.read<RoleProvider>().getRoleById(widget.role!.id) != null;

  bool get _isChanged =>
      _draft.isChanged || _name.text.trim() != _shownName.trim();

  Future<List<String>?> _whoHasIt() async => widget.role == null
      ? const []
      : context.read<AuthProvider>().peopleWith(widget.role!.id);

  @override
  void dispose() {
    _name.dispose();
    _draft.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _nameMissing = true);
    if (_saving) return;
    final auth = context.read<AuthProvider>();
    final provider = context.read<RoleProvider>();
    final people = await _people ?? const [];
    if (!mounted) return;
    String? password;
    if (_draft.opensCupboard && people.isNotEmpty) {
      password = await askOwnPassword(
        context,
        why:
            'You open your cupboard for ${_names(people)}: buying prices, '
            'profit and reports.',
        button: 'Open it',
      );
      if (password == null || !mounted) return;
    }
    setState(() => _saving = true);
    final role = widget.role;
    final now = DateTime.now();
    final bool saved;
    if (role != null && _exists) {
      saved = await auth.changeRole(
        roleId: role.id,
        name: _shownName,
        newName: name == _shownName ? null : name,
        changes: _draft.changes,
        ownPassword: password,
      );
    } else {
      saved = await provider.addRole(
        RoleModel(
          id: role?.id ?? '',
          name: name,
          description: role?.description ?? '',
          permissions: _draft.now,
          companyId: auth.currentUser?.companyId ?? '',
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    if (!mounted) return;
    if (!saved) {
      setState(() => _saving = false);
      showErrorSnackBar(
        context,
        auth.errorMessage ?? provider.errorMessage ?? 'Try again.',
      );
      auth.clearError();
      return;
    }
    showSuccessSnackBar(
      context,
      people.isEmpty ? '"$name" is saved' : 'Saved for ${_names(people)}',
    );
    Navigator.pop(context);
  }

  Future<void> _copy() async {
    final source = widget.role!;
    final provider = context.read<RoleProvider>();
    final made = await provider.duplicateRole(
      source.copyWith(name: _shownName),
      'Like $_shownName',
    );
    if (!mounted) return;
    if (made == null) {
      showErrorSnackBar(context, provider.errorMessage ?? 'Try again.');
      return;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        settings: ModalRoute.of(context)?.settings,
        builder: (_) => JobScreen(role: made),
      ),
    );
  }

  /// A job somebody has is not deleted without a new one for them: they were
  /// left with an empty app.
  Future<void> _delete() async {
    final auth = context.read<AuthProvider>();
    final role = widget.role!;
    final people = await auth.peopleWith(role.id);
    if (!mounted) return;
    if (people == null) {
      showErrorSnackBar(context, auth.errorMessage ?? 'Try again.');
      return;
    }
    final moveTo = await showDialog<String>(
      context: context,
      builder: (_) => _DeleteJobDialog(
        name: _shownName,
        people: people,
        others: [
          for (final other in JobChoice.of(
            context.read<RoleProvider>().roles,
            role.companyId,
          ))
            // Only one the shop has. A second owner is not made by an accident.
            if (other.roleId != role.id && other.newRole == null) other,
        ],
      ),
    );
    if (moveTo == null || !mounted) return;
    final deleted = await auth.deleteRole(
      roleId: role.id,
      name: _shownName,
      moveTo: moveTo,
    );
    if (!mounted) return;
    if (deleted) {
      showSuccessSnackBar(context, '"$_shownName" is gone');
      Navigator.pop(context);
    } else {
      showErrorSnackBar(context, auth.errorMessage ?? 'Try again.');
      auth.clearError();
    }
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.manageRoles,
    featureName: 'the jobs',
    child: ListenableBuilder(
      listenable: Listenable.merge([_draft, _name]),
      builder: (context, _) => _page(context),
    ),
  );

  Widget _page(BuildContext context) {
    final vis = FeatureVisibility.watch(context);
    bool used(String right) => ShopRooms.isUsed(right, vis.allows);
    final wide = FormSides.fitsIn(context);
    final role = widget.role;
    final save = ShimmerButton(
      label: _saving
          ? 'Saving…'
          : role == null
          ? 'Make this job'
          : 'Save',
      onPressed: _saving || !_isChanged ? null : _save,
    );
    final name = _isFull
        ? null
        : TextField(
            controller: _name,
            autofocus: role == null && wide,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) {
              if (_nameMissing) setState(() => _nameMissing = false);
            },
            decoration: InputDecoration(
              labelText: 'What is it called?',
              hintText: 'Cashier',
              errorText: _nameMissing ? 'Give it a name first' : null,
            ),
          );
    final rooms = [
      if (_isFull) ...[
        Text(
          role!.id == RoleModel.ownerRoleId
              ? 'The owner can do everything in the shop. Nobody can change '
                    'that.'
              : 'A second owner can do everything you can, and no room can be '
                    'closed for them. For somebody who should do less, choose '
                    'another job.',
          style: TextStyle(
            fontSize: 14.5,
            height: 1.5,
            color: AppTheme.textPri(context),
          ),
        ),
        const SizedBox(height: 14),
      ],
      RoomsView(draft: _draft, used: used, canChange: !_isFull),
    ];
    final switches = [
      if (!_isFull) ...[
        const SizedBox(height: 14),
        EverySwitch(draft: _draft, used: used),
      ],
    ];
    final who = _who(context);
    final canDelete = role != null && !role.isSystem && _exists;
    return PopScope(
      canPop: !_isChanged || _saving,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        final leave = await confirmDiscardChanges(context, hasChanges: true);
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: AppScreenScaffold(
        icon: Icons.badge_rounded,
        title: role == null ? 'New job' : _shownName,
        subtitle: _isFull ? 'This one cannot be changed' : null,
        constrainWidth: false,
        maxWidth: FormSides.widest,
        actions: [
          if (role != null && !_isFull && (_exists || canDelete))
            PopupMenuButton<VoidCallback>(
              tooltip: 'More',
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _copy,
                  child: const Text('Make one like it'),
                ),
                if (canDelete)
                  PopupMenuItem(
                    value: _delete,
                    child: Text(
                      'Delete',
                      style: TextStyle(color: AppTheme.danger(context)),
                    ),
                  ),
              ],
            ),
        ],
        bottomNavigationBar: wide || _isFull || !_isChanged
            ? null
            : BottomActionBar(
                maxWidth: Responsive.formMaxWidth(context),
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: save,
              ),
        body: FormSides(
          sideWidth: 320,
          main: [...rooms, ...switches],
          side: [
            ?name,
            if (name != null) const SizedBox(height: 14),
            who,
            if (!_isFull) ...[const SizedBox(height: 14), save],
          ],
          narrow: [
            if (name != null) ...[name, const SizedBox(height: 16)],
            ...rooms,
            const SizedBox(height: 14),
            who,
            ...switches,
          ],
        ),
      ),
    );
  }

  /// Whoever is touched by a change here.
  Widget _who(BuildContext context) => FutureBuilder<List<String>?>(
    future: _people,
    builder: (context, snapshot) {
      final people = snapshot.data;
      if (widget.role == null ||
          _isFull ||
          snapshot.connectionState != ConnectionState.done) {
        return const SizedBox.shrink();
      }
      if (people == null) {
        return TextButton(
          onPressed: () => setState(() => _people = _whoHasIt()),
          child: const Text('Who has this job? Load again'),
        );
      }
      if (people.isEmpty) {
        return Text(
          'Nobody has this job now.',
          style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'It counts for ${people.length == 1 ? 'one person' : 'all ${people.length}'}',
            style: AppTheme.display(17, color: AppTheme.textPri(context)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 8,
            children: [
              for (final name in people)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LetterBlock(name, size: 28),
                    const SizedBox(width: 7),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(
                        name.isEmpty ? 'No name' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      );
    },
  );
}

/// "Meena, Imran and 2 more".
String _names(List<String> people) {
  final all = [for (final name in people) name.isEmpty ? 'somebody' : name];
  if (all.length == 1) return all.single;
  if (all.length <= 3) {
    return '${all.sublist(0, all.length - 1).join(', ')} and ${all.last}';
  }
  return '${all.take(3).join(', ')} and ${all.length - 3} more';
}

/// Asks what the people with a job should do from now on. Answers with the id of
/// that job.
class _DeleteJobDialog extends StatefulWidget {
  const _DeleteJobDialog({
    required this.name,
    required this.people,
    required this.others,
  });

  final String name;
  final List<String> people;
  final List<JobChoice> others;

  @override
  State<_DeleteJobDialog> createState() => _DeleteJobDialogState();
}

class _DeleteJobDialogState extends State<_DeleteJobDialog> {
  /// Nobody has it: then there is no question.
  late String? _moveTo = widget.people.isEmpty ? RoleModel.staffRoleId : null;

  @override
  Widget build(BuildContext context) {
    final people = widget.people;
    return AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 440),
      title: Text('Delete "${widget.name}"?'),
      content: people.isEmpty
          ? const Text('Nobody has this job.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${_names(people)} ${people.length == 1 ? 'has' : 'have'} '
                  'it. What will they do from now on?',
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'New job'),
                  items: [
                    for (final other in widget.others)
                      DropdownMenuItem(
                        value: other.roleId,
                        child: Text(
                          other.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) => setState(() => _moveTo = id),
                ),
              ],
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _moveTo == null
              ? null
              : () => Navigator.pop(context, _moveTo),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(88, 44),
            backgroundColor: AppTheme.danger(context),
          ),
          child: const Text('Delete'),
        ),
      ],
    );
  }
}
