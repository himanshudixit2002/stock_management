import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/company_plan_model.dart';
import '../../../providers/plan_catalog_provider.dart';
import '../../../providers/platform_news_provider.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../services/auth_service.dart';
import '../../../services/platform_api.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/url_helper.dart';
import '../../../utils/whatsapp_share.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import 'company_actions.dart';

/// Opens a company for somebody, and then says how they get in.
Future<void> showNewCompany(BuildContext context) async {
  final nav = context.consoleNav;
  final made = await showConsoleForm<_Made>(context, const _NewCompany());
  if (made == null) return;
  await handOver(
    nav,
    made.owner,
    title: '${made.name} is open',
    who: 'Its owner',
    phone: made.phone,
    message: 'Your shop ${made.name} is ready. Choose your password here: ',
  );
  nav.openCompany(made.id);
}

class _Made {
  const _Made({
    required this.id,
    required this.name,
    required this.owner,
    required this.phone,
  });

  final String id;
  final String name;
  final NewAccount owner;
  final String phone;
}

/// Says how somebody gets in whose account is there now, and gives the link for
/// it. At once: what else the console wants to know can wait, the link cannot.
Future<void> handOver(
  ConsoleNav nav,
  NewAccount account, {
  required String title,
  required String who,
  required String phone,
  required String message,
}) async {
  final context = nav.inside;
  if (context == null) return;
  unawaited(context.console.accounts.again());
  await showConsoleForm<void>(
    context,
    HandOver(
      title: title,
      text: switch (account.was) {
        AccountWas.known =>
          '$who had an account already, and signs in as before.',
        _ when account.link.isEmpty =>
          '$who has an account now, but the link could not be made. Press "New '
              'password" on their page to get one.',
        AccountWas.fresh =>
          '$who has an account now, and no password yet. Send them this link. '
              'They choose a password there, and sign in with their email.',
        AccountWas.unproved =>
          'Nobody had ever proved that this email is theirs, so the old '
              'password is gone. Send them this link to choose a new one.',
      },
      secret: account.was == AccountWas.known ? '' : account.link,
      phone: phone,
      message: message,
    ),
  );
}

class _NewCompany extends StatefulWidget {
  const _NewCompany();

  @override
  State<_NewCompany> createState() => _NewCompanyState();
}

class _NewCompanyState extends State<_NewCompany> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _owner = TextEditingController();
  final _phone = TextEditingController();
  final _note = TextEditingController();
  // What a company gets that signs up by itself.
  late final _start = context.read<PlatformNewsProvider>().config;
  late final _days = TextEditingController(
    text: _start.trialDays == 0 ? '' : '${_start.trialDays}',
  );
  late String _planId = _start.newPlanId;
  late String _afterPlanId = _start.afterPlanId;

  /// The same each time it is sent, so that a lost answer opens no second one.
  late final String _id = context.read<SuperAdminProvider>().service.newId();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final field in [_name, _email, _owner, _phone, _note, _days]) {
      field.dispose();
    }
    super.dispose();
  }

  int get _trialDays => int.tryParse(_days.text.trim()) ?? 0;

  Future<void> _save() async {
    final name = _name.text.trim();
    final email = _email.text.trim();
    if (name.isEmpty || !email.contains('@')) {
      setState(
        () => _error = name.isEmpty
            ? 'Give the company a name.'
            : 'Write the email of its owner.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final admin = context.read<SuperAdminProvider>();
    _Made? made;
    final ok = await admin.ask((api) async {
      final said = await api.newCompany(
        id: _id,
        name: name,
        email: email,
        owner: _owner.text.trim(),
        phone: _phone.text.trim(),
        planId: _planId,
        trialDays: _trialDays,
        afterPlanId: _trialDays > 0 ? _afterPlanId : '',
        note: _note.text.trim(),
        settings: AuthService.newWorkspaceSettings(),
      );
      made = _Made(
        id: said.id,
        name: name,
        owner: said.owner,
        phone: _phone.text.trim(),
      );
    });
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, made);
    } else {
      setState(() {
        _saving = false;
        _error = whyNot(admin);
      });
    }
  }

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: 'New company',
    saveLabel: 'Open it',
    saving: _saving,
    error: _error,
    changed: _planId != _start.newPlanId || _afterPlanId != _start.afterPlanId,
    onSave: _save,
    children: [
      ConsoleField(
        _name,
        label: 'Name of the company',
        enabled: !_saving,
        most: PlatformLengths.name,
        autofocus: true,
      ),
      ConsoleField(
        _email,
        label: 'Email of its owner',
        helper: 'Whoever has no account with it yet gets one.',
        enabled: !_saving,
        most: PlatformLengths.email,
        keyboard: TextInputType.emailAddress,
      ),
      ConsoleField(
        _owner,
        label: 'Name of its owner',
        enabled: !_saving,
        most: PlatformLengths.name,
      ),
      ConsoleField(
        _phone,
        label: 'Phone',
        enabled: !_saving,
        most: PlatformLengths.phone,
        keyboard: TextInputType.phone,
      ),
      // While everything is free for everyone it gets what the settings say, and
      // nobody has to think about it.
      if (context.plansCount) ...[
        const ConsoleEditorPart('Plan'),
        PlanChoices(
          chosen: _planId,
          enabled: !_saving,
          onChosen: (id) => setState(() => _planId = id),
        ),
        const SizedBox(height: 12),
        TrialField(_days, enabled: !_saving, onChanged: (_) => setState(() {})),
        if (_trialDays > 0)
          AfterPlanField(
            planId: _planId,
            afterPlanId: _afterPlanId,
            enabled: !_saving,
            onChanged: (id) => setState(() => _afterPlanId = id),
          ),
        ConsoleField(
          _note,
          label: 'Note about the plan',
          helper: 'The company reads it on its own plan page.',
          enabled: !_saving,
          most: PlatformLengths.note,
          lines: 2,
        ),
      ],
    ],
  );
}

