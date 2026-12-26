import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_map.dart';
import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/company_plan_model.dart';
import '../../../providers/plan_catalog_provider.dart';
import '../../../providers/platform_news_provider.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/admin_search_bar.dart';
import '../../../widgets/app_list_row.dart';
import '../console_data.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import '../feature_switches.dart';
import 'company_data.dart';
import 'company_forms.dart';

/// What a company can use: its limits, how much of them is used, and every feature one
/// by one. Its plan stands here as well, once the plans count.
class CompanyFeaturesTab extends StatefulWidget {
  const CompanyFeaturesTab({
    super.key,
    required this.company,
    required this.data,
  });

  final CompanyModel company;
  final CompanyData data;

  @override
  State<CompanyFeaturesTab> createState() => _CompanyFeaturesTabState();
}

enum _Which {
  all('All'),
  off('Off now'),
  own('Set for this shop');

  const _Which(this.label);

  final String label;
}

class _CompanyFeaturesTabState extends State<CompanyFeaturesTab> {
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

  bool _open(String id) => FeatureMap.isInPlan(id, _plan);

  @override
  Widget build(BuildContext context) {
    // A plan that is changed under "Plans" is another one here at once.
    context.watch<PlanCatalogProvider>();
    final config = context.watch<PlatformNewsProvider>().config;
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
            first: config.freeForAll
                ? _limitsCard(context, admin)
                : _planCard(context, admin),
            second: _usedCard(context, admin),
          ),
          ..._features(context, admin.mayChange, config.offFeatures),
        ],
      ),
    );
  }

  Widget? _change(BuildContext context, SuperAdminProvider admin) =>
      admin.mayChange
      ? TextButton.icon(
          onPressed: () => showPlanEditor(context, widget.company),
          icon: const Icon(Icons.edit_rounded, size: 20),
          label: const Text('Change'),
        )
      : null;

  /// How many of everything this one shop may have.
  Widget _limitsCard(BuildContext context, SuperAdminProvider admin) {
    final limits = _plan.effectiveLimits;
    return ConsoleCard(
      title: 'Limits',
      trailing: _change(context, admin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (limits.isEmpty)
            Text(
              'None. This shop can add as many products, bills, orders and '
              'people as it likes.',
              style: consoleQuiet(context),
            )
          else ...[
            for (final key in PlanLimitKeys.all)
              if (limits[key] case final most?)
                ConsoleFact(
                  PlanLimitKeys.labelOf(key),
                  most == 0 ? 'None at all' : 'At most ${consoleNumber(most)}',
                ),
            const SizedBox(height: 4),
            Text('Everything else has no limit.', style: consoleQuiet(context)),
          ],
        ],
      ),
    );
  }

  Widget _planCard(BuildContext context, SuperAdminProvider admin) {
    final plan = _plan;
    final given = PlanCatalog.byId(plan.planId);
    return ConsoleCard(
      title: 'Plan',
      trailing: _change(context, admin),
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
      title: 'What it uses',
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

  List<Widget> _features(
    BuildContext context,
    bool mayChange,
    Set<String> off,
  ) {
    final company = widget.company;
    final own = _plan.featureOverrides;
    final q = _query.toLowerCase();
    final shown = [
      for (final feature in FeatureMap.lockable)
        if ((q.isEmpty ||
                feature.label.toLowerCase().contains(q) ||
                feature.subtitle.toLowerCase().contains(q)) &&
            switch (_which) {
              _Which.all => true,
              _Which.off => !_open(feature.id),
              _Which.own => own.containsKey(feature.id),
            })
          feature,
    ];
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
                      _feature(context, feature, mayChange, off),
                ],
              ),
            ],
          ),
    ];
    return [
      ConsoleSectionTitle(
        title: 'Features',
        hint:
            'Switch one on or off for this shop only. All the others go along '
            'with what holds for all shops.',
        trailing: mayChange && own.isNotEmpty
            ? TextButton(
                onPressed: () => act(
                  context,
                  (admin) => admin.setFeatures(company, {
                    for (final id in own.keys) id: null,
                  }),
                  done: '${company.displayName} has what all shops have',
                ),
                child: const Text('All as for all shops'),
              )
            : null,
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            // On a phone it has a line of its own.
            width: Responsive.isMobile(context) ? double.infinity : 280,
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
                ? 'Nothing. This shop has what all shops have.'
                : 'Nothing is off. This shop can use everything.',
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
    bool mayChange,
    Set<String> off,
  ) {
    final id = feature.id;
    final said = _plan.featureOverrides.containsKey(id);
    final open = _open(id);
    final forAll = off.contains(id) ? 'off' : 'on';
    return ConsoleRow(
      leading: FeaturePicture(feature, on: open),
      title: feature.label,
      detail: [
        if (!PlanCatalog.aiOn && PlanCatalog.needsAi.contains(id))
          'The AI is off, so nobody has it'
        else if (offWithAnother(feature, _plan) case final why?)
          why
        else if (said)
          'For all shops it is $forAll'
        else if (off.contains(id))
          'Off for all shops'
        else if (!open)
          'Not in its plan'
        else
          feature.subtitle,
        if (FeatureMap.isHidden(id, widget.company.hiddenFeatures))
          'The shop has switched it off itself',
      ].join('. '),
      trailing: OwnSettingButton(
        company: widget.company,
        feature: feature,
        mayChange: mayChange,
      ),
    );
  }
}
