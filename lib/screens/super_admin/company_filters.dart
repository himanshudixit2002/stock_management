import 'package:flutter/material.dart';

import '../../config/plan_limits.dart';
import '../../config/theme.dart';
import '../../models/company_model.dart';
import '../../models/company_plan_model.dart';
import 'console_data.dart';
import 'console_widgets.dart';

/// Which companies to show, and what somebody should look at.
enum CompanyFilter {
  all('All'),
  active('Active'),
  stopped('Stopped'),
  deleted('Deleted'),
  halfDeleted('Half deleted'),
  trial('On trial'),
  trialOver('Trial is over'),
  pastDue('Past due'),
  cancelled('Plan cancelled'),
  atLimit('At a limit'),
  own('Own settings'),
  noOwner('No owner'),
  quiet('Not used'),
  unused('Empty');

  const CompanyFilter(this.label);

  final String label;

  static const _ofPlans = {trial, trialOver, pastDue, cancelled};

  /// The ones there are now. While everything is free for everyone no plan ends and
  /// none is unpaid.
  static List<CompanyFilter> get now => [
    for (final one in values)
      if (!PlanCatalog.freeForAll || !_ofPlans.contains(one)) one,
  ];

  bool matches(CompanyModel company, ConsoleData data) {
    final plan = company.plan;
    // Nobody works in a deleted one, so nothing else about it matters.
    if (company.isDeleted) {
      return switch (this) {
        all => true,
        deleted => !company.erasing,
        halfDeleted => company.erasing,
        _ => false,
      };
    }
    return switch (this) {
      all => true,
      deleted || halfDeleted => false,
      active => company.isActive,
      stopped => company.isSuspended,
      trial => plan.isOnTrial,
      // With a plan for afterwards it has gone on by itself.
      trialOver => plan.isUndecided,
      pastDue => plan.status == PlanStatus.pastDue,
      cancelled => plan.status == PlanStatus.cancelled,
      atLimit => limitsReached(company, data).isNotEmpty,
      own =>
        plan.featureOverrides.isNotEmpty ||
            plan.limitOverrides.isNotEmpty ||
            plan.aiRupees != null,
      noOwner => data.hasNoOwner(company),
      quiet => isQuiet(company, data),
      unused => isUnused(company, data),
    };
  }

  /// The days after which a company counts as not used any more.
  static const int quietDays = 30;

  /// Nobody of it had the app open for a month. A company that has only just
  /// begun is not quiet yet.
  static bool isQuiet(CompanyModel company, ConsoleData data) {
    final from = DateTime.now().subtract(const Duration(days: quietDays));
    if (company.createdAt?.isAfter(from) ?? false) return false;
    final used = data.people.lastUsed(company);
    return used.isKnown && !(used.at?.isAfter(from) ?? false);
  }

  /// Signed up, and nothing more. One that could not be counted is not one.
  static bool isUnused(CompanyModel company, ConsoleData data) {
    final stats = data.admin.statsFor(company.id);
    return stats != null &&
        !data.admin.statsFailedFor(company.id) &&
        stats.products == 0 &&
        stats.invoices == 0;
  }

  /// Its limits that are full.
  static List<PlanLimitResult> limitsReached(
    CompanyModel company,
    ConsoleData data,
  ) {
    final stats = data.admin.statsFor(company.id);
    if (company.isDeleted ||
        stats == null ||
        data.admin.statsFailedFor(company.id)) {
      return const [];
    }
    return [
      for (final result in PlanLimits.checkAll(
        company.plan,
        planUsageOf(stats),
      ))
        if (result.isBlocked &&
            // What nobody may make at all is not "full".
            (result.limit ?? 0) > 0 &&
            !(result.key == PlanLimitKeys.users && stats.usersUnknown))
          result,
    ];
  }
}

/// One kind of trouble: which companies have it, and what it means.
class Attention {
  const Attention(
    this.filter, {
    required this.title,
    required this.detail,
    required this.icon,
    required this.color,
  });

  final CompanyFilter filter;
  final String title;
  final String detail;
  final IconData icon;
  final Color color;

  /// What to look at now.
  static List<Attention> get now {
    final filters = CompanyFilter.now;
    return [
      for (final one in all)
        if (filters.contains(one.filter)) one,
    ];
  }

  /// The worst first.
  static const all = [
    Attention(
      CompanyFilter.atLimit,
      title: 'At a limit',
      detail: 'They cannot add more until you give them more.',
      icon: Icons.speed_rounded,
      color: AppTheme.dangerColor,
    ),
    Attention(
      CompanyFilter.pastDue,
      title: 'Plan not paid',
      detail: 'They keep the plan until you change it.',
      icon: Icons.credit_card_off_rounded,
      color: AppTheme.dangerColor,
    ),
    Attention(
      CompanyFilter.noOwner,
      title: 'Without an owner',
      detail: 'The owner is gone. Make somebody else the owner.',
      icon: Icons.person_off_rounded,
      color: AppTheme.dangerColor,
    ),
    Attention(
      CompanyFilter.halfDeleted,
      title: 'Half deleted',
      detail: 'Deleting them forever broke off. Finish it.',
      icon: Icons.delete_sweep_rounded,
      color: AppTheme.dangerColor,
    ),
    Attention(
      CompanyFilter.trialOver,
      title: 'Trial is over',
      detail: 'Decide which plan they get now.',
      icon: Icons.hourglass_bottom_rounded,
      color: AppTheme.warningColor,
    ),
    Attention(
      CompanyFilter.cancelled,
      title: 'Plan cancelled',
      detail: 'Look which plan they have now.',
      icon: Icons.cancel_rounded,
      color: AppTheme.warningColor,
    ),
    Attention(
      CompanyFilter.stopped,
      title: 'Stopped',
      detail: 'They can save nothing until you start them again.',
      icon: Icons.pause_rounded,
      color: AppTheme.warningColor,
    ),
    Attention(
      CompanyFilter.deleted,
      title: 'Deleted, but the data is still here',
      detail: 'Bring them back, or delete them forever.',
      icon: Icons.delete_rounded,
      color: AppTheme.warningColor,
    ),
    Attention(
      CompanyFilter.quiet,
      title: 'Not used for a month',
      detail: 'Nobody there has opened the app. Ask how it goes.',
      icon: Icons.bedtime_rounded,
      color: AppTheme.infoColor,
    ),
    Attention(
      CompanyFilter.unused,
      title: 'Empty',
      detail: 'They signed up, but have no products and no bills.',
      icon: Icons.inbox_rounded,
      color: AppTheme.infoColor,
    ),
  ];
}
