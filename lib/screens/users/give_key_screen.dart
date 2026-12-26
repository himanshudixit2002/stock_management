import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../guide/guide_parts.dart';
import '../../providers/auth_provider.dart';
import '../../services/key_service.dart';
import '../../utils/dialogs.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/permission_gate.dart';
import 'email_way_sheet.dart';
import 'job_card.dart';
import 'key_panel.dart';
import 'own_password_sheet.dart';

/// Takes somebody into the shop: who it is, and what they will do. The second
/// tap makes the key, and the page becomes the place where it is handed over.
class GiveKeyScreen extends StatefulWidget {
  const GiveKeyScreen({super.key});

  @override
  State<GiveKeyScreen> createState() => _GiveKeyScreenState();
}

class _GiveKeyScreenState extends State<GiveKeyScreen> {
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  final _page = ScrollController();
  bool _nameMissing = false;
  JobChoice? _making;
  JobChoice? _job;
  HelperKey? _key;

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    _page.dispose();
    super.dispose();
  }

  Future<void> _give(JobChoice job) async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameMissing = true);
      // The picture may have been far down the page.
      if (_page.hasClients) _page.jumpTo(0);
      _nameFocus.requestFocus();
      return;
    }
    // The second half of a double tap can come when the key is made already.
    if (_making != null || _key != null) return;
    String? password;
    if (job.opensCupboard) {
      password = await askOwnPassword(
        context,
        why: 'This key opens your cupboard: buying prices, profit and reports.',
      );
      if (password == null || !mounted) return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _making = job);
    final auth = context.read<AuthProvider>();
    final key = await auth.giveKey(
      name: name,
      roleId: job.roleId,
      roleName: job.name,
      newRole: job.newRole,
      ownPassword: password,
    );
    if (!mounted) return;
    setState(() {
      _making = null;
      _key = key;
      _job = key == null ? null : job;
    });
    if (key == null) {
      showErrorSnackBar(context, auth.errorMessage ?? 'The key was not made.');
      auth.clearError();
    } else if (_page.hasClients && !FormSides.fitsIn(context)) {
      // The key takes the place of the pictures.
      _page.jumpTo(0);
    }
  }

  void _another() => setState(() {
    _key = _job = null;
    _name.clear();
    _nameFocus.requestFocus();
  });

  Future<void> _byEmail({bool secondOwner = false}) async {
    final added = await showEmailWay(
      context,
      name: _name.text.trim(),
      secondOwner: secondOwner,
    );
    if (added && mounted) Navigator.maybePop(context);
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageUsers,
      featureName: 'People',
      child: Builder(
        builder: (context) {
          final wide = FormSides.fitsIn(context);
          final key = _key;
          final panel = KeyPanel(
            // A new key is cut before one's eyes, also after another one.
            key: ValueKey(key?.uid),
            name: key?.name ?? _name.text,
            line: _job?.name ?? '',
            held: key,
            fresh: true,
            onChanged: (changed) => setState(() => _key = changed),
          );
          final after = key == null
              ? const <Widget>[]
              : [
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: _another,
                    child: const Text('Give another key'),
                  ),
                ];
          return AppScreenScaffold(
            icon: Icons.vpn_key_rounded,
            title: key == null || wide ? 'Give a key' : '${key.name}’s key',
            constrainWidth: false,
            maxWidth: FormSides.widest,
            body: FormSides(
              controller: _page,
              sideWidth: 400,
              main: _questions(context),
              side: [panel, ...after],
              narrow: key == null ? _questions(context) : [panel, ...after],
            ),
          );
        },
      ),
    );
  }

  Widget _question(BuildContext context, String words) => Semantics(
    container: true,
    header: true,
    child: Text(
      words,
      style: AppTheme.display(20, color: AppTheme.textPri(context)),
    ),
  );

  List<Widget> _questions(BuildContext context) {
    final isOwner = context.watch<AuthProvider>().currentUser?.isAdmin ?? false;
    final done = _key != null;
    return [
      _question(context, 'Who is it?'),
      const SizedBox(height: 10),
      TextField(
        controller: _name,
        focusNode: _nameFocus,
        autofocus: true,
        enabled: !done,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onChanged: (_) => setState(() => _nameMissing = false),
        decoration: InputDecoration(
          labelText: 'Name',
          hintText: 'As you call them: Sunita',
          errorText: _nameMissing ? 'Write the name first' : null,
        ),
      ),
      const SizedBox(height: 22),
      _question(context, 'What will they do?'),
      const SizedBox(height: 4),
      Text(
        'Tap a picture and the key is made. You can change it any time.',
        style: TextStyle(
          fontSize: 14,
          height: 1.4,
          color: AppTheme.textSec(context),
        ),
      ),
      const SizedBox(height: 12),
      JobGrid(
        key: GuidePart.jobs,
        children: [
          for (final job in JobChoice.toGive(context))
            JobCard(
              job: job,
              busy: _making?.roleId == job.roleId,
              chosen: _job?.roleId == job.roleId,
              onTap: done || _making != null ? null : () => _give(job),
            ),
          if (isOwner)
            JobCard(
              job: JobChoice.secondOwner,
              onTap: done || _making != null
                  ? null
                  : () => _byEmail(secondOwner: true),
            ),
        ],
      ),
      const SizedBox(height: 6),
      Align(
        child: TextButton(
          onPressed: done || _making != null ? null : _byEmail,
          child: const Text('They have an email or an account here'),
        ),
      ),
    ];
  }
}
