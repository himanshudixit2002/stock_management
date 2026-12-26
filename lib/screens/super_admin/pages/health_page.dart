import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../services/platform_api.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/dialogs.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/brand/toy_elephant.dart';
import '../console_data.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import '../health_words.dart';

/// Finds what does not fit together, and puts it right.
class HealthPage extends StatefulWidget {
  const HealthPage({super.key});

  @override
  State<HealthPage> createState() => _HealthPageState();
}

class _HealthPageState extends State<HealthPage> {
  late final ConsoleData _data = context.console;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _data.checkup.start();
    });
  }

  Future<void> _repair(PlatformCheck check, HealthRepair repair) async {
    if (repair.asks case final asks?) {
      final sure = await showConfirmDialog(
        context,
        title: '${repair.label}? (${consoleNumber(check.count)})',
        message: asks,
        confirmLabel: repair.label,
      );
      if (!sure || !mounted) return;
    }
    final admin = context.read<SuperAdminProvider>();
    RepairSum sum = (done: 0, records: 0, left: const []);
    final words = ValueNotifier(repair.label);
    final ok = await showWorking(
      context,
      repair.label,
      now: words,
      () => admin.ask(
        (api) => api.repair(
          repair.what,
          [for (final item in check.items) item.id],
          onProgress: (now) {
            sum = now;
            words.value = [
              repair.label,
              if (now.records > 0) '${_records(now.records)} so far',
              'Leave this page open',
            ].join('. ');
          },
        ),
      ),
    );
    if (!mounted) return;
    final went = [
      if (sum.done > 0) '${repair.done} (${consoleNumber(sum.done)})',
      if (sum.records > 0) '${_records(sum.records)} deleted',
    ].join(', ');
    if (!ok) {
      showErrorSnackBar(
        context,
        [
          if (went.isNotEmpty) '$went. Then it broke off:',
          whyNot(admin),
        ].join(' '),
      );
    } else if (went.isEmpty) {
      // It was put right in the meantime, or it needs a person.
      showInfoSnackBar(
        context,
        'Nothing was changed. Look at them one by one.',
      );
    } else if (sum.left.isNotEmpty) {
      showInfoSnackBar(
        context,
        '$went. ${consoleNumber(sum.left.length)} did not work. Look at them '
        'one by one.',
      );
    } else {
      showSuccessSnackBar(context, went);
    }
    await Future.wait([_data.checkup.again(), _data.accounts.again()]);
  }

  static String _records(int count) => howMany(count, 'record', 'records');

  @override
  Widget build(BuildContext context) {
    final mayChange = context.watch<SuperAdminProvider>().mayChange;
    final asked = _data.checkup;
    return ListenableBuilder(
      listenable: asked,
      builder: (context, _) => ConsoleFrame(
        title: 'Health',
        subtitle: 'Looks at every company, person and code at once',
        actions: [
          ConsoleHeadButton(
            icon: Icons.refresh_rounded,
            label: 'Look again',
            busy: asked.asking,
            onPressed: asked.again,
          ),
        ],
        body: ConsoleListState(
          isLoading: asked.value == null && asked.error == null,
          error: asked.value == null ? asked.error : null,
          onRetry: asked.again,
          isEmpty: false,
          emptyIcon: Icons.monitor_heart_rounded,
          emptyTitle: '',
          child: _page(context, mayChange),
        ),
      ),
    );
  }

  Widget _page(BuildContext context, bool mayChange) {
    final checkup = _data.checkup.value;
    if (checkup == null) return const SizedBox.shrink();
    final wrong = [
      for (final check in checkup.found)
        if (check.count > 0) check,
    ];
    final fine = [
      for (final check in checkup.found)
        if (check.count == 0) check,
    ];
    return ConsolePageList(
      children: [
        _Sum(
          wrong: wrong.length,
          checked: checkup.checked,
          at: _data.checkup.at,
        ),
        if (_data.checkup.error case final error?) ...[
          const SizedBox(height: 12),
          ConsoleNote(
            error,
            icon: Icons.error_outline_rounded,
            color: AppTheme.dangerColor,
          ),
        ],
        if (wrong.isNotEmpty) ...[
          const ConsoleSectionTitle(title: 'To put right'),
          for (final check in wrong)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _Wrong(
                check: check,
                onRepair: mayChange ? (r) => _repair(check, r) : null,
              ),
            ),
        ],
        if (fine.isNotEmpty) ...[
          const ConsoleSectionTitle(title: 'All fine'),
          RowPanel(
            children: [
              for (final check in fine)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        size: 20,
                        color: AppTheme.success(context),
                      ),
                      const SizedBox(width: 14),
                      Expanded(child: Text(HealthWords.of_(check.id).fine)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Whether all is well, and how much was looked at.
class _Sum extends StatelessWidget {
  const _Sum({required this.wrong, required this.checked, required this.at});

  final int wrong;
  final Map<String, int> checked;
  final DateTime? at;

  @override
  Widget build(BuildContext context) => ConsoleCard(
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                wrong == 0
                    ? 'All is well'
                    : howMany(
                        wrong,
                        'thing to put right',
                        'things to put right',
                      ),
                style: AppTheme.display(28, color: AppTheme.textPri(context)),
              ),
              if (at case final at?)
                Text(
                  'Looked at ${AppDates.time.format(at)}',
                  style: consoleQuiet(context),
                ),
              const SizedBox(height: 14),
              ConsoleFigures([
                for (final (key, name) in const [
                  ('companies', 'companies'),
                  ('people', 'records'),
                  ('accounts', 'accounts'),
                  ('codes', 'shop codes'),
                  ('keys', 'keys'),
                ])
                  (name, checked[key]),
              ]),
            ],
          ),
        ),
        const SizedBox(width: 12),
        ToyElephant(width: 96, happy: wrong == 0),
      ],
    ),
  );
}

