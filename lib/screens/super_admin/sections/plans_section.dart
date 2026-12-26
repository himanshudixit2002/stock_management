import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_map.dart';
import '../../../config/plan_limits.dart';
import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/company_plan_model.dart';
import '../../../models/promo_config_model.dart';
import '../../../providers/plan_catalog_provider.dart';
import '../../../providers/promo_provider.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/dialogs.dart';
import '../../../widgets/animated_list_item.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/record_card.dart';
import '../../../widgets/record_list.dart';
import '../console_widgets.dart';
import '../plan_editor_dialog.dart';
import '../promo_editor_dialog.dart';
import '../tier_editor_dialog.dart';

/// The plans, the sign-up offer, and who is on what.
///
/// The catalog is editable here: plans live in `plans/{id}` rather than in the
/// Dart source, so a price or a limit changes without a redeploy.
class PlansSection extends StatefulWidget {
  const PlansSection({super.key});

  @override
  State<PlansSection> createState() => _PlansSectionState();
}

class _PlansSectionState extends State<PlansSection> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<PromoProvider>().load();
      // Idempotent — the app shell already started it, but a hot restart or a
      // late Firebase init can leave the console as the first subscriber.
      context.read<PlanCatalogProvider>().start();
    });
  }

  /// Writes the compiled plans into Firestore the first time.
  ///
  /// Idempotent and non-destructive — [PlanCatalogService.seedIfEmpty] refuses
  /// to touch a catalog that already has documents.
  Future<void> _seed() async {
    final wrote = await context.read<PlanCatalogProvider>().seedIfEmpty();
    if (!mounted) return;
    if (wrote == null) {
      showErrorSnackBar(context, 'Could not publish the built-in plans.');
    } else {
      showSuccessSnackBar(
        context,
        wrote
            ? 'The built-in plans are published. You can change them now.'
            : 'There are plans already. Nothing was changed.',
      );
    }
  }

  int _companiesOn(String planId) => context
      .read<SuperAdminProvider>()
      .companies
      .where((c) => c.plan.planId == planId)
      .length;

  Future<void> _editPlan(PlanDefinition? plan) async {
    final saved = await showTierEditor(
      context,
      plan: plan,
      workspacesOnPlan: plan == null ? 0 : _companiesOn(plan.id),
    );
    // The catalog stream repaints the list on its own; this is only the
    // confirmation that the write landed.
    if (saved && mounted) {
      showSuccessSnackBar(context, plan == null ? 'Plan made' : 'Plan saved');
    }
  }

  Future<void> _deletePlan(PlanDefinition plan) async {
    final onPlan = _companiesOn(plan.id);
    // Captured before the confirmation dialog: reading it afterwards is a
    // context lookup across an async gap.
    final catalog = context.read<PlanCatalogProvider>();
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete ${plan.label}?',
      message: onPlan == 0
          ? 'No company is on this plan. It goes away from the list of plans.'
          : '${companiesInWords(onPlan)} ${onPlan == 1 ? 'is' : 'are'} still '
                'on this plan. If you delete it, '
                '${onPlan == 1 ? 'it gets' : 'they get'} '
                '${PlanCatalog.maxTier.label} and nobody is told, because that '
                'is what a company without a known plan gets. Edit the plan '
                'and archive it instead, unless you want that.',
      confirmLabel: 'Delete plan',
    );
    if (!confirmed) return;
    final ok = await catalog.deletePlan(plan.id);
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Plan deleted');
    } else {
      showErrorSnackBar(context, 'Could not delete the plan.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SuperAdminProvider>();
    final companies = provider.companies;
    final promo = context.watch<PromoProvider>().config ?? const PromoConfig();
    // Watched, not read: this is what makes a plan edit repaint the catalog.
    final catalog = context.watch<PlanCatalogProvider>();
    final plans = catalog.plans;

    final needsDecision = companies
        .where(
          (c) =>
              c.plan.status != PlanStatus.active ||
              c.plan.trialExpired ||
              _isAtLimit(provider, c),
        )
        .toList();
    final unsure = whyUnsure(provider);

    return LayoutBuilder(
      builder: (context, box) {
        final side = ConsolePageList.sideOf(context, box.maxWidth, 1100);
        final columns = RecordList.columnsFor(box.maxWidth - 2 * side);
        final pad = EdgeInsets.symmetric(horizontal: side);

        // Slivers rather than a ListView of eagerly-built children: the
        // previous version laid out a row per company (twice, counting the
        // attention list) on every rebuild.
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: pad,
              sliver: SliverList.list(
                children: [
                  const ConsoleSectionTitle(title: 'Sign-up offer'),
                  _PromoCard(promo: promo),
                  ConsoleSectionTitle(
                    title: 'Plans',
                    trailing: TextButton.icon(
                      onPressed: () => _editPlan(null),
                      icon: const Icon(Icons.add_rounded, size: 20),
                      label: const Text('New plan'),
                    ),
                  ),
                  if (catalog.error case final error?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: ConsoleNote(
                        '$error These are the ones built into this version of '
                        'the app. What you change here will not stay.',
                        icon: Icons.warning_amber_rounded,
                        color: AppTheme.warningColor,
                      ),
                    ),
                ],
              ),
            ),
            SliverPadding(
              padding: pad,
              sliver: _Cards(
                count: plans.length,
                // Three beside each other leave no room for the limits.
                columns: columns.clamp(1, 2),
                card: (context, i) => _PlanCard(
                  index: i,
                  plan: plans[i],
                  companies: companies
                      .where((c) => c.plan.planId == plans[i].id)
                      .length,
                  onEdit: () => _editPlan(plans[i]),
                  onDelete: () => _deletePlan(plans[i]),
                ),
              ),
            ),
            SliverPadding(
              padding: pad,
              sliver: SliverList.list(
                children: [
                  ConsoleNote(
                    'Publish the plans that come with the app, to change them '
                    'here. Plans that are there already stay as they are.',
                    icon: Icons.cloud_upload_rounded,
                    color: AppTheme.infoColor,
                    action: TextButton(
                      onPressed: catalog.busy ? null : _seed,
                      child: const Text('Publish'),
                    ),
                  ),
                  ConsoleSectionTitle(
                    title:
                        'Needs a decision '
                        '(${consoleNumber(needsDecision.length)})',
                    hint:
                        'The plan is not active, the trial is over, or a limit '
                        'is full.',
                  ),
                  // Says "still loading" rather than "all clear" while the
                  // company list is empty — a green all-clear on no data is
                  // worse than silence.
                  if (provider.isLoading && companies.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (provider.errorMessage != null && companies.isEmpty)
                    ConsoleNote(
                      provider.errorMessage!,
                      icon: Icons.error_outline_rounded,
                      color: AppTheme.dangerColor,
                    )
                  else if (needsDecision.isEmpty)
                    ConsoleNote(
                      unsure ??
                          'Nothing to decide. Every company is on an active '
                              'plan and inside its limits.',
                      icon: unsure == null
                          ? Icons.check_circle_rounded
                          : Icons.help_rounded,
                      color: unsure == null
                          ? AppTheme.successColor
                          : AppTheme.infoColor,
                    ),
                ],
              ),
            ),
            SliverPadding(
              padding: pad,
              sliver: _Cards(
                count: needsDecision.length,
                columns: columns,
                card: (context, i) => _CompanyPlanCard(
                  company: needsDecision[i],
                  provider: provider,
                ),
              ),
            ),
            SliverPadding(
              padding: pad,
              sliver: SliverToBoxAdapter(
                child: ConsoleSectionTitle(
                  title: 'All companies (${consoleNumber(companies.length)})',
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 0, side, 22),
              sliver: _Cards(
                count: companies.length,
                columns: columns,
                card: (context, i) =>
                    _CompanyPlanCard(company: companies[i], provider: provider),
              ),
            ),
          ],
        );
      },
    );
  }

  static bool _isAtLimit(SuperAdminProvider provider, CompanyModel company) {
    if (provider.statsFailedFor(company.id)) return false;
    final stats = provider.statsFor(company.id);
    if (stats == null) return false;
    return PlanLimits.checkAll(
      company.plan,
      planUsageOf(stats),
    ).any((r) => r.isBlocked);
  }
}