/// For how many days a new company may try its plan.
class TrialField extends StatelessWidget {
  const TrialField(
    this.days, {
    super.key,
    required this.onChanged,
    this.enabled = true,
  });

  final TextEditingController days;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) => ConsoleField(
    days,
    label: 'Trial, in days',
    hint: 'No trial',
    enabled: enabled,
    keyboard: TextInputType.number,
    only: ConsoleField.digits,
    upTo: PlatformLengths.trialDays,
    onChanged: onChanged,
  );
}

/// Which plan counts once a trial is over or a plan is cancelled.
class AfterPlanField extends StatelessWidget {
  const AfterPlanField({
    super.key,
    required this.planId,
    required this.afterPlanId,
    required this.onChanged,
    this.enabled = true,
  });

  final String planId;

  /// Empty keeps [planId].
  final String afterPlanId;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: DropdownButtonFormField<String>(
      initialValue: afterPlanId.isEmpty ? '' : PlanCatalog.byId(afterPlanId).id,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'What they have after that',
        helperText: 'Counts by itself on the day the trial ends.',
      ),
      items: [
        DropdownMenuItem(
          value: '',
          child: Text('Keep ${PlanCatalog.byId(planId).label}'),
        ),
        for (final plan in PlanCatalog.choicesWith(afterPlanId))
          DropdownMenuItem(value: plan.id, child: Text(plan.label)),
      ],
      onChanged: enabled ? (id) => onChanged(id ?? '') : null,
    ),
  );
}

/// Something secret to hand over: a link, a password, the digits of a key. It is
/// shown once, so only "Done" closes it. Without a [secret] it only says what is
/// so.
class HandOver extends StatelessWidget {
  const HandOver({
    super.key,
    required this.title,
    required this.text,
    this.secret = '',
    this.phone = '',
    this.message,
    this.toRead = false,
  });

  final String title;
  final String text;
  final String secret;

  /// Of whoever gets it, for WhatsApp.
  final String phone;

  /// What stands before the secret in a message. Null is nothing to send.
  final String? message;

