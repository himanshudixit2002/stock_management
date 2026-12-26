import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../utils/responsive.dart';
import '../../utils/currency.dart';
import '../../config/feature_access.dart';
import '../../config/feature_map.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/company_plan_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/plan_catalog_provider.dart';
import '../../providers/platform_news_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/date_formats.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/brand/toy_elephant.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import 'settings_page_shell.dart';

/// Formats a plan price.
///
/// Deliberately the platform's own currency rather than the tenant's configured
/// one — these are what SmartShelfKart charges, not amounts in the customer's
/// books. Routed through Money so it gets thousands grouping, which raw string
/// interpolation did not.
String _platformPrice(num value) =>
    Money.withSymbol(AppTheme.currencySymbol, value, decimals: 0);

/// What this workspace is on, and exactly which features this user can reach.
///
/// The feature list is derived from [FeatureMap] rather than written out by
/// hand, so it cannot drift from what the app actually offers. Anything the
/// user cannot reach says *why* — whether to ask an admin for permission or to
/// switch a company feature on — because a greyed row with no explanation just
/// prompts a support message.
class PlanFeaturesScreen extends StatelessWidget {
  const PlanFeaturesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final settings = context.watch<SettingsProvider>();
    final billingOn = context.select<BillingSettingsProvider, bool>(
      (b) => b.billingEnabled,
    );

    final permissions = user?.effectivePermissions ?? const <String, bool>{};
    // Watched so a tier the platform admin re-prices or re-caps is reflected
    // here without the tenant restarting the app.
    context.watch<PlanCatalogProvider>();
    final free =
        context.watch<PlatformNewsProvider?>()?.config.freeForAll ??
        PlanCatalog.freeForAll;
    final plan = settings.plan;
    final productCount = context.select<ProductProvider, int>(
      (p) => p.totalProducts,
    );

    final gates = FeatureGateState(
      billing: billingOn,
      barcode: settings.barcodeEnabled,
      vendors: settings.vendorsEnabled,
      pricing: settings.pricingEnabled,
      hiddenFeatures: settings.hiddenFeatures,
    );

    // Every catalogued feature, grouped by category in the app's own order. What we have
    // switched off is not among them: nobody in the shop can do anything about it.
    final there = [
      for (final entry in FeatureMap.all)
        if (!FeatureMap.isSwitchedOff(entry.id, plan)) entry,
    ];
    final grouped = <FeatureCategory, List<FeatureEntry>>{};
    for (final entry in there) {
      grouped.putIfAbsent(entry.category, () => []).add(entry);
    }
    for (final list in grouped.values) {
      list.sort((a, b) => a.label.compareTo(b.label));
    }

    final available = there
        .where(
          (e) =>
              resolveFeatureAccess(e, permissions, gates, plan: plan) ==
              FeatureAccess.available,
        )
        .length;

    final card = free
        ? _FreeCard(plan: plan, available: available, total: there.length)
        : _PlanCard(
            plan: plan,
            productCount: productCount,
            available: available,
            total: there.length,
          );
    final features = [
      Text('One by one', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 2),
      Text(
        'Tap a line to see what is in it.',
        style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
      ),
      const SizedBox(height: 10),
      GlassPanel(
        useContentVariant: true,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusLG),
          child: Column(
            children: [
              for (final (i, category)
                  in FeatureCategory.values
                      .where(grouped.containsKey)
                      .indexed) ...[
                if (i > 0) const Divider(),
                _CategoryBlock(
                  category: category,
                  entries: grouped[category]!,
                  permissions: permissions,
                  gates: gates,
                  plan: plan,
                ),
              ],
            ],
          ),
        ),
      ),
    ];
    final side = Responsive.horizontalPadding(context);

    return PageScaffold(
      maxWidth: settingsWidth,
      appBar: AppBar(
        title: AppBarTitleRow(
          icon: free ? Icons.redeem_rounded : Icons.workspace_premium_rounded,
          color: AppTheme.infoColor,
          title: free ? 'What you can use' : 'Your plan',
        ),
      ),
      body: SafeArea(
        child: FormSides(
          maxWidth: settingsWidth,
          padding: EdgeInsets.fromLTRB(side, 12, side, 32),
          main: features,
          side: [card],
          narrow: [card, const SizedBox(height: 22), ...features],
        ),
      ),
    );
  }
}

