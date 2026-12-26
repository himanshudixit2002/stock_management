import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/platform_person_model.dart';
import '../../../models/role_model.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../services/platform_api.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/person_key.dart';
import '../company/company_actions.dart' show AskWhy;
import '../company/company_forms.dart' show HandOver, handOver;
import '../console_data.dart';
import '../console_parts.dart';
import '../console_scope.dart';
import '../console_widgets.dart';

// What can be done to a person, wherever it is done from.

/// What cannot be done to somebody, and why. The server says no to it anyway,
/// and a button that only leads to that no is worse than none.
class PersonLimits {
  PersonLimits(ConsoleData data, this.person)
    : _isMe = person.uid == data.admin.uid,
      _ownsPlatform = data.people.ownsPlatform(person.uid),
      _runsPlatform = data.people.levelOf(person.uid) != null,
      _owned = data.ownedBy(person.uid),
      _noAccount = data.people.hasNoAccount(person);

  final PlatformPerson person;
  final bool _isMe;
  final bool _ownsPlatform;
  final bool _runsPlatform;
  final List<CompanyModel> _owned;
  final bool _noAccount;

  bool get _isAbove => _ownsPlatform || _runsPlatform;

  bool get mayBlock => !_isMe && !_isAbove;
  bool get mayDelete => mayBlock && _owned.isEmpty;
  bool get mayGetPassword => !_noAccount && (_isMe || !_isAbove);

  /// The server knows whom the platform belongs to by their email, so that stays
  /// for them too.
  bool get mayGetEmail =>
      !_noAccount &&
      person.keyNumber == null &&
      !_ownsPlatform &&
      (_isMe || !_runsPlatform);

  /// An owner signs in with an email, and can be reached.
  bool get mayOwn => !_noAccount && !person.blocked && person.keyNumber == null;

  /// Why something is missing. Null when nothing is.
  String? get why => _isMe
      ? 'This is you. Nobody can block or delete themselves.'
      : _ownsPlatform
      ? 'The platform belongs to them. Nobody else can block or delete them, or '
            'give them a new password.'
      : _runsPlatform
      ? 'They run the platform with you, so they choose their own password. To '
            'block or delete them, take that away first, under Settings.'
      : _owned.isNotEmpty
      ? 'They own ${[for (final c in _owned) c.displayName].join(', ')}. To '
            'delete them, give it to somebody else first.'
      : null;
}

/// Asks the server, says how it went, and looks at the accounts again.
Future<bool> _do(
  BuildContext context,
  Future<void> Function(PlatformApi api) work, {
  required String done,
  String working = 'One moment',
}) async {
  final accounts = context.console.accounts;
  final ok = await act(
    context,
    (admin) => admin.ask(work),
    done: done,
    working: working,
  );
  if (ok) unawaited(accounts.again());
  return ok;
}

/// Makes an account for somebody, in [into] or in no company, and then says how
/// they get in.
Future<void> showNewPerson(BuildContext context, {CompanyModel? into}) async {
  final nav = context.consoleNav;
  final made = await showConsoleForm<_Made>(context, _PersonForm(into: into));
  if (made == null) return;
  await handOver(
    nav,
    made.account,
    title: '${made.name} can sign in',
    who: made.name,
    phone: made.phone,
    message: 'Your account is ready. Choose your password here: ',
  );
  if (into == null) nav.openPerson(made.account.uid);
}

Future<void> editPerson(BuildContext context, PlatformPerson person) async {
  final accounts = context.console.accounts;
  final saved = await showConsoleForm<bool>(
    context,
    _PersonForm(person: person),
  );
  if (saved != true) return;
  unawaited(accounts.again());
  if (context.mounted) showSuccessSnackBar(context, 'Saved');
}

