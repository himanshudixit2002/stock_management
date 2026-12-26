import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_map.dart';
import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/company_plan_model.dart';
import '../../../providers/plan_catalog_provider.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/parse_helpers.dart';
import '../../../widgets/admin_search_bar.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/records.dart';
import '../console_data.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import 'company_data.dart';
import 'company_forms.dart';

/// What a company may use: its plan, how much of it is used, and every feature
/// one by one.
class CompanyPlanTab extends StatefulWidget {
  const CompanyPlanTab({super.key, required this.company, required this.data});

  final CompanyModel company;
  final CompanyData data;

  @override
  State<CompanyPlanTab> createState() => _CompanyPlanTabState();
}

enum _Which {
  all('All'),
  locked('Locked now'),
  own('Set for this company');

  const _Which(this.label);

  final String label;
}

class _CompanyPlanTabState extends State<CompanyPlanTab> {
  late final ConsoleData _console = context.console;
  String _query = '';
  _Which _which = _Which.all;

  CompanyPlan get _plan => widget.company.plan;

  @override
  void initState() {
    super.initState();
    widget.data.document.start();
    _console.aiLimits.start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _console.aiMonth().start();
    });
  }

  /// What the plan alone says about a feature.
  bool _inPlan(String id) => FeatureMap.partsOf(
    id,
  ).any((part) => !_plan.definition.lockedFeatures.contains(part));

  bool _open(String id) => FeatureMap.isInPlan(id, _plan);

  @override
  Widget build(BuildContext context) {
    // A plan that is changed under "Plans" is another one here at once.
    context.watch<PlanCatalogProvider>();
    final admin = context.watch<SuperAdminProvider>();
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.data.document,
        _console.aiLimits,
        _console.aiMonth(),
      ]),
      builder: (context, _) => ConsolePageList(
        children: [
          ConsolePair(
            first: _planCard(context, admin),
            second: _usedCard(context, admin),
          ),
          ..._features(context, admin.mayChange),
        ],
      ),
    );
  }

  Widget _planCard(BuildContext context, SuperAdminProvider admin) {
    final plan = _plan;
    final given = PlanCatalog.byId(plan.planId);
    return ConsoleCard(
      title: 'Plan',
      trailing: admin.mayChange
          ? TextButton.icon(
              onPressed: () => showPlanEditor(context, widget.company),
              icon: const Icon(Icons.edit_rounded, size: 20),
              label: const Text('Change'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            plan.label,
            style: AppTheme.display(28, color: AppTheme.textPri(context)),
          ),
          if (priceInWords(plan.definition) case final price?)
            Text(price, style: consoleQuiet(context)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: planBadges(plan).skip(1).toList(),
          ),
          if (plan.currentId != plan.planId) ConsoleFact('Had', given.label),
          if (plan.startedAt case final day?)
            ConsoleFact('Since', AppDates.day.format(day)),
          if (plan.trialEndsAt case final day?)
            ConsoleFact(
              plan.trialExpired ? 'Trial ended' : 'Trial until',
              AppDates.day.format(day),
            ),
          if (plan.trialEndsAt != null && !plan.isOver)
            ConsoleFact(
              'After that',
              plan.afterPlanId.isEmpty
                  ? 'Keeps ${given.label}'
                  : PlanCatalog.byId(plan.afterPlanId).label,
            ),
          if (plan.limitOverrides.isNotEmpty)
            ConsoleFact(
              'Own limits',
              [
                for (final MapEntry(:key, :value)
                    in plan.limitOverrides.entries)
                  '${PlanLimitKeys.labelOf(key)} '
                      '${value < 0 ? 'no limit' : consoleNumber(value)}',
              ].join(', '),
            ),
          if (plan.note.isNotEmpty) ConsoleFact('Note', plan.note),
        ],
      ),
    );
  }

  Widget _usedCard(BuildContext context, SuperAdminProvider admin) {
    final failed = admin.statsFailedFor(widget.company.id);
    return ConsoleCard(
      title: 'How much of it is used',
      trailing: TextButton(
        onPressed: () => admin.refreshStats(widget.company.id),
        child: const Text('Count again'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConsoleLimits(
            plan: _plan,
            stats: failed ? null : admin.statsFor(widget.company.id),
            failed: failed,
          ),
          _ai(context),
        ],
      ),
    );
  }

  Widget _ai(BuildContext context) {
    final month = _console.aiMonth().value, limits = _console.aiLimits.value;
    if (month == null || limits == null) return const SizedBox.shrink();
    final spent = month.companies
        .where((s) => s.id == widget.company.id)
        .fold<double>(0, (sum, s) => sum + s.rupees);
    final limit = _plan.aiRupees ?? limits.companyRupees;
    final none = limit == null || limit < 0;
    final full = !none && spent >= limit;
    return ConsoleMeter(
      label: 'AI this month',
      words: none
          ? '${rupees(spent)}, no limit'
          : '${rupees(spent)} of ${rupees(limit)}${full ? ', used up' : ''}',
      fraction: none
          ? 0
          : limit == 0
          ? 1
          : (spent / limit).clamp(0, 1),
      color: full ? AppTheme.danger(context) : AppTheme.success(context),
      wordsColor: full ? AppTheme.danger(context) : null,
    );
  }

  // --- Features -------------------------------------------------------------

  List<Widget> _features(BuildContext context, bool mayChange) {
    final own = _plan.featureOverrides;
    final q = _query.toLowerCase();
    final shown = [
      for (final feature in FeatureMap.lockable)
        if ((q.isEmpty ||
                feature.label.toLowerCase().contains(q) ||
                feature.subtitle.toLowerCase().contains(q)) &&
            switch (_which) {
              _Which.all => true,
              _Which.locked => !_open(feature.id),
              _Which.own => own.containsKey(feature.id),
            })
          feature,
    ];
    final hidden = {
      if (safeMap(widget.data.document.value?['settings'])['hiddenFeatures']
          case final List<dynamic> ids)
        for (final id in ids) '$id',
    };
    final groups = [
      for (final MapEntry(key: category, value: meta)
          in FeatureMap.categoryMeta.entries)
        if (shown.any((f) => f.category == category))
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConsoleSectionTitle(title: meta.title),
              RowPanel(
                children: [
                  for (final feature in shown)
                    if (feature.category == category)
                      _feature(context, feature, hidden, mayChange),
                ],
              ),
            ],
          ),
    ];
    return [
      ConsoleSectionTitle(
        title: 'Features',
        hint:
            'Open or lock one for this company only. The others follow the '
            'plan.',
        trailing: mayChange && own.isNotEmpty
            ? TextButton(
                onPressed: () => act(
                  context,
                  (admin) => admin.setFeatures(widget.company, {
                    for (final id in own.keys) id: null,
                  }),
                  done: 'All features follow the plan again',
                ),
                child: const Text('All as the plan'),
              )
            : null,
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 280,
            child: AdminSearchBar<void, void>(
              hintText: 'Find a feature',
              onChanged: (words) => setState(() => _query = words),
            ),
          ),
          for (final which in _Which.values)
            ChoiceChip(
              label: Text(which.label),
              selected: which == _which,
              onSelected: (_) => setState(() => _which = which),
            ),
        ],
      ),
      if (groups.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: ConsoleNote(
            _query.isNotEmpty
                ? 'No feature has these letters.'
                : _which == _Which.own
                ? 'Every feature follows the plan.'
                : 'Nothing is locked.',
            icon: Icons.search_off_rounded,
            color: AppTheme.infoColor,
          ),
        )
      else
        ConsolePair(
          first: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, group) in groups.indexed)
                if (i.isEven) group,
            ],
          ),
          second: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, group) in groups.indexed)
                if (i.isOdd) group,
            ],
          ),
        ),
    ];
  }

  Widget _feature(
    BuildContext context,
    FeatureEntry feature,
    Set<String> hidden,
    bool mayChange,
  ) {
    final said = _plan.featureOverrides[feature.id];
    final open = _open(feature.id);
    final label = switch (said) {
      null => open ? 'Open' : 'Locked',
      true => 'Open for them',
      false => 'Locked for them',
    };
    return ConsoleRow(
      // As wide as a picture elsewhere, so that words and lines begin together.
      leading: SizedBox(
        width: 40,
        child: Icon(
          open ? feature.icon : Icons.lock_rounded,
          size: 24,
          color: open ? AppTheme.primary(context) : AppTheme.iconMute(context),
        ),
      ),
      title: feature.label,
      detail: [
        said == null
            ? feature.subtitle
            : 'Only for this company. The plan alone: '
                  '${_inPlan(feature.id) ? 'open' : 'locked'}',
        if (FeatureMap.isHidden(feature.id, hidden))
          'The shop has switched it off itself',
      ].join('. '),
      trailing: !mayChange
          ? Text(label, style: consoleQuiet(context))
          : PopupMenuButton<bool?>(
              // With its name, for whoever only hears the button.
              tooltip: 'Open or lock: ${feature.label}',
              // A null choice cannot be told from none, so each does its own.
              itemBuilder: (_) => [
                for (final (words, value) in const [
                  ('As the plan', null),
                  ('Open for them', true),
                  ('Locked for them', false),
                ])
                  PopupMenuItem(
                    enabled: value != said,
                    onTap: () => _set(feature, value),
                    child: Text(words),
                  ),
              ],
              child: MenuChoice(label),
            ),
    );
  }

  Future<void> _set(FeatureEntry feature, bool? open) => act(
    context,
    (admin) => admin.setFeatures(widget.company, {feature.id: open}),
    done: switch (open) {
      null => '${feature.label} follows the plan',
      true => '${feature.label} is open for them',
      false => '${feature.label} is locked for them',
    },
  );
}
