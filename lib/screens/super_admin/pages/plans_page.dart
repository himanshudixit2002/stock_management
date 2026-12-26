import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_map.dart';
import '../../../config/theme.dart';
import '../../../models/company_plan_model.dart';
import '../../../models/promo_config_model.dart';
import '../../../providers/plan_catalog_provider.dart';
import '../../../providers/platform_news_provider.dart';
import '../../../providers/promo_provider.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/dialogs.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/record_card.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import '../plan_forms.dart';

/// The plans side by side, and what people see and get when they sign up.
class PlansPage extends StatefulWidget {
  const PlansPage({super.key});

  @override
  State<PlansPage> createState() => _PlansPageState();
}

class _PlansPageState extends State<PlansPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Somebody else can have changed it since the app was opened.
      context.read<PromoProvider>().load(force: true);
      context.read<PlanCatalogProvider>().start();
    });
  }

  /// Writes the plans that come with the app into the database, once.
  Future<void> _publish() {
    final catalog = context.read<PlanCatalogProvider>();
    return act(
      context,
      (admin) => admin.change(
        (actor) => catalog.seedIfEmpty(actor: actor),
        'Could not publish the plans.',
      ),
      done: 'Published. You can change them now.',
    );
  }

  Future<void> _edit([PlanDefinition? plan]) async {
    final saved = await showPlanForm(context, plan: plan);
    if (saved && mounted) {
      showSuccessSnackBar(context, plan == null ? 'Plan made' : 'Plan saved');
    }
  }

  /// Who has [plan], who gets it by itself, and what they have without it.
  String _whoLosesIt(PlanDefinition plan) {
    final companies = context.read<SuperAdminProvider>().companies;
    final start = context.read<PlatformNewsProvider>().config;
    final offer = context.read<PromoProvider>().config;
    final on = companies.where((c) => c.plan.definition.id == plan.id).length;
    final later = companies
        .where((c) => !c.plan.isOver && c.plan.afterPlanId == plan.id)
        .length;
    final startsWithIt = start.newPlanId == plan.id;
    final afterTrial = start.trialDays > 0 && start.afterPlanId == plan.id;
    final offered = offer?.grantPlanId == plan.id;
    final used = on > 0 || later > 0 || startsWithIt || afterTrial || offered;
    return [
      if (on == 0)
        'No company is on this plan now.'
      else
        '${companiesInWords(on)} ${on == 1 ? 'is' : 'are'} on this plan.',
      if (later > 0)
        '${companiesInWords(later)} ${later == 1 ? 'gets' : 'get'} it after '
            '${later == 1 ? 'its' : 'their'} trial.',
      if (startsWithIt) 'New shops start with it.',
      if (afterTrial) 'New shops get it after their trial.',
      if (offered) 'The offer for new shops is for it.',
      if (used)
        PlanCatalog.isBuiltIn(plan.id)
            ? 'It came with the app, so they keep it as it was in the '
                  'beginning. What you changed in it is gone, and nobody is told.'
            : 'Without it they get ${PlanCatalog.maxTier.label}, and nobody is '
                  'told.',
      if (used) 'Archive the plan if you only want nobody new on it.',
    ].join(' ');
  }

  Future<void> _delete(PlanDefinition plan) async {
    final catalog = context.read<PlanCatalogProvider>();
    final sure = await showConfirmDialog(
      context,
      title: 'Delete ${plan.label}?',
      message: _whoLosesIt(plan),
      confirmLabel: 'Delete plan',
    );
    if (!sure || !mounted) return;
    await act(
      context,
      (admin) => admin.change(
        (actor) => catalog.deletePlan(plan, actor: actor),
        'Could not delete the plan.',
      ),
      done: 'Plan deleted',
    );
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<SuperAdminProvider>();
    final catalog = context.watch<PlanCatalogProvider>();
    final mayChange = admin.mayChange;
    final plans = catalog.plans;
    // By the plan that counts for them now. Null is not known yet.
    int? on(PlanDefinition plan) => !admin.companiesKnown
        ? null
        : admin.companies.where((c) => c.plan.definition.id == plan.id).length;
    // Changed before they are published, one would be alone in the database.
    final mayEdit = mayChange && catalog.isPublished;
    return ConsoleFrame(
      title: 'Plans',
      subtitle: 'What each costs, allows and locks',
      button: mayEdit
          ? FloatingActionButton(
              tooltip: 'New plan',
              onPressed: _edit,
              child: const Icon(Icons.add_rounded),
            )
          : null,
      body: ConsolePageList(
        children: [
          if (catalog.error case final error?)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ConsoleNote(
                '$error These are the plans that come with the app.',
                icon: Icons.warning_amber_rounded,
                color: AppTheme.warningColor,
              ),
            )
          else if (catalog.loaded && !catalog.isPublished)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ConsoleNote(
                'These are the plans that come with the app. Publish them, and '
                'you can change every one.',
                icon: Icons.cloud_upload_rounded,
                color: AppTheme.primaryColor,
                action: mayChange
                    ? FilledButton(
                        onPressed: catalog.busy ? null : _publish,
                        child: const Text('Publish'),
                      )
                    : null,
              ),
            ),
          LayoutBuilder(
            builder: (context, box) {
              const gap = 12.0;
              final least = MediaQuery.textScalerOf(context).scale(280);
              final columns = ((box.maxWidth + gap) / (least + gap))
                  .floor()
                  .clamp(1, math.max<int>(1, plans.length));
              return Column(
                spacing: gap,
                children: [
                  for (var row = 0; row < plans.length; row += columns)
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: gap,
                        children: [
                          for (var i = row; i < row + columns; i++)
                            Expanded(
                              child: i >= plans.length
                                  ? const SizedBox.shrink()
                                  : _PlanCard(
                                      index: i,
                                      plan: plans[i],
                                      companies: on(plans[i]),
                                      onEdit: mayEdit
                                          ? () => _edit(plans[i])
                                          : null,
                                      // Not before it can say who has it.
                                      onDelete: mayEdit && admin.companiesKnown
                                          ? () => _delete(plans[i])
                                          : null,
                                    ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          ConsolePair(
            first: _OfferCard(mayChange: mayChange),
            second: const _StartCard(),
          ),
        ],
      ),
    );
  }
}

/// One plan: its price, who is on it, what it allows and what it locks.
class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.companies,
    required this.index,
    required this.onEdit,
    required this.onDelete,
  });

  final PlanDefinition plan;

  /// How many have it. Null is not known yet.
  final int? companies;
  final int index;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final isDefault = plan.id == PlanCatalog.defaultId;
    final quiet = consoleQuiet(context);
    final price = plan.nominalPrice;
    final now = plan.promotionalPrice;
    final locked = {
      // One line for a page that took over another one.
      for (final id in plan.lockedFeatures) FeatureMap.nowCalled(id),
    };
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // As high with a button in it as without, so that what is below stands
          // in line from card to card.
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                ToyBlock(
                  icon: Icons.sell_rounded,
                  color: planBlockPaint(index),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    plan.label,
                    style: AppTheme.display(
                      21,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
                if (onDelete != null && !isDefault)
                  IconButton(
                    tooltip: 'Delete plan',
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            price == null ? 'No price' : platformPrice(price),
            style: AppTheme.display(30, color: AppTheme.textPri(context)),
          ),
          Text(
            [
              if (price != null) 'a month',
              if (now == 0)
                'free now'
              else if (now != null)
                '${platformPrice(now)} now',
            ].join(', '),
            style: quiet,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ActionChip(
                label: Text(switch (companies) {
                  null => notKnown,
                  final count => companiesInWords(count),
                }),
                onPressed: () =>
                    context.consoleNav.go(ConsolePage.companies, ask: plan.id),
              ),
              if (isDefault)
                const Tooltip(
                  message: 'A company without a plan of its own has this one',
                  child: StatusBadge('Usual', color: AppTheme.successColor),
                ),
              if (plan.archived)
                StatusBadge('Archived', color: AppTheme.textSec(context)),
            ],
          ),
          if (plan.description.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(plan.description, style: quiet),
          ],
          const Divider(height: 26),
          for (final key in PlanLimitKeys.all)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(PlanLimitKeys.labelOf(key), style: quiet),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    switch (plan.limitFor(key)) {
                      null => 'No limit',
                      final limit when limit < 0 => 'No limit',
                      final limit => consoleNumber(limit),
                    },
                    style: quiet.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: AppTheme.tabular,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ],
              ),
            ),
          const Divider(height: 26),
          if (locked.isEmpty)
            Row(
              children: [
                Icon(
                  Icons.lock_open_rounded,
                  size: 20,
                  color: AppTheme.success(context),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text('Every feature is open', style: quiet)),
              ],
            )
          else
            ConsoleRow(
              side: 0,
              leading: Icon(
                Icons.lock_rounded,
                size: 20,
                color: AppTheme.iconMute(context),
              ),
              title: howMany(
                locked.length,
                'feature is locked',
                'features are locked',
              ),
              more: ConsoleNames([
                for (final id in locked) FeatureMap.getById(id)?.label ?? id,
              ]),
            ),
          const Spacer(),
          if (onEdit != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: OutlinedButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_rounded, size: 18),
                label: const Text('Change'),
              ),
            ),
        ],
      ),
    );
  }
}