/// Shuts somebody out at once, of everything.
Future<void> blockPerson(BuildContext context, PlatformPerson person) async {
  final why = await showConsoleForm<String>(
    context,
    AskWhy(
      title: 'Block ${person.name}?',
      message:
          'They are signed out on every device now and cannot sign in again. '
          'Nothing of theirs is deleted. You can let them in again. If the app '
          'is open, it says why. Later it only says that the account was '
          'stopped.',
      label: 'Why. Their shop can read this too.',
      yes: 'Block',
      takesAway: true,
    ),
  );
  if (why == null || !context.mounted) return;
  await _do(
    context,
    (api) => api.block(person.uid, blocked: true, note: why),
    done: '${person.name} is blocked',
  );
}

Future<void> unblockPerson(BuildContext context, PlatformPerson person) => _do(
  context,
  (api) => api.block(person.uid, blocked: false),
  done: '${person.name} can sign in again',
);

Future<void> signPersonOut(BuildContext context, PlatformPerson person) async {
  final sure = await showConfirmDialog(
    context,
    title: 'Sign ${person.name} out everywhere?',
    message:
        'Every phone and computer asks for the password again. For somebody '
        'who lost a phone, or shared a password.',
    confirmLabel: 'Sign out',
    icon: Icons.logout_rounded,
    iconColor: AppTheme.warningColor,
  );
  if (!sure || !context.mounted) return;
  await _do(
    context,
    (api) => api.signOut(person.uid),
    done: '${person.name} is signed out everywhere',
  );
}

/// A new way in for somebody who forgot theirs.
Future<void> givePassword(BuildContext context, PlatformPerson person) async {
  final key = person.keyNumber;
  final how = key != null
      ? await showConfirmDialog(
              context,
              title: 'New digits for ${person.name}?',
              message:
                  'The old digits stop working at once, and they are signed '
                  'out. You get six new ones to tell them.',
              confirmLabel: 'Make new digits',
              icon: Icons.key_rounded,
              iconColor: AppTheme.warningColor,
            )
            ? PasswordWay.temporary
            : null
      : await showConsoleForm<PasswordWay>(context, _HowPassword(person));
  if (how == null || !context.mounted) return;
  final admin = context.read<SuperAdminProvider>();
  final nav = context.consoleNav;
  final accounts = context.console.accounts;
  NewPassword? made;
  final ok = await showWorking(
    context,
    'Making it',
    () => admin.ask(
      (api) async => made = await api.newPassword(person.uid, how: how),
    ),
  );
  // The old one is gone already, so the new one has to be seen.
  final here = nav.inside;
  if (here == null || !here.mounted) return;
  if (!ok) {
    showProblem(here, admin);
    return;
  }
  unawaited(accounts.again());
  final got = made!;
  await showConsoleForm<void>(
    here,
    got.link.isNotEmpty
        ? HandOver(
            title: 'A link for ${person.name}',
            text:
                'They open it, choose a new password, and sign in with it. The '
                'old password works until then.',
            secret: got.link,
            phone: person.phone,
            message: 'Choose your new password here: ',
          )
        : HandOver(
            title: got.digits.isNotEmpty
                ? 'New digits for ${person.name}'
                : 'New password for ${person.name}',
            text: got.digits.isNotEmpty
                ? 'They come in with key ${PersonKey.shown(key ?? '')} and '
                      'these digits.'
                : 'They sign in with ${person.email} and this password. Tell '
                      'them to change it in their profile.',
            secret: got.digits.isNotEmpty ? got.digits : got.password,
            toRead: true,
          ),
  );
}

/// Deletes the account and the record. True when they are gone.
Future<bool> deletePerson(BuildContext context, PlatformPerson person) async {
  final sure =
      await showConsoleForm<bool>(context, _DeletePerson(person)) ?? false;
  if (!sure || !context.mounted) return false;
  return _do(
    context,
    (api) => api.deletePerson(person.uid),
    done: '${person.name} is deleted',
    working: 'Deleting',
  );
}