/// Cards in rows of [columns], built only when they come into view.
class _Cards extends StatelessWidget {
  const _Cards({
    required this.count,
    required this.columns,
    required this.card,
  });

  final int count;
  final int columns;
  final Widget Function(BuildContext context, int index) card;

  @override
  Widget build(BuildContext context) => SliverList.builder(
    itemCount: (count / columns).ceil(),
    itemBuilder: (context, row) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AnimatedListItem(
        index: row,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            for (var i = row * columns; i < (row + 1) * columns; i++)
              Expanded(
                child: i < count ? card(context, i) : const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    ),
  );
}

class _PromoCard extends StatelessWidget {
  const _PromoCard({required this.promo});

  final PromoConfig promo;

  @override
  Widget build(BuildContext context) {
    final progress = promo.progress;
    final quiet = consoleQuiet(context);

    return ConsoleCard(
      title: promo.activeHeadline,
      trailing: IconButton(
        tooltip: 'Edit the offer',
        icon: const Icon(Icons.edit_rounded, size: 20),
        onPressed: () => showPromoEditor(context, promo),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(promo.activeSubtext, style: quiet),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: promo.enabled
                ? const StatusBadge('On', color: AppTheme.successColor)
                : StatusBadge('Off', color: AppTheme.textSec(context)),
          ),
          if (progress != null) ...[
            const SizedBox(height: 10),
            ConsoleMeter(
              label: 'Places taken',
              words:
                  '${consoleNumber(promo.claimedCount)} of '
                  '${consoleNumber(promo.capCount)}',
              fraction: progress,
              color: promo.isFull
                  ? AppTheme.warning(context)
                  : AppTheme.primary(context),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'This number is only a guide. You set it from the number of '
            'companies, and it stops nobody from signing up.',
            style: quiet,
          ),
        ],
      ),
    );
  }
}

