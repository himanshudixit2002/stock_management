import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/role_model.dart';
import '../../providers/auth_provider.dart';
import '../../utils/responsive.dart';
import '../../utils/validators.dart';
import '../../widgets/animations.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/show_sheet.dart';
import '../../widgets/success_overlay.dart';
import '../auth/widgets/auth_frame.dart';
import '../company/invite_code_dialog.dart';
import '../customers/form_check.dart';
import 'job_card.dart';
import 'own_password_sheet.dart';

/// Takes somebody in who signs in with an email: a second owner, an accountant,
/// or somebody who has an account from another shop. True when they are in.
Future<bool> showEmailWay(
  BuildContext context, {
  String name = '',
  bool secondOwner = false,
}) async =>
    await showSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: Colors.transparent,
      builder: (_) => _EmailWay(name: name, secondOwner: secondOwner),
    ) ??
    false;

class _EmailWay extends StatefulWidget {
  const _EmailWay({required this.name, required this.secondOwner});

  final String name;
  final bool secondOwner;

  @override
  State<_EmailWay> createState() => _EmailWayState();
}

class _EmailWayState extends State<_EmailWay> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _own = TextEditingController();
  late String _roleId = widget.secondOwner
      ? RoleModel.adminRoleId
      : RoleModel.staffRoleId;

  /// They come in with the account they have.
  bool _hasAccount = false;
  bool _shown = false;
  String? _error;

  @override
  void dispose() {
    for (final one in [_name, _email, _password, _own]) {
      one.dispose();
    }
    super.dispose();
  }

  JobChoice? _job(List<JobChoice> jobs) =>
      jobs.where((job) => job.roleId == _roleId).firstOrNull;

  Future<void> _add(List<JobChoice> jobs) async {
    if (!checkForm(_form)) return;
    setState(() => _error = null);
    final auth = context.read<AuthProvider>();
    final hiring = await auth.addStaffUser(
      name: _name.text.trim(),
      email: _email.text.trim(),
      password: _password.text,
      adminPassword: _own.text,
      roleId: _roleId,
      newRole: _job(jobs)?.newRole,
    );
    if (!mounted) return;
    if (hiring != Hiring.done) {
      setState(() {
        _error = auth.errorMessage ?? 'Could not add them. Try again.';
        // Said about the owner's helper, not to the owner.
        _hasAccount = _hasAccount || hiring == Hiring.hasAccount;
      });
      auth.clearError();
      return;
    }
    final name = _name.text.trim();
    showSuccessOverlay(
      context,
      message: '$name can sign in now with this email and password',
      popAfter: false,
    );
    Navigator.pop(context, true);
  }

  Future<void> _invite(List<JobChoice> jobs) async {
    final job = _job(jobs);
    final page = Navigator.of(context);
    String? password;
    if (job?.opensCupboard ?? false) {
      password = await askOwnPassword(
        context,
        why:
            'This invite opens your cupboard: buying prices, profit and '
            'reports.',
        button: 'Make the invite',
      );
      if (password == null || !mounted) return;
    }
    await showInviteCode(
      context,
      // Nobody can come in as a second owner by a code.
      roleId: job?.roleId ?? RoleModel.staffRoleId,
      roleName: job?.name ?? '',
      newRole: job?.newRole,
      ownPassword: password,
    );
    if (mounted) page.pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final jobs = JobChoice.toGive(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SlideUpSheet(
        title: widget.secondOwner ? 'A second owner' : 'With an email',
        subtitle: widget.secondOwner
            ? 'They can do everything you can, also choose what others may do.'
            : 'For somebody who has an email of their own.',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('New sign-in')),
                    ButtonSegment(value: true, label: Text('Has an account')),
                  ],
                  selected: {_hasAccount},
                  onSelectionChanged: (chosen) => setState(() {
                    _hasAccount = chosen.single;
                    _error = null;
                  }),
                ),
                const SizedBox(height: 16),
                AuthError(_error),
                if (_hasAccount) ...[
                  // What was wrong says it already.
                  if (_error == null || widget.secondOwner) ...[
                    Text(
                      widget.secondOwner
                          ? 'Send them an invite. They come in with the account '
                                'they have. Then open their page under People '
                                'and make them a second owner.'
                          : 'Send them an invite. They come in with the account '
                                'they have, and you hear it when they are in.',
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.45,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (!widget.secondOwner) _jobField(jobs),
                  ShimmerButton(
                    label: 'Make an invite',
                    onPressed: () => _invite(jobs),
                  ),
                ] else ...[
                  CustomTextField(
                    controller: _name,
                    label: 'Name',
                    textInputAction: TextInputAction.next,
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'Write the name' : null,
                  ),
                  CustomTextField(
                    controller: _email,
                    label: 'Their email',
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    validator: validateEmail,
                  ),
                  CustomTextField(
                    controller: _password,
                    label: 'A password for them',
                    helperText: 'Write it down. It is not shown again.',
                    obscureText: !_shown,
                    textInputAction: TextInputAction.next,
                    suffix: PasswordEye(
                      shown: _shown,
                      onPressed: () => setState(() => _shown = !_shown),
                    ),
                    validator: (v) => (v ?? '').length < 6
                        ? 'At least 6 letters or numbers'
                        : null,
                  ),
                  if (!widget.secondOwner) _jobField(jobs),
                  CustomTextField(
                    controller: _own,
                    label: 'Your own password',
                    helperText: 'So that we know it is you',
                    obscureText: true,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _add(jobs),
                    validator: (v) =>
                        (v ?? '').isEmpty ? 'Type your password' : null,
                  ),
                  ShimmerButton(
                    label: auth.isLoading ? 'Saving…' : 'Let them in',
                    onPressed: auth.isLoading ? null : () => _add(jobs),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _jobField(List<JobChoice> jobs) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: DropdownButtonFormField<String>(
      icon: const Icon(Icons.expand_more_rounded),
      initialValue: _roleId,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'What will they do?'),
      items: [
        for (final job in jobs)
          DropdownMenuItem(
            value: job.roleId,
            child: Text(job.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (id) => setState(() => _roleId = id ?? _roleId),
    ),
  );
}