/// [without] are the ones they are in.
Future<void> putIntoCompany(
  BuildContext context,
  PlatformPerson person, {
  required Set<String> without,
}) => showConsoleForm<bool>(context, _PutIn(person: person, without: without));

Future<void> changeJob(
  BuildContext context,
  PlatformPerson person, {
  required String companyId,
  required String companyName,
  required String roleId,
}) => showConsoleForm<bool>(
  context,
  _PutIn(
    person: person,
    companyId: companyId,
    companyName: companyName,
    roleId: roleId,
  ),
);

Future<bool> takeOutOfCompany(
  BuildContext context,
  PlatformPerson person, {
  required String companyId,
  required String companyName,
}) async {
  final key = person.keyNumber != null;
  final sure = await showConfirmDialog(
    context,
    title: 'Take ${person.name} out of $companyName?',
    message: key
        ? 'They came in with a key of this shop. The key stops working, and '
              'their account goes with it. What they did stays in the books.'
        : 'They cannot open it any more. Their account stays, and what they '
              'did stays in the books. The shop gets a new code, because they '
              'know the old one.',
    confirmLabel: 'Take out',
  );
  if (!sure || !context.mounted) return false;
  return _do(
    context,
    (api) => api.takeOut(person.uid, companyId),
    done: '${person.name} is out of $companyName',
  );
}

/// Takes a company off the list on somebody's own record. The company does not
/// know them, so nothing changes there.
Future<void> takeOffList(
  BuildContext context,
  PlatformPerson person, {
  required String companyId,
  required String companyName,
}) => _do(
  context,
  (api) => api.takeOut(person.uid, companyId),
  done: '$companyName is off their list',
);

Future<void> makeOwner(
  BuildContext context,
  PlatformPerson person, {
  required String companyId,
  required String companyName,
}) async {
  final sure = await showConfirmDialog(
    context,
    title: 'Make ${person.name} the owner of $companyName?',
    message:
        'They get every right there. Whoever owns it now stays in it as an '
        'admin.',
    confirmLabel: 'Make owner',
    icon: Icons.key_rounded,
    iconColor: AppTheme.warningColor,
  );
  if (!sure || !context.mounted) return;
  await _do(
    context,
    (api) => api.makeOwner(person.uid, companyId),
    done: '${person.name} owns $companyName now',
  );
}

// -----------------------------------------------------------------------------
// The forms
// -----------------------------------------------------------------------------

class _Made {
  const _Made({required this.account, required this.name, required this.phone});

  final NewAccount account;
  final String name;
  final String phone;
}

/// Somebody new, or the details of [person].
class _PersonForm extends StatefulWidget {
  const _PersonForm({this.person, this.into});

  final PlatformPerson? person;
  final CompanyModel? into;

  @override
  State<_PersonForm> createState() => _PersonFormState();
}

class _PersonFormState extends State<_PersonForm> {
  late final PlatformPerson? _was = widget.person;
  late final _name = TextEditingController(
    text: _was == null || _was.name == _was.signInWords ? '' : _was.name,
  );
  late final _email = TextEditingController(text: _was?.email ?? '');
  late final _phone = TextEditingController(text: _was?.phone ?? '');
  late String _companyId = widget.into?.id ?? '';
  String _roleId = RoleModel.staffRoleId;
  bool _saving = false;
  String? _error;