/// While everything is free for everyone: that it is, and what is in it. No plan
/// and no price, because none counts.
class _FreeCard extends StatelessWidget {
  const _FreeCard({
    required this.plan,
    required this.available,
    required this.total,
  });

  final CompanyPlan plan;
  final int available;
  final int total;

  @override
  Widget build(BuildContext context) {
    const soft = TextStyle(
      fontSize: 14,
      height: 1.45,
      color: AppTheme.onGradientMuted,
    );
    // What was agreed with this one shop still holds, so it is said.
    final limits = plan.effectiveLimits;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.peacock,
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Everything here is free.',
                        style: AppTheme.display(24, color: AppTheme.onGradient),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'For everyone, and no card is asked for. If that '
                        'changes one day, we tell you before.',
                        style: soft,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                const ToyElephant(width: 104),
              ],
            ),
            const SizedBox(height: 18),
            Divider(color: Colors.white.withValues(alpha: 0.2)),
            const SizedBox(height: 16),
            _MiniStat(
              label: available == total
                  ? 'features, and you can use them all'
                  : 'features you can use now. The others are free too, but '
                        'switched off in your shop',
              value: available == total ? '$total' : '$available of $total',
            ),
            // They are free as well. So here is the way to them.
            if (available < total) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.onGradient,
                  backgroundColor: AppTheme.peacockDeep,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
                ),
                onPressed: () =>
                    Navigator.pushNamed(context, AppRoutes.settingsFeatures),
                icon: const Icon(Icons.toggle_on_rounded, size: 22),
                label: const Text('Switch more on'),
              ),
            ],
            const SizedBox(height: 14),
            Text(
              limits.isEmpty
                  ? 'No limit on products, orders, bills or people.'
                  : 'Your shop can have at most ${PlanLimitKeys.together(limits)}.',
              style: soft,
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.available,
    required this.total,
    required this.productCount,
  });

  final CompanyPlan plan;
  final int available;
  final int total;

  /// Products currently in this workspace, or null if not loaded yet. Shown
  /// against the cap so a limit is visible before it bites.
  final int? productCount;

  @override
  Widget build(BuildContext context) {
    final price = plan.definition.nominalPrice;
    final offer = plan.definition.promotionalPrice;
    const soft = TextStyle(
      fontSize: 14,
      height: 1.45,
      color: AppTheme.onGradientMuted,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.peacock,
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plan.label,
                        style: AppTheme.display(24, color: AppTheme.onGradient),
                      ),
                      const SizedBox(height: 6),
                      Text(plan.definition.description, style: soft),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                const ToyElephant(width: 104),
              ],
            ),
            if (price != null || offer != null) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (offer == 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.cream,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                      ),
                      child: Text(
                        // Free is what the offer is today. What comes later is
                        // the price beside it, and nobody promised "for ever".
                        'Free for now',
                        style: AppTheme.display(16, color: AppTheme.toyInk),
                      ),
                    )
                  else if (offer != null)
                    Text(
                      '${_platformPrice(offer)} a month',
                      style: AppTheme.display(20, color: AppTheme.onGradient),
                    ),
                  if (price != null)
                    Text(
                      '${_platformPrice(price)} a month',
                      // Struck out only when there is another price beside it.
                      style: offer == null
                          ? AppTheme.display(20, color: AppTheme.onGradient)
                          : soft.copyWith(
                              decoration: TextDecoration.lineThrough,
                              decorationColor: AppTheme.onGradientMuted,
                            ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            Divider(color: Colors.white.withValues(alpha: 0.2)),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _MiniStat(
                    label: 'features you can use',
                    value: '$available of $total',
                  ),
                ),
                if (plan.startedAt case final started?) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: _MiniStat(
                      label: 'started',
                      value: AppDates.day.format(started),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            if (plan.effectiveLimits.isEmpty)
              const Text(
                'No limits on products, orders, bills or people.',
                style: soft,
              )
            else
              // effectiveLimits, not the tier's own: a per-workspace override
              // is the number that actually applies, and showing the tier value
              // would tell someone with extra headroom the wrong figure.
              ...plan.effectiveLimits.entries.map(
                (e) => Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(PlanLimitKeys.labelOf(e.key), style: soft),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        e.key == PlanLimitKeys.products && productCount != null
                            ? '$productCount of ${e.value}'
                            : '${e.value}',
                        style: AppTheme.display(15, color: AppTheme.onGradient),
                      ),
                    ],
                  ),
                ),
              ),
            if (plan.note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(plan.note, style: soft),
            ],
          ],
        ),
      ),
    );
  }
}

