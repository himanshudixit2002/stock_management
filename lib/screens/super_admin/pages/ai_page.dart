import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/platform_config_model.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../services/platform_api.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/desk.dart';
import '../../../utils/dialogs.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/records.dart';
import '../console_data.dart';
import '../console_scope.dart';
import '../console_widgets.dart';

/// What the AI costs, whom, and how much it may cost.
class AiPage extends StatefulWidget {
  const AiPage({super.key});

  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  late final ConsoleData _data = context.console;

  /// `202612`, or empty for this month.
  String _month = '';

  @override
  void initState() {
    super.initState();
    _data.aiLimits.start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _data.aiMonth().start();
    });
  }

  /// This month and the five before.
  static List<(String id, String name)> _months() {
    final now = DateTime.now();
    return [
      for (var i = 0; i < 6; i++)
        if (DateTime(now.year, now.month - i) case final first)
          (
            i == 0 ? '' : AppDates.of('yyyyMM').format(first),
            AppDates.of('MMMM yyyy').format(first),
          ),
    ];
  }

  /// "December 2026" for `202612`, and this month for anything else.
  static String _nameOf(String month) =>
      AppDates.of('MMMM yyyy').format(switch (int.tryParse(month)) {
        final id? when month.length == 6 => DateTime(id ~/ 100, id % 100),
        _ => DateTime.now(),
      });

  @override
  Widget build(BuildContext context) {
    final mayChange = context.watch<SuperAdminProvider>().mayChange;
    final month = _data.aiMonth(_month);
    final wide = MediaQuery.sizeOf(context).width >= Desk.menuFrom;
    return ConsoleFrame(
      title: 'AI',
      subtitle: 'What Nova and photos of bills cost you',
      actions: [
        PopupMenuButton<String>(
          tooltip: 'Another month',
          onSelected: (id) {
            setState(() => _month = id);
            _data.aiMonth(id).start();
          },
          itemBuilder: (_) => [
            for (final (id, name) in _months())
              PopupMenuItem(value: id, child: Text(name)),
          ],
          // The name of the month is on the page too.
          icon: wide ? null : const Icon(Icons.calendar_month_rounded),
          child: wide
              ? MenuChoice(_nameOf(_month), icon: Icons.calendar_month_rounded)
              : null,
        ),
        if (wide) const SizedBox(width: 8),
        IconButton(
          tooltip: 'Look again',
          onPressed: month.asking ? null : month.again,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: ListenableBuilder(
        listenable: Listenable.merge([month, _data.aiLimits, _data.people]),
        builder: (context, _) => ConsoleListState(
          isLoading: month.value == null && month.error == null,
          error: month.value == null ? month.error : null,
          onRetry: month.again,
          isEmpty: false,
          emptyIcon: Icons.savings_rounded,
          emptyTitle: '',
          child: _page(context, month, mayChange),
        ),
      ),
    );
  }

  Widget _page(BuildContext context, Asked<AiMonth> asked, bool mayChange) {
    final month = asked.value;
    if (month == null) return const SizedBox.shrink();
    return ConsolePageList(
      children: [
        if (asked.error case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ConsoleNote(
              [
                error,
                if (asked.at case final at?)
                  'These are the numbers from ${AppDates.time.format(at)}.',
              ].join(' '),
              icon: Icons.cloud_off_rounded,
              color: AppTheme.warningColor,
              action: TextButton(
                onPressed: asked.again,
                child: const Text('Try again'),
              ),
            ),
          ),
        ConsolePair(
          first: _Sum(name: _nameOf(month.month), month: month),
          second: _Limits(
            limits: _data.aiLimits,
            month: month,
            mayChange: mayChange,
          ),
        ),
        ConsolePair(
          first: _Spenders(
            title: 'Companies',
            spenders: month.companies,
            nameOf: _data.companyName,
            gone: _data.noCompany,
            onOpen: context.consoleNav.openCompany,
          ),
          second: _Spenders(
            title: 'People',
            spenders: month.people,
            nameOf: (id) => _data.people[id]?.name ?? '',
            gone: _data.people.isKnown ? 'Somebody who is gone' : notKnown,
            onOpen: context.consoleNav.openPerson,
          ),
        ),
      ],
    );
  }
}

/// What the month cost.
class _Sum extends StatelessWidget {
  const _Sum({required this.name, required this.month});

  final String name;
  final AiMonth month;

  @override
  Widget build(BuildContext context) => ConsoleCard(
    title: name,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            rupees(month.total),
            style: AppTheme.display(44, color: AppTheme.textPri(context)),
          ),
        ),
        Text(
          'As our server counts it. Google sends the real bill.',
          style: consoleQuiet(context),
        ),
        const SizedBox(height: 16),
        ConsoleFigures([
          ('answers', month.calls),
          ('devices', month.devices),
          ('people', month.people.length),
          ('companies', month.companies.length),
        ], least: 76),
        if (month.voiceLimit > 0) ...[
          const SizedBox(height: 12),
          ConsoleMeter(
            label: 'Nova\'s voice, in letters',
            words:
                '${consoleNumber(month.voiceChars)} of '
                '${consoleNumber(month.voiceLimit)}',
            fraction: (month.voiceChars / month.voiceLimit).clamp(0, 1),
            color: month.voiceChars >= month.voiceLimit
                ? AppTheme.danger(context)
                : AppTheme.primary(context),
          ),
        ],
      ],
    ),
  );
}

