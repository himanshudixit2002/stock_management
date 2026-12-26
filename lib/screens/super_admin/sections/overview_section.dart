import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/plan_limits.dart';
import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/company_plan_model.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/date_formats.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/brand/toy_elephant.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/shimmer_loading.dart';
import '../console_widgets.dart';

/// The platform at a glance: how big it is, what it is made of, and what needs
/// attention.
class OverviewSection extends StatelessWidget {
  const OverviewSection({super.key, required this.onOpenWorkspaces});

  final VoidCallback onOpenWorkspaces;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SuperAdminProvider>();
    final companies = provider.companies;

    if (companies.isEmpty) {
      if (provider.isLoading) {
        return const ShimmerLoading(layout: ShimmerLayout.detail);
      }
      // Without the list there is nothing to say. "0 companies" would be wrong.
      if (provider.errorMessage case final message?) {
        return EmptyStateWidget(
          icon: Icons.cloud_off_rounded,
          title: 'This did not load',
          subtitle: message,
          buttonText: 'Try again',
          onButtonPressed: () => loadCompaniesAgain(provider),
        );
      }
    }

    int on(PlanDefinition plan) =>
        companies.where((c) => c.plan.planId == plan.id).length;

    return ConsolePageList(
      children: [
        FadeSlideIn(
          child: _PlatformHero(
            total: companies.length,
            totals: provider.totalsAcrossCompanies,
            counted: provider.statsLoadedCount,
            failed: companies
                .where((c) => provider.statsFailedFor(c.id))
                .length,
            withoutPeople: companies
                .where((c) => provider.statsFor(c.id)?.usersUnknown ?? false)
                .length,
          ),
        ),
        if (provider.errorMessage case final message?) ...[
          const SizedBox(height: 12),
          ConsoleNote(
            message,
            icon: Icons.error_outline_rounded,
            color: AppTheme.dangerColor,
            action: TextButton(
              onPressed: () => loadCompaniesAgain(provider),
              child: const Text('Try again'),
            ),
          ),
        ],
        const SizedBox(height: 12),
        ConsolePair(
          first: ConsoleCard(
            title: 'How the companies are',
            child: ConsoleShares([
              ConsoleShare(
                statusNameOf(CompanyStatus.active),
                companies.where((c) => c.isActive).length,
                paint: AppTheme.leaf,
                ink: AppTheme.success(context),
              ),
              ConsoleShare(
                statusNameOf(CompanyStatus.suspended),
                provider.suspendedCount,
                paint: AppTheme.marigoldDeep,
                ink: AppTheme.warning(context),
              ),
              ConsoleShare(
                statusNameOf(CompanyStatus.deleted),
                provider.deletedCount,
                paint: AppTheme.rani,
                ink: AppTheme.danger(context),
              ),
            ]),
          ),
          second: ConsoleCard(
            title: 'Which plan they are on',
            child: ConsoleShares([
              for (final (i, plan) in PlanCatalog.all.indexed)
                if (!plan.archived || on(plan) > 0)
                  ConsoleShare(
                    plan.label,
                    on(plan),
                    paint: planPaint(context, i),
                  ),
            ]),
          ),
        ),
        ConsolePair(
          first: _Attention(
            alerts: _buildAlerts(provider),
            unsure: whyUnsure(provider),
            onOpen: onOpenWorkspaces,
          ),
          second: _Newest(companies: companies),
        ),
      ],
    );
  }

  /// Alerts computed entirely from data already in memory — no extra queries.
  static List<_Alert> _buildAlerts(SuperAdminProvider provider) {
    final alerts = <_Alert>[];
    final companies = provider.companies;

    if (provider.suspendedCount > 0) {
      alerts.add(
        _Alert(
          icon: Icons.pause_rounded,
          color: AppTheme.warningColor,
          title: 'Stopped',
          detail: 'They cannot save anything new until you start them again.',
          count: provider.suspendedCount,
        ),
      );
    }

    final awaitingPurge = companies.where((c) => c.isDeleted).length;
    if (awaitingPurge > 0) {
      alerts.add(
        _Alert(
          icon: Icons.delete_rounded,
          color: AppTheme.dangerColor,
          title: 'Deleted, but the data is still here',
          detail: 'Bring them back, or delete them forever.',
          count: awaitingPurge,
        ),
      );
    }

    final pastDue = companies
        .where((c) => c.plan.status == PlanStatus.pastDue)
        .length;
    if (pastDue > 0) {
      alerts.add(
        _Alert(
          icon: Icons.credit_card_off_rounded,
          color: AppTheme.dangerColor,
          title: 'Plan past due',
          detail: 'The payment for the plan of these companies is late.',
          count: pastDue,
        ),
      );
    }

    final trialsExpired = companies.where((c) => c.plan.trialExpired).length;
    if (trialsExpired > 0) {
      alerts.add(
        _Alert(
          icon: Icons.hourglass_bottom_rounded,
          color: AppTheme.warningColor,
          title: 'Trial is over',
          detail: 'The last day has passed, and the plan was not changed.',
          count: trialsExpired,
        ),
      );
    }

    // Over-limit needs counts, so it only reports on companies whose stats have
    // loaded. Reporting "0 over limit" while half of them are unmeasured would
    // be worse than saying nothing.
    var overLimit = 0;
    for (final company in companies) {
      final stats = provider.statsFor(company.id);
      if (stats == null) continue;
      final results = PlanLimits.checkAll(company.plan, planUsageOf(stats));
      if (results.any((r) => r.isBlocked)) overLimit++;
    }
    if (overLimit > 0) {
      alerts.add(
        _Alert(
          icon: Icons.speed_rounded,
          color: AppTheme.dangerColor,
          title: 'At a limit of the plan',
          detail: 'One limit or more is full. New entries there are refused.',
          count: overLimit,
        ),
      );
    }

    final empty = companies.where((c) {
      final stats = provider.statsFor(c.id);
      return stats != null &&
          // A company that could not be counted is not an empty one.
          !provider.statsFailedFor(c.id) &&
          stats.products == 0 &&
          stats.invoices == 0;
    }).length;
    if (empty > 0) {
      alerts.add(
        _Alert(
          icon: Icons.inbox_rounded,
          color: AppTheme.infoColor,
          title: 'Never used',
          detail: 'They signed up, but have no products and no bills.',
          count: empty,
        ),
      );
    }

    return alerts;
  }
}