  /// Whether this email is one that can be changed here. See [PersonLimits].
  late final bool _mayEmail =
      _was == null || PersonLimits(context.console, _was).mayGetEmail;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final email = _email.text.trim();
    final phone = _phone.text.trim();
    if (name.isEmpty || (_mayEmail && !email.contains('@'))) {
      setState(
        () => _error = name.isEmpty ? 'Write a name.' : 'Write an email.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final admin = context.read<SuperAdminProvider>();
    _Made? made;
    final was = _was;
    final ok = await admin.ask((api) async {
      if (was == null) {
        final said = await api.newPerson(
          name: name,
          email: email,
          phone: phone,
          companyId: _companyId,
          roleId: _roleId,
        );
        made = _Made(account: said, name: name, phone: phone);
      } else {
        // Only what is another now: a new email signs them out.
        await api.editPerson(
          was.uid,
          name: name == was.name ? null : name,
          phone: phone == was.phone ? null : phone,
          email: !_mayEmail || email == was.email ? null : email,
        );
      }
    });
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, was == null ? made : true);
    } else {
      setState(() {
        _saving = false;
        _error = whyNot(admin);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNew = _was == null;
    return ConsoleEditor(
      title: isNew
          ? widget.into == null
                ? 'New person'
                : 'New person for ${widget.into!.displayName}'
          : 'Details of ${_was.name}',
      saveLabel: isNew ? 'Make account' : 'Save',
      saving: _saving,
      error: _error,
      onSave: _save,
      changed:
          _companyId != (widget.into?.id ?? '') ||
          _roleId != RoleModel.staffRoleId,
      children: [
        ConsoleField(
          _name,
          label: 'Name',
          enabled: !_saving,
          most: PlatformLengths.name,
          autofocus: true,
        ),
        if (!_mayEmail)
          ConsoleFact(
            _was!.keyNumber == null ? 'Email' : 'Comes in with',
            _was.signInWords,
          )
        else
          ConsoleField(
            _email,
            label: 'Email',
            helper: isNew
                ? 'They sign in with it.'
                : 'They sign in with it. With another one they have to sign in '
                      'again.',
            enabled: !_saving,
            most: PlatformLengths.email,
            keyboard: TextInputType.emailAddress,
          ),
        ConsoleField(
          _phone,
          label: 'Phone',
          enabled: !_saving,
          most: PlatformLengths.phone,
          keyboard: TextInputType.phone,
        ),
        if (isNew && widget.into == null)
          _CompanyField(
            companyId: _companyId,
            enabled: !_saving,
            onChanged: (id) => setState(() {
              _companyId = id;
              _roleId = RoleModel.staffRoleId;
            }),
          ),
        if (isNew && _companyId.isNotEmpty)
          JobField(
            companyId: _companyId,
            roleId: _roleId,
            enabled: !_saving,
            onChanged: (id) => setState(() => _roleId = id),
          ),
      ],
    );
  }
}

/// The company somebody goes into. Empty is none.
class _CompanyField extends StatelessWidget {
  const _CompanyField({
    required this.companyId,
    required this.onChanged,
    this.enabled = true,
    this.without = const {},
    this.optional = true,
  });

  final String companyId;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final Set<String> without;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    final name = context.console.companyName(companyId);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: !enabled
            ? null
            : () async {
                final id = await chooseCompany(context, without: without);
                if (id != null) onChanged(id);
              },
        child: InputDecorator(
          isEmpty: false,
          decoration: InputDecoration(
            labelText: 'Company',
            suffixIcon: optional && companyId.isNotEmpty
                ? IconButton(
                    tooltip: 'No company',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: enabled ? () => onChanged('') : null,
                  )
                : const Icon(Icons.expand_more_rounded),
          ),
          child: Text(
            companyId.isNotEmpty
                ? name
                : optional
                ? 'None for now'
                : 'Choose one',
          ),
        ),
      ),
    );
  }
}

/// Puts somebody into a company with a job, or gives them another job there.
class _PutIn extends StatefulWidget {
  const _PutIn({
    required this.person,
    this.without = const {},
    this.companyId,
    this.companyName = '',
    this.roleId,
  });

  final PlatformPerson person;

  /// The ones that cannot be chosen: they are in them.
  final Set<String> without;

  /// The one they are in already.
  final String? companyId;
  final String companyName;
  final String? roleId;

  @override
  State<_PutIn> createState() => _PutInState();
}

class _PutInState extends State<_PutIn> {
  late String _companyId = widget.companyId ?? '';
  late String _roleId = widget.roleId ?? RoleModel.staffRoleId;
  bool _saving = false;
  String? _error;