/// One kind of fault: what it means, who has it, and what to do.
class _Wrong extends StatefulWidget {
  const _Wrong({required this.check, required this.onRepair});

  final PlatformCheck check;

  /// Null for somebody who may only look.
  final ValueChanged<HealthRepair>? onRepair;

  @override
  State<_Wrong> createState() => _WrongState();
}

class _WrongState extends State<_Wrong> {
  static const _few = 6;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final check = widget.check;
    final words = HealthWords.of_(check.id);
    final items = _all ? check.items : check.items.take(_few).toList();
    final nav = context.consoleNav;
    return ConsoleCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ToyBlock(icon: words.icon, color: words.color),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${words.title} (${consoleNumber(check.count)})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(words.means, style: consoleQuiet(context)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final item in items)
            ConsoleRow(
              side: 0,
              title: item.name.isEmpty ? item.id : item.name,
              detail: item.detail.isEmpty ? null : item.detail,
              onTap: switch (words.of) {
                HealthThing.person => () => nav.openPerson(item.id),
                HealthThing.company => () => nav.openCompany(
                  item.id,
                  tab: check.id == 'company_without_owner'
                      ? CompanyTab.people
                      : CompanyTab.overview,
                ),
                HealthThing.other => null,
              },
            ),
          if (check.items.length > _few)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _all = !_all),
                child: Text(
                  _all
                      ? 'Fewer'
                      : 'Show ${consoleNumber(check.items.length - _few)} more',
                ),
              ),
            ),
          if (widget.onRepair != null && words.repairs.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, repair) in words.repairs.indexed)
                  i == 0
                      ? FilledButton(
                          onPressed: () => widget.onRepair!(repair),
                          child: Text(repair.label),
                        )
                      : TextButton(
                          onPressed: () => widget.onRepair!(repair),
                          child: Text(
                            repair.label,
                            style: TextStyle(color: AppTheme.danger(context)),
                          ),
                        ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
