import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/company_plan_model.dart';
import '../../../models/platform_config_model.dart';
import '../../../providers/platform_news_provider.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../services/platform_api.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/parse_helpers.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/record_card.dart';
import '../company/company_forms.dart' show AfterPlanField, TrialField;
import '../console_data.dart';
import '../console_scope.dart';
import '../console_widgets.dart';

/// What holds for the whole platform.
class PlatformSettingsPage extends StatefulWidget {
  const PlatformSettingsPage({super.key});

  @override
  State<PlatformSettingsPage> createState() => _PlatformSettingsPageState();
}

class _PlatformSettingsPageState extends State<PlatformSettingsPage> {
  late final ConsoleData _data = context.console;

  @override
  void initState() {
    super.initState();
    _data.admins.start();
    _data.records.start();
  }

  Future<bool> _save(
    PlatformConfig before,
    PlatformConfig after,
    String done,
  ) => act(
    context,
    (admin) => admin.change(
      (actor) =>
          admin.service.saveConfig(actor: actor, before: before, after: after),
      'Could not save the settings.',
    ),
    done: done,
  );

  /// Opens [form] and saves what comes out of it.
  Future<void> _change(PlatformConfig now, Widget form) async {
    final after = await showConsoleForm<PlatformConfig>(context, form);
    if (after != null && mounted) await _save(now, after, 'Saved');
  }

  Future<void> _signups(PlatformConfig now, bool open) async {
    if (open) {
      await _save(
        now,
        now.copyWith(signupsOpen: true),
        'New shops can sign up',
      );
      return;
    }
    final note = await showConsoleForm<String>(
      context,
      _Words(
        title: 'Close sign-ups?',
        about:
            'Nobody can open a new shop, also not a second one. Everybody works '
            'as before, and shops can still give keys to helpers. You can open '
            'a company for somebody here.',
        label: 'What new people read',
        hint: 'We take no new shops now. Write to us.',
        text: now.signupsNote,
        yes: 'Close',
      ),
    );
    if (note == null || !mounted) return;
    await _save(
      now,
      now.copyWith(signupsOpen: false, signupsNote: note),
      'Sign-ups are closed',
    );
  }

  Future<void> _pause(PlatformConfig now, bool on) async {
    if (!on) {
      await _save(now, now.copyWith(paused: false), 'The app is open again');
      return;
    }
    final note = await showConsoleForm<String>(
      context,
      _Words(
        title: 'Close the app for everybody?',
        about:
            'Every shop sees a page that says so, at once, and nobody can '
            'work. A bill that is only half written is lost. Super admins '
            'still get in. An Android app older than 1.0.48 does not know the '
            'break and still works.',
        label: 'What they read',
        hint: 'We are working on the app. Back at 6.',
        text: now.pauseNote,
        yes: 'Close for everybody',
        takesAway: true,
      ),
    );
    if (note == null || !mounted) return;
    await _save(
      now,
      now.copyWith(paused: true, pauseNote: note),
      'The app is closed for everybody',
    );
  }