class _Alert {
  const _Alert({
    required this.icon,
    required this.color,
    required this.title,
    required this.detail,
    required this.count,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String detail;
  final int count;
}

/// How many companies there are, and what all of them hold together.
class _PlatformHero extends StatelessWidget {
  const _PlatformHero({
    required this.total,
    required this.totals,
    required this.counted,
    required this.failed,
    required this.withoutPeople,
  });

  final int total;
  final CompanyStats totals;

  /// How many companies the [totals] cover so far.
  final int counted;

  /// How many of them could not be counted at all.
  final int failed;

  /// How many of them did not say how many people they have.
  final int withoutPeople;

  /// Why the totals may be too low.
  String? get _missing {
    if (counted < total) {
      return 'Counted so far: ${consoleNumber(counted)} of '
          '${companiesInWords(total)}.';
    }
    if (failed > 0) {
      return '${companiesInWords(failed)} could not be counted, so there may '
          'be more.';
    }
    if (withoutPeople > 0) {
      return 'The people of ${companiesInWords(withoutPeople)} could not be '
          'counted, so there may be more.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    const quiet = TextStyle(
      fontSize: 14,
      height: 1.4,
      fontWeight: FontWeight.w600,
      color: AppTheme.sceneQuiet,
    );
    // Before the first answer a zero would be a guess.
    final none = counted == 0 && total > 0;
    (String, int?) figure(int count, String one, String many) =>
        (count == 1 && !none ? one : many, none ? null : count);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.peacock,
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: MergeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('On your platform', style: quiet),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              CountUpText(
                                total,
                                formatter: (n) => consoleNumber(n.round()),
                                style: AppTheme.display(
                                  44,
                                  height: 1.15,
                                  color: AppTheme.onGradient,
                                ),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                total == 1 ? 'company' : 'companies',
                                style: quiet.copyWith(
                                  fontSize: 17,
                                  color: AppTheme.onGradient,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                const ToyElephant(width: 92),
              ],
            ),
            const SizedBox(height: 16),
            ConsoleFigures(
              [
                figure(totals.users, 'person', 'people'),
                figure(totals.products, 'product', 'products'),
                figure(totals.invoices, 'bill', 'bills'),
                figure(
                  totals.salesOrders + totals.purchaseOrders,
                  'order',
                  'orders',
                ),
              ],
              size: 20,
              least: 66,
              onScene: true,
            ),
            if (_missing case final missing?) ...[
              const SizedBox(height: 14),
              Text(missing, style: quiet.copyWith(fontSize: 13)),
            ],
          ],
        ),
      ),
    );
  }
}

/// What somebody should look at, one line for each kind of trouble.
class _Attention extends StatelessWidget {
  const _Attention({
    required this.alerts,
    required this.unsure,
    required this.onOpen,
  });

  final List<_Alert> alerts;

  /// See [whyUnsure].
  final String? unsure;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ConsoleSectionTitle(
        title: 'Needs attention',
        trailing: TextButton(
          onPressed: onOpen,
          child: const Text('All companies'),
        ),
      ),
      if (alerts.isEmpty)
        ConsoleNote(
          unsure ??
              'Nothing to do here. Every company is active, inside its plan, '
                  'and in use.',
          icon: unsure == null
              ? Icons.check_circle_rounded
              : Icons.help_rounded,
          color: unsure == null ? AppTheme.successColor : AppTheme.infoColor,
        )
      else
        RowPanel(
          children: [
            for (final alert in alerts)
              ConsoleRow(
                leading: ToyBlock(icon: alert.icon, color: alert.color),
                title: alert.title,
                detail: alert.detail,
                trailing: Text(
                  consoleNumber(alert.count),
                  semanticsLabel: companiesInWords(alert.count),
                  style: AppTheme.display(
                    20,
                    color: AppTheme.adaptiveAccent(context, alert.color),
                  ),
                ),
                onTap: onOpen,
              ),
          ],
        ),
    ],
  );
}

class _Newest extends StatelessWidget {
  const _Newest({required this.companies});

  final List<CompanyModel> companies;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const ConsoleSectionTitle(title: 'Newest companies'),
      if (companies.isEmpty)
        const ConsoleNote(
          'No companies yet. They show here as soon as someone signs up.',
          icon: Icons.storefront_rounded,
          color: AppTheme.infoColor,
        )
      else
        RowPanel(
          children: [
            // watchCompanies already orders by createdAt desc, so the head is
            // newest.
            for (final company in companies.take(5))
              ConsoleRow(
                leading: LetterBlock(company.displayName, size: 40),
                title: company.displayName,
                detail: [
                  company.plan.label,
                  if (company.createdAt case final day?)
                    'since ${AppDates.day.format(day)}'
                  else
                    'start date not known',
                ].join(', '),
                onTap: () => Navigator.pushNamed(
                  context,
                  AppRoutes.superAdminCompany,
                  arguments: company,
                ),
              ),
          ],
        ),
    ],
  );
}