  bool get _isIn => widget.companyId != null;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final admin = context.read<SuperAdminProvider>();
    final uid = widget.person.uid;
    final ok = await admin.ask(
      (api) => _isIn
          ? api.giveJob(uid, _companyId, _roleId)
          : api.putIn(uid, _companyId, _roleId),
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(
        context,
        _isIn ? 'Job changed' : '${widget.person.name} is in',
      );
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = whyNot(admin);
      });
    }
  }

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: _isIn
        ? 'Job of ${widget.person.name} in ${widget.companyName}'
        : 'Put ${widget.person.name} into a company',
    saveLabel: _isIn ? 'Save' : 'Put in',
    saving: _saving,
    error: _error,
    changed:
        _companyId != (widget.companyId ?? '') ||
        _roleId != (widget.roleId ?? RoleModel.staffRoleId),
    onSave: _companyId.isEmpty ? null : _save,
    children: [
      if (!_isIn)
        _CompanyField(
          companyId: _companyId,
          optional: false,
          enabled: !_saving,
          without: widget.without,
          onChanged: (id) => setState(() {
            _companyId = id;
            _roleId = RoleModel.staffRoleId;
          }),
        ),
      if (_companyId.isNotEmpty)
        JobField(
          companyId: _companyId,
          roleId: _roleId,
          enabled: !_saving,
          onChanged: (id) => setState(() => _roleId = id),
        ),
      if (_isIn)
        Text(
          'Special rights that were set for this one person are for the job '
          'before. They go.',
          style: consoleQuiet(context),
        ),
    ],
  );
}

/// A link to choose a password, or one that is read out.
class _HowPassword extends StatefulWidget {
  const _HowPassword(this.person);

  final PlatformPerson person;

  @override
  State<_HowPassword> createState() => _HowPasswordState();
}

class _HowPasswordState extends State<_HowPassword> {
  PasswordWay _how = PasswordWay.link;

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: 'New password for ${widget.person.name}',
    saveLabel: 'Go on',
    onSave: () => Navigator.pop(context, _how),
    children: [
      RadioGroup<PasswordWay>(
        groupValue: _how,
        onChanged: (how) => setState(() => _how = how ?? _how),
        child: const Column(
          children: [
            RadioListTile(
              value: PasswordWay.link,
              contentPadding: EdgeInsets.zero,
              title: Text('A link to choose one themselves'),
              subtitle: Text(
                'Send it on WhatsApp or by mail. Nobody else knows the '
                'password.',
              ),
            ),
            RadioListTile(
              value: PasswordWay.temporary,
              contentPadding: EdgeInsets.zero,
              title: Text('A password to read out'),
              subtitle: Text(
                'For somebody on the phone who cannot open a link. The old one '
                'stops working at once, and they are signed out everywhere.',
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// The last question before a person is gone.
class _DeletePerson extends StatefulWidget {
  const _DeletePerson(this.person);

  final PlatformPerson person;

  @override
  State<_DeletePerson> createState() => _DeletePersonState();
}

class _DeletePersonState extends State<_DeletePerson> {
  final _typed = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  bool get _named => _typed.text.trim() == widget.person.name;

  void _yes() {
    if (_named) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: 'Delete ${widget.person.name}?',
    saveLabel: 'Delete',
    takesAway: true,
    onSave: _named ? _yes : null,
    children: [
      Text(
        'Their account and their record go, and they are taken out of every '
        'company. What they did stays in the books of the shops. This cannot '
        'be undone. To shut them out for a while, block them.',
        style: consoleQuiet(context),
      ),
      const SizedBox(height: 16),
      ConsoleField(
        _typed,
        label: 'Write the name to go on',
        hint: widget.person.name,
        autofocus: true,
        onChanged: (_) => setState(() {}),
        onDone: _yes,
      ),
    ],
  );
}