  /// In big letters, to read it out. Else it is a link.
  final bool toRead;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: secret.isEmpty,
    child: AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 480),
      title: Text(title),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(text, style: consoleQuiet(context)),
          if (secret.isNotEmpty) ...[
            const SizedBox(height: 14),
            DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: SelectableText(
                  secret,
                  maxLines: toRead ? null : 3,
                  textAlign: toRead ? TextAlign.center : TextAlign.start,
                  style: toRead
                      ? Theme.of(
                          context,
                        ).textTheme.headlineMedium?.copyWith(letterSpacing: 2)
                      : Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              [
                if (!toRead) 'It works once, and for about an hour.',
                'You see this only now. It is not kept anywhere.',
              ].join(' '),
              style: consoleQuiet(context),
            ),
          ],
        ],
      ),
      actions: [
        if (message case final message? when secret.isNotEmpty)
          TextButton.icon(
            onPressed: () => openUrl(
              context,
              '${WhatsAppShare.buildUri(phone: phone, message: '$message$secret')}',
            ),
            icon: const Icon(Icons.chat_rounded, size: 20),
            label: const Text('WhatsApp'),
          ),
        if (secret.isNotEmpty)
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: secret));
              if (context.mounted) showSuccessSnackBar(context, 'Copied');
            },
            icon: const Icon(Icons.copy_rounded, size: 20),
            label: const Text('Copy'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

// -----------------------------------------------------------------------------
// The plan of one company
// -----------------------------------------------------------------------------

/// Changes the limits of [company], and once the plans count also its plan: which one,
/// its state, a trial.
Future<void> showPlanEditor(BuildContext context, CompanyModel company) async {
  final onlyLimits = PlanCatalog.freeForAll;
  final saved = await showConsoleForm<bool>(
    context,
    _PlanEditor(company: company, onlyLimits: onlyLimits),
  );
  if ((saved ?? false) && context.mounted) {
    showSuccessSnackBar(
      context,
      onlyLimits ? 'Limits changed' : 'Plan changed',
    );
  }
}

class _PlanEditor extends StatefulWidget {
  const _PlanEditor({required this.company, required this.onlyLimits});

  final CompanyModel company;

  /// No word of a plan, and nothing of it is touched.
  final bool onlyLimits;

  @override
  State<_PlanEditor> createState() => _PlanEditorState();
}

class _PlanEditorState extends State<_PlanEditor> {
  late final CompanyPlan _was = widget.company.plan;

  /// Where the form begins: with the plan that counts now. One that is over would
  /// still be over after another plan was chosen in its place.
  late final CompanyPlan _start = widget.onlyLimits ? _was : _was.settled;
  late String _planId = _start.planId;
  late PlanStatus _status = _start.status;
  late DateTime? _trialEndsAt = _start.trialEndsAt;
  late String _afterPlanId = _start.afterPlanId;
  late final _note = TextEditingController(text: _was.note);
  late final _ai = TextEditingController(text: _was.aiRupees?.toString() ?? '');
  late final Map<String, TextEditingController> _limits = {
    for (final key in PlanLimitKeys.all)
      key: TextEditingController(
        text: _was.limitOverrides[key]?.toString() ?? '',
      ),
  };
  bool _saving = false;

  /// Said inside the form. A message at the bottom of the page would be behind
  /// it.
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    _ai.dispose();
    for (final field in _limits.values) {
      field.dispose();
    }
    super.dispose();
  }

  /// Whether something comes after this plan: it is on trial, or was cancelled.
  bool get _ends => _trialEndsAt != null || _status == PlanStatus.cancelled;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final admin = context.read<SuperAdminProvider>();
    final ok = await admin.setPlan(
      widget.company,
      _was.copyWith(
        planId: _planId,
        status: _status,
        trialEndsAt: () => _trialEndsAt,
        afterPlanId: _ends || widget.onlyLimits ? _afterPlanId : '',
        aiRupees: () => num.tryParse(_ai.text.trim()),
        limitOverrides: {
          for (final MapEntry(:key, value: field) in _limits.entries)
            // Empty keeps the limit of the plan. It is not a 0, which would
            // let them make none.
            key: ?int.tryParse(field.text.trim()),
        },
        note: _note.text.trim(),
      ),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = whyNot(admin);
      });
    }
  }

  Future<void> _pickTrialEnd() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _trialEndsAt ?? now.add(const Duration(days: 14)),
      firstDate: now,
      lastDate: now.add(const Duration(days: PlatformLengths.trialDays)),
    );
    if (picked != null && mounted) {
      setState(
        // The last day belongs to the trial.
        () => _trialEndsAt = DateTime(
          picked.year,
          picked.month,
          picked.day,
          23,
          59,
          59,
        ),
      );
    }
  }

  static String _about(PlanStatus status) => switch (status) {
    PlanStatus.active => 'Active',
    PlanStatus.pastDue => 'Past due: they are told, and keep the plan',
    PlanStatus.cancelled => 'Cancelled: they get the plan below',
  };

  /// What is over, for the form shows only what counts now.
  String? get _over {
    if (!_was.isOver) return null;
    final had = PlanCatalog.byId(_was.planId).label;
    return [
      _was.status == PlanStatus.cancelled
          ? '$had was cancelled.'
          : 'The trial of $had ended on '
                '${AppDates.day.format(_was.trialEndsAt!)}.',
      'They have ${_was.label} now. When you save, that is their plan, unless '
          'you choose another one.',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    context.watch<PlanCatalogProvider>();
    final chosen = PlanCatalog.byId(_planId);
    final only = widget.onlyLimits;
    return ConsoleEditor(
      title: '${only ? 'Limits' : 'Plan'} of ${widget.company.displayName}',
      saveLabel: only ? 'Save' : 'Save plan',
      onSave: _save,
      saving: _saving,
      error: _error,
      changed:
          _planId != _start.planId ||
          _status != _start.status ||
          _trialEndsAt != _start.trialEndsAt ||
          _afterPlanId != _start.afterPlanId,
      children: [
        if (!only) ..._plan(context),
        if (only)
          Text(
            'Empty is no limit, and 0 is none at all. They count at once.',
            style: consoleQuiet(context),
          )
        else
          const ConsoleEditorPart(
            'Limits for this company only',
            hint:
                'Empty keeps the limit of the plan. 0 is none at all, and -1 is '
                'no limit.',
          ),
        if (only) const SizedBox(height: 14),
        ConsoleLimitFields(
          field: (key) => ConsoleField(
            _limits[key]!,
            label: PlanLimitKeys.labelOf(key),
            hint: only
                ? 'No limit'
                : switch (chosen.limitFor(key)) {
                    null => 'Plan: no limit',
                    final limit when limit < 0 => 'Plan: no limit',
                    final limit => 'Plan: ${consoleNumber(limit)}',
                  },
            enabled: !_saving,
            keyboard: const TextInputType.numberWithOptions(signed: true),
            only: ConsoleField.wholeNumber,
          ),
        ),
        ConsoleField(
          _ai,
          label: 'AI for this company, rupees a month',
          hint: 'As for everybody',
          helper: 'What Nova and photos of bills may cost. -1 is no limit.',
          enabled: !_saving,
          keyboard: const TextInputType.numberWithOptions(signed: true),
          only: ConsoleField.wholeNumber,
        ),
        if (!only)
          ConsoleField(
            _note,
            label: 'Note: why this changed',
            helper: 'The company reads it on its own plan page.',
            enabled: !_saving,
            most: PlatformLengths.note,
            lines: 2,
          ),
      ],
    );
  }

  /// Which plan, its state, and until when.
  List<Widget> _plan(BuildContext context) => [
    if (_over case final over?) ...[
      Text(
        over,
        style: consoleQuiet(context).copyWith(
          fontWeight: FontWeight.w600,
          color: AppTheme.warning(context),
        ),
      ),
      const SizedBox(height: 8),
    ],
    PlanChoices(
      chosen: _planId,
      enabled: !_saving,
      onChosen: (id) => setState(() => _planId = id),
    ),
    const SizedBox(height: 16),
    DropdownButtonFormField<PlanStatus>(
      initialValue: _status,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'State of the plan'),
      items: [
        for (final s in PlanStatus.values)
          DropdownMenuItem(
            value: s,
            child: Text(_about(s), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: _saving ? null : (s) => setState(() => _status = s ?? _status),
    ),
    const SizedBox(height: 8),
    // The buttons go below the words where the two do not fit.
    Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          _trialEndsAt == null
              ? 'No trial'
              : 'Trial until ${AppDates.day.format(_trialEndsAt!)}',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        Wrap(
          children: [
            TextButton(
              onPressed: _saving ? null : _pickTrialEnd,
              child: Text(_trialEndsAt == null ? 'Set a day' : 'Change'),
            ),
            if (_trialEndsAt != null)
              TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() => _trialEndsAt = null),
                child: const Text('No trial'),
              ),
          ],
        ),
      ],
    ),
    if (_ends) ...[
      const SizedBox(height: 8),
      AfterPlanField(
        planId: _planId,
        afterPlanId: _afterPlanId,
        enabled: !_saving,
        onChanged: (id) => setState(() => _afterPlanId = id),
      ),
    ],
  ];
}