/// A figure on the teal card, with what it counts under it.
class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(value, style: AppTheme.display(17, color: AppTheme.onGradient)),
      const SizedBox(height: 2),
      Text(
        label,
        style: const TextStyle(fontSize: 13, color: AppTheme.onGradientMuted),
      ),
    ],
  );
}

class _CategoryBlock extends StatelessWidget {
  const _CategoryBlock({
    required this.category,
    required this.entries,
    required this.permissions,
    required this.gates,
    required this.plan,
  });

  final FeatureCategory category;
  final List<FeatureEntry> entries;
  final Map<String, bool> permissions;
  final FeatureGateState gates;
  final CompanyPlan plan;

  @override
  Widget build(BuildContext context) {
    final meta = FeatureMap.categoryMeta[category];
    final color = FeatureMap.categoryColor(category, context);
    final usable = entries
        .where(
          (e) =>
              resolveFeatureAccess(e, permissions, gates, plan: plan) ==
              FeatureAccess.available,
        )
        .length;

    return ExpansionTile(
      // What is missing is said without a tap. A long list of ticks can wait.
      initiallyExpanded: usable < entries.length,
      tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      leading: ToyBlock(
        icon: meta?.icon ?? Icons.widgets_rounded,
        color: color,
      ),
      title: Text(
        meta?.title ?? category.name,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      subtitle: Text(
        usable == entries.length
            ? 'You can use all ${entries.length}'
            : 'You can use $usable of ${entries.length}',
      ),
      children: [
        for (final e in entries)
          _FeatureRow(
            entry: e,
            access: resolveFeatureAccess(e, permissions, gates, plan: plan),
            gates: gates,
          ),
      ],
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
    required this.entry,
    required this.access,
    required this.gates,
  });

  final FeatureEntry entry;
  final FeatureAccess access;
  final FeatureGateState gates;

  @override
  Widget build(BuildContext context) {
    final available = access == FeatureAccess.available;

    // Name the specific switch that is off, so the fix is obvious.
    final offGate = gates
        .blockedGatesFor(entry)
        .map(FeatureGateState.labelOf)
        .join(', ');

    final reason = switch (access) {
      FeatureAccess.available => null,
      FeatureAccess.needsPermission => 'Ask the owner if you need it',
      FeatureAccess.featureOff =>
        offGate.isEmpty
            ? 'Switched off in What the app shows'
            : '$offGate is switched off for this business',
      // Those are not in the list. It is here for one that goes this very moment.
      FeatureAccess.switchedOff => 'Switched off for now',
      FeatureAccess.needsPlan =>
        'Not in your plan. Ask support to upgrade this business',
    };

    final muted = Theme.of(context).textTheme.bodySmall?.color;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            available
                ? Icons.check_circle_rounded
                : switch (access) {
                    FeatureAccess.featureOff => Icons.toggle_off_rounded,
                    FeatureAccess.needsPlan => Icons.workspace_premium_outlined,
                    _ => Icons.lock_outline_rounded,
                  },
            size: 18,
            color: available ? AppTheme.success(context) : muted,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.label,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: available
                        ? AppTheme.textPri(context)
                        : AppTheme.textSec(context),
                  ),
                ),
                Text(
                  reason ?? entry.subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
