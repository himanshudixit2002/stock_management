import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/shop_rooms.dart';
import '../../models/person_rights.dart';
import '../../models/role_model.dart';
import '../../providers/auth_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/show_sheet.dart';
import 'job_card.dart';
import 'own_password_sheet.dart';
import 'roster.dart';

/// Another job for somebody: the pictures again. One tap gives it, and it can be
/// taken back.
Future<void> showJobSheet(
  BuildContext context, {
  required Person person,
  required PersonRights rights,
}) => showSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: Responsive.sheetConstraints(context),
  backgroundColor: Colors.transparent,
  builder: (_) => _JobSheet(page: context, person: person, rights: rights),
);

class _JobSheet extends StatefulWidget {
  const _JobSheet({
    required this.page,
    required this.person,
    required this.rights,
  });

  /// The page under it, for what is said after it has closed.
  final BuildContext page;
  final Person person;
  final PersonRights rights;

  @override
  State<_JobSheet> createState() => _JobSheetState();
}

class _JobSheetState extends State<_JobSheet> {
  bool _keep = false;
  String? _busy;

  Future<void> _give(JobChoice job) async {
    if (_busy != null) return;
    final person = widget.person;
    final before = widget.rights;
    String? password;
    if (job.opensCupboard && !(before.now[AppPermissions.viewCosts] ?? false)) {
      password = await askOwnPassword(
        context,
        why: 'This job opens your cupboard: buying prices, profit and reports.',
        button: 'Give the job',
      );
      if (password == null || !mounted) return;
    }
    setState(() => _busy = job.roleId);
    final auth = context.read<AuthProvider>();
    final given = await auth.giveJob(
      uid: person.uid,
      name: person.name,
      roleId: job.roleId,
      roleName: job.name,
      newRole: job.newRole,
      special: _keep ? before.special : const {},
      ownPassword: password,
    );
    if (!mounted) return;
    if (!given) {
      setState(() => _busy = null);
      showErrorSnackBar(context, auth.errorMessage ?? 'Try again.');
      auth.clearError();
      return;
    }
    Navigator.pop(context);
    final page = widget.page;
    if (!page.mounted) return;
    final old = before.job;
    if (old == null) {
      showSuccessSnackBar(page, '${person.name}: ${job.name}');
      return;
    }
    showUndoSnackBar(page, '${person.name}: ${job.name}', () async {
      final back = await auth.giveJob(
        uid: person.uid,
        name: person.name,
        roleId: old.id,
        roleName: old.name,
        special: before.special,
      );
      if (!page.mounted) return;
      if (back) {
        showSuccessSnackBar(page, 'As it was before');
      } else {
        showErrorSnackBar(page, auth.errorMessage ?? 'Try again.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = context.watch<AuthProvider>().currentUser?.isAdmin ?? false;
    final special = widget.rights.special;
    final now = widget.rights.job?.id;
    return SlideUpSheet(
      title: 'What will ${widget.person.name} do?',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // It used to stay without a word: "Ravi is now Viewer", and Ravi
            // could still correct the stock.
            if (special.isNotEmpty) ...[
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _keep,
                  onChanged: _busy != null
                      ? null
                      : (keep) => setState(() => _keep = keep),
                  title: const Text('Keep what is special for them'),
                  subtitle: Text(
                    specialInWords(
                      widget.rights,
                      used: (right) => ShopRooms.isUsed(
                        right,
                        FeatureVisibility.watch(context).allows,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            JobGrid(
              children: [
                for (final job in JobChoice.toGive(context))
                  JobCard(
                    job: job,
                    chosen: job.roleId == now && special.isEmpty,
                    busy: _busy == job.roleId,
                    onTap: _busy != null ? null : () => _give(job),
                  ),
                // Six digits are not enough for somebody who can do everything.
                if (isOwner && !widget.person.hasKey)
                  JobCard(
                    job: JobChoice.secondOwner,
                    chosen: widget.rights.isFull,
                    busy: _busy == RoleModel.adminRoleId,
                    onTap: _busy != null
                        ? null
                        : () => _give(JobChoice.secondOwner),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What is different for somebody, against their job: "Also: Godown." when it is
/// a room, "Can: Correct stock." when it is only a thing or two, of which no more
/// than [atMost] are named.
String specialInWords(
  PersonRights rights, {
  required bool Function(String right) used,
  int atMost = 100,
}) {
  final usual = rights.job?.permissions ?? const <String, bool>{};
  List<String> rooms(bool Function(RoomLight usually, RoomLight now) which) => [
    for (final room in ShopRooms.of(used))
      if (which(
        ShopRooms.lightOf(room, usual, used: used),
        ShopRooms.lightOf(room, rights.now, used: used),
      ))
        room.name,
  ];
  final more = rooms((usually, now) => now == RoomLight.on && now != usually);
  final less = rooms((usually, now) => now == RoomLight.off && now != usually);
  if (more.isNotEmpty || less.isNotEmpty) {
    return [
      if (more.isNotEmpty) 'Also: ${more.join(', ')}.',
      if (less.isNotEmpty) 'Not: ${less.join(', ')}.',
    ].join(' ');
  }
  String names(bool on) {
    final all = [
      for (final e in rights.special.entries)
        if (e.value == on && !AppPermissions.asksNothing.contains(e.key))
          AppPermissions.labelFor(e.key),
    ];
    final more = all.length > atMost ? ' and ${all.length - atMost} more' : '';
    return '${all.take(atMost).join(', ')}$more';
  }

  final can = names(true), cannot = names(false);
  return [
    if (can.isNotEmpty) 'Can: $can.',
    if (cannot.isNotEmpty) 'Cannot: $cannot.',
  ].join(' ');
}