/// The offer on the pages to sign up and to sign in.
class _OfferCard extends StatelessWidget {
  const _OfferCard({required this.mayChange});

  final bool mayChange;

  @override
  Widget build(BuildContext context) {
    final offers = context.watch<PromoProvider>();
    if (!offers.loaded || offers.failed) {
      return ConsoleCard(
        title: 'Offer for new shops',
        trailing: offers.failed
            ? TextButton(
                onPressed: () => offers.load(force: true),
                child: const Text('Try again'),
              )
            : null,
        child: Text(
          offers.failed ? 'It did not load.' : 'Loading',
          style: consoleQuiet(context),
        ),
      );
    }
    return _card(context, offers.config ?? const PromoConfig());
  }

  Widget _card(BuildContext context, PromoConfig offer) => ConsoleCard(
    title: 'Offer for new shops',
    trailing: mayChange
        ? TextButton.icon(
            onPressed: () async {
              final saved = await showOfferForm(context, offer);
              if (saved && context.mounted) {
                showSuccessSnackBar(context, 'Offer saved');
              }
            },
            icon: const Icon(Icons.edit_rounded, size: 20),
            label: const Text('Change'),
          )
        : null,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: offer.enabled
              ? const StatusBadge(
                  'New people see it',
                  color: AppTheme.successColor,
                )
              : StatusBadge('Not shown', color: AppTheme.textSec(context)),
        ),
        const SizedBox(height: 10),
        Text(
          offer.activeHeadline,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 2),
        Text(offer.activeSubtext, style: consoleQuiet(context)),
        if (offer.progress case final progress?) ...[
          const SizedBox(height: 10),
          ConsoleMeter(
            label: 'Places taken',
            words:
                '${consoleNumber(offer.claimedCount)} of '
                '${consoleNumber(offer.capCount)}',
            fraction: progress,
            color: offer.isFull
                ? AppTheme.warning(context)
                : AppTheme.primary(context),
          ),
        ],
      ],
    ),
  );
}

/// What a shop gets that signs up now. It is changed under Settings.
class _StartCard extends StatelessWidget {
  const _StartCard();

  @override
  Widget build(BuildContext context) {
    final config = context.watch<PlatformNewsProvider>().config;
    return ConsoleCard(
      title: 'What a new shop gets',
      trailing: TextButton(
        onPressed: () => context.consoleNav.go(ConsolePage.settings),
        child: const Text('To the settings'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConsoleFact('Plan', PlanCatalog.byId(config.newPlanId).label),
          ConsoleFact(
            'Trial',
            config.trialDays == 0
                ? 'None'
                : howMany(config.trialDays, 'day', 'days'),
          ),
          if (config.trialDays > 0)
            ConsoleFact(
              'After that',
              config.afterPlanId.isEmpty
                  ? 'Keeps ${PlanCatalog.byId(config.newPlanId).label}'
                  : PlanCatalog.byId(config.afterPlanId).label,
            ),
          ConsoleFact('Sign-ups', config.signupsOpen ? 'Open' : 'Closed'),
        ],
      ),
    );
  }
}