/// The switch, and how much everybody may use.
class _Limits extends StatelessWidget {
  const _Limits({
    required this.limits,
    required this.month,
    required this.mayChange,
  });

  final Live<AiLimits> limits;
  final AiMonth month;
  final bool mayChange;

  static String _words(num? limit, double usual) => switch (limit) {
    null when usual <= 0 => 'No limit',
    null => '${rupees(usual)} a month, as usual',
    < 0 => 'No limit',
    0 => 'None at all',
    _ => '${rupees(limit)} a month',
  };

  Future<void> _switch(BuildContext context, AiLimits now, bool on) async {
    if (!on) {
      final sure = await showConfirmDialog(
        context,
        title: 'Switch the AI off?',
        message:
            'Nova answers nobody, and photos of bills are not read, in any '
            'shop. Everything else works as before.',
        confirmLabel: 'Switch off',
        icon: Icons.power_settings_new_rounded,
        iconColor: AppTheme.warningColor,
      );
      if (!sure || !context.mounted) return;
    }
    await _save(
      context,
      now,
      AiLimits(
        on: on,
        deviceRupees: now.deviceRupees,
        personRupees: now.personRupees,
        companyRupees: now.companyRupees,
      ),
      on ? 'The AI is on' : 'The AI is off',
    );
  }

  static Future<bool> _save(
    BuildContext context,
    AiLimits before,
    AiLimits after,
    String done,
  ) => act(
    context,
    (admin) => admin.change(
      (actor) => admin.service.saveAiLimits(
        actor: actor,
        before: before,
        after: after,
      ),
      'Could not save the AI limits.',
    ),
    done: done,
  );

  Future<void> _change(BuildContext context, AiLimits now) async {
    final after = await showConsoleForm<AiLimits>(
      context,
      _LimitsForm(limits: now, month: month),
    );
    if (after == null || !context.mounted) return;
    await _save(context, now, after, 'Saved. It counts within a minute.');
  }

  @override
  Widget build(BuildContext context) {
    final limits = this.limits.value;
    if (limits == null) {
      return ConsoleCard(
        title: 'Limits',
        trailing: this.limits.error == null
            ? null
            : TextButton(
                onPressed: this.limits.again,
                child: const Text('Try again'),
              ),
        child: Text(
          this.limits.error ?? 'Loading',
          style: consoleQuiet(context),
        ),
      );
    }
    return ConsoleCard(
      title: 'Limits',
      trailing: mayChange
          ? TextButton.icon(
              onPressed: () => _change(context, limits),
              icon: const Icon(Icons.edit_rounded, size: 20),
              label: const Text('Change'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: limits.on,
            onChanged: mayChange ? (on) => _switch(context, limits, on) : null,
            title: Text(limits.on ? 'The AI is on' : 'The AI is off'),
            subtitle: Text(
              limits.on
                  ? 'Under Features you can switch off single parts of it: Nova, '
                        'bills from photos, products by video.'
                  : 'Nobody has it. The apps hide it.',
            ),
          ),
          ConsoleFact(
            'One device',
            _words(limits.deviceRupees, month.usualDevice),
          ),
          ConsoleFact(
            'One person',
            _words(limits.personRupees, month.usualPerson),
          ),
          ConsoleFact('One company', _words(limits.companyRupees, 0)),
          const SizedBox(height: 6),
          Text(
            'A single company can get a limit of its own, on its page under '
            'Features.',
            style: consoleQuiet(context),
          ),
        ],
      ),
    );
  }
}