  @override
  Widget build(BuildContext context) {
    final mayChange = context.watch<SuperAdminProvider>().mayChange;
    final config = context.watch<PlatformNewsProvider>().config;
    return ConsoleFrame(
      title: 'Settings',
      subtitle: 'They count for every shop at once',
      body: ListenableBuilder(
        listenable: _data.people,
        builder: (context, _) => ConsolePageList(
          children: [
            ConsolePair(
              first: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  _newShops(context, config, mayChange),
                  _break(context, config, mayChange),
                ],
              ),
              second: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  _support(context, config, mayChange),
                  _versions(context, config, mayChange),
                ],
              ),
            ),
            _Admins(data: _data, mayChange: mayChange),
          ],
        ),
      ),
    );
  }

  Widget _edit(bool may, VoidCallback onPressed) => may
      ? TextButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.edit_rounded, size: 20),
          label: const Text('Change'),
        )
      : const SizedBox(height: 40);

  Widget _newShops(BuildContext context, PlatformConfig now, bool may) =>
      ConsoleCard(
        title: 'New shops',
        trailing: _edit(may, () => _change(now, _StartForm(config: now))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: now.signupsOpen,
              onChanged: may ? (open) => _signups(now, open) : null,
              title: Text(
                now.signupsOpen ? 'Anybody can sign up' : 'Sign-ups are closed',
              ),
              subtitle: Text(
                now.signupsOpen
                    ? 'In the app and on the website.'
                    : now.signupsNote.isEmpty
                    ? 'New people are asked to write to you.'
                    : 'They read: ${now.signupsNote}',
              ),
            ),
            ConsoleFact('They get', PlanCatalog.byId(now.newPlanId).label),
            ConsoleFact(
              'Trial',
              now.trialDays == 0
                  ? 'None'
                  : howMany(now.trialDays, 'day', 'days'),
            ),
            if (now.trialDays > 0)
              ConsoleFact(
                'After that',
                now.afterPlanId.isEmpty
                    ? 'They keep ${PlanCatalog.byId(now.newPlanId).label}'
                    : PlanCatalog.byId(now.afterPlanId).label,
              ),
          ],
        ),
      );

  Widget _break(BuildContext context, PlatformConfig now, bool may) =>
      ConsoleCard(
        title: 'A break for everybody',
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: now.paused,
          onChanged: may ? (on) => _pause(now, on) : null,
          title: Text(now.paused ? 'The app is closed' : 'The app is open'),
          subtitle: Text(
            now.paused
                ? now.pauseNote.isEmpty
                      ? 'Shops read that you are working on it.'
                      : 'They read: ${now.pauseNote}'
                : 'Switch it on for repairs. Nobody can work until you switch '
                      'it off.',
          ),
        ),
      );

  Widget _support(BuildContext context, PlatformConfig now, bool may) =>
      ConsoleCard(
        title: 'How shops reach you',
        trailing: _edit(may, () => _change(now, _SupportForm(config: now))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConsoleFact('Email', now.supportEmail, copyAs: 'Email'),
            ConsoleFact(
              'Phone',
              now.supportPhone.isEmpty ? 'None yet' : now.supportPhone,
              copyAs: now.supportPhone.isEmpty ? null : 'Phone',
            ),
            const SizedBox(height: 6),
            Text(
              'On the Help page, and wherever the app says "Ask support".',
              style: consoleQuiet(context),
            ),
          ],
        ),
      );

  /// How many people use which version, the newest first.
  List<(int build, String words, int people)> _used() {
    final found = <int, (String, int)>{};
    for (final person in _data.people.all) {
      final app = safeMap(person.record?['app']);
      final build = safeInt(app['build']);
      if (build == 0 || safeString(app['on']) != 'android') continue;
      final (version, people) = found[build] ?? ('', 0);
      found[build] = (
        version.isEmpty ? safeString(app['version']) : version,
        people + 1,
      );
    }
    return [
      for (final MapEntry(key: build, value: (version, people))
          in found.entries)
        (build, version, people),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
  }

  Widget _versions(BuildContext context, PlatformConfig now, bool may) {
    final used = _used();
    return ConsoleCard(
      title: 'Oldest Android app',
      trailing: _edit(
        may,
        () => _change(now, _VersionForm(config: now, used: used)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConsoleFact(
            'Works from',
            now.oldestBuild == 0 ? 'Every one' : 'Number ${now.oldestBuild}',
          ),
          const SizedBox(height: 4),
          Text(
            used.isEmpty
                ? 'Older ones are sent to the Play Store. Which ones people '
                      'use shows here from version 1.0.48 on.'
                : 'In use: ${[for (final (build, version, people) in used) '$version, number $build (${howMany(people, 'person', 'people')})'].join('; ')}',
            style: consoleQuiet(context),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Forms
// -----------------------------------------------------------------------------

/// Some words to go with a switch. Null is no.
class _Words extends StatefulWidget {
  const _Words({
    required this.title,
    required this.about,
    required this.label,
    required this.hint,
    required this.text,
    required this.yes,
    this.takesAway = false,
  });

  final String title;
  final String about;
  final String label;
  final String hint;
  final String text;
  final String yes;
  final bool takesAway;

  @override
  State<_Words> createState() => _WordsState();
}

class _WordsState extends State<_Words> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: widget.title,
    saveLabel: widget.yes,
    takesAway: widget.takesAway,
    onSave: () => Navigator.pop(context, _text.text.trim()),
    children: [
      Text(widget.about, style: consoleQuiet(context)),
      const SizedBox(height: 18),
      ConsoleField(
        _text,
        label: widget.label,
        hint: widget.hint,
        lines: 2,
        autofocus: true,
      ),
    ],
  );
}

/// What a shop gets that signs up.
class _StartForm extends StatefulWidget {
  const _StartForm({required this.config});

  final PlatformConfig config;

  @override
  State<_StartForm> createState() => _StartFormState();
}

class _StartFormState extends State<_StartForm> {
  late String _planId = widget.config.newPlanId;
  late String _afterPlanId = widget.config.afterPlanId;
  late final _days = TextEditingController(
    text: widget.config.trialDays == 0 ? '' : '${widget.config.trialDays}',
  );

  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  int get _trial => int.tryParse(_days.text.trim()) ?? 0;

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: 'What a new shop gets',
    saveLabel: 'Save',
    changed:
        _planId != widget.config.newPlanId ||
        _afterPlanId != widget.config.afterPlanId,
    onSave: () => Navigator.pop(
      context,
      widget.config.copyWith(
        newPlanId: _planId,
        trialDays: _trial,
        afterPlanId: _trial > 0 ? _afterPlanId : '',
      ),
    ),
    children: [
      Text(
        'For every shop that signs up from now on. The ones that are there '
        'keep what they have. An Android app older than 1.0.48 only knows '
        '${PlanCatalog.maxTier.label} without a trial: with anything else, its '
        'users have to update before they can sign up.',
        style: consoleQuiet(context),
      ),
      const SizedBox(height: 18),
      DropdownButtonFormField<String>(
        initialValue: PlanCatalog.byId(_planId).id,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Plan'),
        items: [
          for (final plan in PlanCatalog.choicesWith(_planId))
            DropdownMenuItem(value: plan.id, child: Text(plan.label)),
        ],
        onChanged: (id) => setState(() => _planId = id ?? _planId),
      ),
      const SizedBox(height: 14),
      TrialField(_days, onChanged: (_) => setState(() {})),
      if (_trial > 0)
        AfterPlanField(
          planId: _planId,
          afterPlanId: _afterPlanId,
          onChanged: (id) => setState(() => _afterPlanId = id),
        ),
    ],
  );
}

class _SupportForm extends StatefulWidget {
  const _SupportForm({required this.config});

  final PlatformConfig config;

  @override
  State<_SupportForm> createState() => _SupportFormState();
}

class _SupportFormState extends State<_SupportForm> {
  late final _email = TextEditingController(text: widget.config.supportEmail);
  late final _phone = TextEditingController(text: widget.config.supportPhone);
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _save() {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Write an email.');
      return;
    }
    Navigator.pop(
      context,
      widget.config.copyWith(
        supportEmail: email,
        supportPhone: _phone.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: 'How shops reach you',
    saveLabel: 'Save',
    error: _error,
    onSave: _save,
    children: [
      Text(
        'Everybody can read these, also people who have not signed up.',
        style: consoleQuiet(context),
      ),
      const SizedBox(height: 18),
      ConsoleField(
        _email,
        label: 'Email',
        most: PlatformLengths.email,
        keyboard: TextInputType.emailAddress,
        autofocus: true,
      ),
      ConsoleField(
        _phone,
        label: 'Phone, for calls and WhatsApp',
        hint: '+91 98765 43210',
        helper: 'Empty for none.',
        most: PlatformLengths.phone,
        keyboard: TextInputType.phone,
      ),
    ],
  );
}

class _VersionForm extends StatefulWidget {
  const _VersionForm({required this.config, required this.used});

  final PlatformConfig config;
  final List<(int build, String version, int people)> used;

  @override
  State<_VersionForm> createState() => _VersionFormState();
}

class _VersionFormState extends State<_VersionForm> {
  late final _build = TextEditingController(
    text: widget.config.oldestBuild == 0 ? '' : '${widget.config.oldestBuild}',
  );

  @override
  void dispose() {
    _build.dispose();
    super.dispose();
  }

  int get _oldest => int.tryParse(_build.text.trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    final shut = widget.used
        .where((u) => u.$1 < _oldest)
        .fold(0, (sum, u) => sum + u.$3);
    return ConsoleEditor(
      title: 'Oldest Android app that works',
      saveLabel: 'Save',
      onSave: () =>
          Navigator.pop(context, widget.config.copyWith(oldestBuild: _oldest)),
      children: [
        Text(
          'Whoever has an older one cannot work until they update it in the '
          'Play Store. Be sure that the new one is there for everybody first. '
          'The web is always the newest. An app older than 1.0.48 does not '
          'know this rule and still works.',
          style: consoleQuiet(context),
        ),
        const SizedBox(height: 18),
        ConsoleField(
          _build,
          label: 'Number of the version',
          hint: 'Every one works',
          helper:
              'The number in brackets, not the name: 53 and not 1.0.48. It is '
              'in the Play Console.',
          keyboard: TextInputType.number,
          only: ConsoleField.digits,
          autofocus: true,
          onChanged: (_) => setState(() {}),
        ),
        for (final (build, version, people) in widget.used)
          ConsoleFact(
            '$version ($build)',
            '${howMany(people, 'person', 'people')}'
                '${build < _oldest ? ', has to update' : ''}',
          ),
        if (shut > 0)
          Text(
            '${howMany(shut, 'person has', 'people have')} to update before '
            'they can work.',
            style: consoleQuiet(context).copyWith(
              fontWeight: FontWeight.w600,
              color: AppTheme.warning(context),
            ),
          ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Who runs the platform
// -----------------------------------------------------------------------------

class _Admins extends StatelessWidget {
  const _Admins({required this.data, required this.mayChange});

  final ConsoleData data;
  final bool mayChange;

  Future<void> _add(BuildContext context) async {
    final said = await showConsoleForm<(String, bool)>(
      context,
      const _AdminForm(),
    );
    if (said == null || !context.mounted) return;
    final (email, full) = said;
    await act(
      context,
      (admin) => admin.ask((api) => api.addAdmin(email, full: full)),
      done: 'They are a super admin now. They see it when they open the app.',
    );
  }

  Future<void> _level(
    BuildContext context,
    String uid,
    String name, {
    required bool full,
  }) async {
    final sure = await showConfirmDialog(
      context,
      title: full ? 'Let $name do everything here?' : 'Let $name only look?',
      message: full
          ? 'They can change, stop and delete every company and every person.'
          : 'They see everything but the digits of keys, and can change '
                'nothing.',
      confirmLabel: 'Yes',
      icon: Icons.shield_rounded,
      iconColor: AppTheme.warningColor,
    );
    if (!sure || !context.mounted) return;
    await act(
      context,
      (admin) => admin.ask((api) => api.setLevel(uid, full: full)),
      done: 'Changed',
    );
  }

  Future<void> _remove(BuildContext context, String uid, String name) async {
    final sure = await showConfirmDialog(
      context,
      title: 'Take super admin away from $name?',
      message: 'Their account stays. This console is closed for them at once.',
      confirmLabel: 'Take away',
    );
    if (!sure || !context.mounted) return;
    await act(
      context,
      (admin) => admin.ask((api) => api.removeAdmin(uid)),
      done: '$name is no super admin any more',
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = data.admins;
    final admins = live.value ?? const <Map<String, dynamic>>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSectionTitle(
          title: 'Who runs the platform',
          trailing: mayChange
              ? TextButton.icon(
                  onPressed: () => _add(context),
                  icon: const Icon(Icons.add_moderator_rounded, size: 20),
                  label: const Text('Add somebody'),
                )
              : null,
        ),
        if (admins.isEmpty)
          ConsoleNote(
            live.error ?? 'Loading',
            icon: Icons.shield_rounded,
            color: live.error == null
                ? AppTheme.infoColor
                : AppTheme.dangerColor,
          )
        else
          RowPanel(
            children: [for (final admin in admins) _admin(context, admin)],
          ),
      ],
    );
  }

  Widget _admin(BuildContext context, Map<String, dynamic> admin) {
    final uid = '${admin['id']}';
    final isMe = uid == data.admin.uid;
    final owns = data.people.ownsPlatform(uid);
    final person = data.people[uid];
    final email = safeString(admin['email'], person?.email ?? '');
    final saved = safeString(admin['name'], person?.name ?? '');
    final name = saved.isNotEmpty
        ? saved
        : email.isNotEmpty
        ? email
        : uid;
    final full = admin['level'] != 'look';
    final level = full ? 'Does everything' : 'Only looks';
    // Beside the words there is room for it only on a wider screen.
    final beside =
        MediaQuery.sizeOf(context).width >=
        MediaQuery.textScalerOf(context).scale(480);
    return ConsoleRow(
      leading: LetterBlock(name, size: 40),
      title: isMe ? '$name (you)' : name,
      detail: [
        if (email != name) email,
        if (!beside) level,
        if (owns) 'The platform belongs to them',
      ].join('\n'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (beside)
            StatusBadge(
              level,
              color: full ? AppTheme.violetColor : AppTheme.infoColor,
            ),
          // Nobody can take themselves out: then there might be no one left. And
          // who cannot be taken out is known with the accounts.
          if (mayChange && !isMe && !owns && data.people.accountsKnown)
            PopupMenuButton<VoidCallback>(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => _level(context, uid, name, full: !full),
                  child: Text(full ? 'Only look' : 'Do everything'),
                ),
                PopupMenuItem(
                  value: () => _remove(context, uid, name),
                  child: Text(
                    'Take away',
                    style: TextStyle(color: AppTheme.danger(context)),
                  ),
                ),
              ],
            ),
        ],
      ),
      onTap: person == null ? null : () => context.consoleNav.openPerson(uid),
    );
  }
}

class _AdminForm extends StatefulWidget {
  const _AdminForm();

  @override
  State<_AdminForm> createState() => _AdminFormState();
}

class _AdminFormState extends State<_AdminForm> {
  final _email = TextEditingController();
  bool _full = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _save() {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Write the email they sign in with.');
      return;
    }
    Navigator.pop(context, (email, _full));
  }

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: 'A super admin more',
    saveLabel: 'Add',
    error: _error,
    changed: _full,
    onSave: _save,
    children: [
      Text(
        'They get this console in the place of the app. They need an account '
        'first.',
        style: consoleQuiet(context),
      ),
      const SizedBox(height: 18),
      ConsoleField(
        _email,
        label: 'Email they sign in with',
        most: PlatformLengths.email,
        keyboard: TextInputType.emailAddress,
        autofocus: true,
        onDone: _save,
      ),
      RadioGroup<bool>(
        groupValue: _full,
        onChanged: (full) => setState(() => _full = full ?? _full),
        child: const Column(
          children: [
            RadioListTile(
              value: false,
              contentPadding: EdgeInsets.zero,
              title: Text('Only look'),
              subtitle: Text(
                'Sees every company and every person, with their shop codes, '
                'and can change nothing here. The digits of keys stay hidden. '
                'Only for somebody you trust.',
              ),
            ),
            RadioListTile(
              value: true,
              contentPadding: EdgeInsets.zero,
              title: Text('Do everything'),
              subtitle: Text(
                'Changes, stops and deletes, and can add super admins too.',
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