/// One plan: its price, who is on it, and what it allows.
class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.companies,
    required this.onEdit,
    required this.onDelete,
    required this.index,
  });

  final PlanDefinition plan;
  final int companies;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final int index;

  @override
  Widget build(BuildContext context) {
    final isDefault = plan.id == PlanCatalog.defaultId;
    final quiet = consoleQuiet(context);

    return RecordCard(
      leading: ToyBlock(
        icon: Icons.sell_rounded,
        color: planBlockPaint(index),
        size: 40,
      ),
      title: plan.label,
      subtitle: priceInWords(plan) ?? 'No price',
      badges: [
        StatusBadge(companiesInWords(companies), color: AppTheme.primaryColor),
        if (isDefault)
          const StatusBadge('Default', color: AppTheme.successColor),
        // Archived plans stay in the list, because companies may still be on
        // them.
        if (plan.archived)
          StatusBadge('Archived', color: AppTheme.textSec(context)),
      ],
      trailing: PopupMenuButton<VoidCallback>(
        tooltip: 'More',
        icon: const Icon(Icons.more_vert_rounded),
        onSelected: (run) => run(),
        itemBuilder: (_) => [
          PopupMenuItem(value: onEdit, child: const Text('Edit plan')),
          PopupMenuItem(
            value: onDelete,
            // The fallback for every plan-less company doc — deleting it would
            // leave byId pointing at nothing.
            enabled: !isDefault,
            child: Text(
              isDefault
                  ? 'This plan cannot be deleted. Companies without a plan of '
                        'their own get it.'
                  : 'Delete plan',
              style: isDefault
                  ? null
                  : TextStyle(color: AppTheme.danger(context)),
            ),
          ),
        ],
      ),
      onTap: onEdit,
      footer: Padding(
        // The card leaves less room on the side of its menu.
        padding: const EdgeInsets.only(right: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (plan.description.isNotEmpty) ...[
              Text(plan.description, style: quiet),
              const SizedBox(height: 14),
            ],
            if (plan.limits.isEmpty)
              Text(
                'No limits',
                style: quiet.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              )
            else
              ConsoleFigures([
                for (final entry in plan.limits.entries)
                  (PlanLimitKeys.labelOf(entry.key), entry.value),
              ]),
            if (plan.lockedFeatures.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(),
              ConsoleRow(
                side: 0,
                leading: Icon(
                  Icons.lock_rounded,
                  size: 20,
                  color: AppTheme.iconMute(context),
                ),
                title: plan.lockedFeatures.length == 1
                    ? '1 feature is locked'
                    : '${plan.lockedFeatures.length} features are locked',
                // By the names the rest of the app gives them, and not by a
                // camelCase id.
                more: ConsoleNames([
                  for (final id in plan.lockedFeatures)
                    FeatureMap.getById(id)?.label ?? id,
                ]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Which plan a company is on, and how much of it is used.
class _CompanyPlanCard extends StatelessWidget {
  const _CompanyPlanCard({required this.company, required this.provider});

  final CompanyModel company;
  final SuperAdminProvider provider;

  @override
  Widget build(BuildContext context) {
    final plan = company.plan;
    final failed = provider.statsFailedFor(company.id);

    return RecordCard(
      leading: LetterBlock(company.displayName),
      title: company.displayName,
      subtitle: switch (plan.trialEndsAt) {
        null => null,
        final day when plan.trialExpired =>
          'The trial ended on ${AppDates.day.format(day)}',
        final day => 'The trial ends on ${AppDates.day.format(day)}',
      },
      badges: planBadges(plan),
      trailing: IconButton(
        tooltip: 'Change the plan',
        icon: const Icon(Icons.edit_rounded, size: 20),
        onPressed: () => showPlanEditor(context, company),
      ),
      footer: Padding(
        // The card leaves less room on the side of its button.
        padding: const EdgeInsets.only(right: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (plan.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(plan.note, style: consoleQuiet(context)),
              ),
            ConsoleLimits(
              plan: plan,
              stats: failed ? null : provider.statsFor(company.id),
              failed: failed,
            ),
          ],
        ),
      ),
    );
  }
}