class _LimitsForm extends StatefulWidget {
  const _LimitsForm({required this.limits, required this.month});

  final AiLimits limits;
  final AiMonth month;

  @override
  State<_LimitsForm> createState() => _LimitsFormState();
}

class _LimitsFormState extends State<_LimitsForm> {
  late final _device = _field(widget.limits.deviceRupees);
  late final _person = _field(widget.limits.personRupees);
  late final _company = _field(widget.limits.companyRupees);

  static TextEditingController _field(num? limit) =>
      TextEditingController(text: limit?.toString() ?? '');

  @override
  void dispose() {
    _device.dispose();
    _person.dispose();
    _company.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(
    context,
    AiLimits(
      on: widget.limits.on,
      deviceRupees: num.tryParse(_device.text.trim()),
      personRupees: num.tryParse(_person.text.trim()),
      companyRupees: num.tryParse(_company.text.trim()),
    ),
  );

  Widget _limit(TextEditingController field, String label, double usual) =>
      ConsoleField(
        field,
        label: label,
        hint: usual <= 0 ? 'No limit' : 'As usual: ${rupees(usual)}',
        keyboard: const TextInputType.numberWithOptions(signed: true),
        only: ConsoleField.wholeNumber,
      );

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: 'What the AI may cost',
    saveLabel: 'Save',
    onSave: _save,
    children: [
      Text(
        'In rupees, for a calendar month. Empty is as usual, 0 is none at all, '
        '-1 is no limit. Whoever reaches a limit reads that Nova rests until '
        'the next month.',
        style: consoleQuiet(context),
      ),
      const SizedBox(height: 18),
      _limit(_device, 'For one device', widget.month.usualDevice),
      _limit(_person, 'For one person', widget.month.usualPerson),
      _limit(_company, 'For one company', 0),
    ],
  );
}

/// Who cost how much, the most first.
class _Spenders extends StatefulWidget {
  const _Spenders({
    required this.title,
    required this.spenders,
    required this.nameOf,
    required this.gone,
    required this.onOpen,
  });

  final String title;
  final List<AiSpender> spenders;

  /// Empty for one that is not there any more.
  final String Function(String id) nameOf;
  final String gone;
  final void Function(String id) onOpen;

  @override
  State<_Spenders> createState() => _SpendersState();
}

class _SpendersState extends State<_Spenders> {
  static const _few = 8;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final sorted = [...widget.spenders]
      ..sort((a, b) => b.rupees.compareTo(a.rupees));
    final most = sorted.isEmpty ? 1.0 : math.max(.01, sorted.first.rupees);
    final shown = _all ? sorted : sorted.take(_few).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSectionTitle(title: widget.title),
        if (sorted.isEmpty)
          const ConsoleNote(
            'Nobody used it in this month.',
            icon: Icons.savings_rounded,
            color: AppTheme.infoColor,
          )
        else
          RowPanel(
            children: [
              for (final spender in shown) _row(context, spender, most),
              if (sorted.length > _few)
                ConsoleRow(
                  title: _all
                      ? 'Fewer'
                      : 'All ${consoleNumber(sorted.length)} of them',
                  onTap: () => setState(() => _all = !_all),
                ),
            ],
          ),
      ],
    );
  }

  Widget _row(BuildContext context, AiSpender spender, double most) {
    final known = widget.nameOf(spender.id);
    final name = known.isEmpty ? widget.gone : known;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: known.isEmpty ? null : () => widget.onOpen(spender.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              LetterBlock(name, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: ConsoleMeter(
                  label: spender.calls == 0
                      ? name
                      : '$name, ${howMany(spender.calls, 'answer', 'answers')}',
                  words: rupees(spender.rupees),
                  fraction: (spender.rupees / most).clamp(0, 1),
                  color: AppTheme.primary(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
