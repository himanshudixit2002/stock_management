import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/routes.dart';
import '../../models/announcement_model.dart';
import '../../models/company_plan_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/platform_news_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/date_formats.dart';
import '../../widgets/announcement_card.dart';

/// What the people behind the app tell this shop, over everything else on Home:
/// a message, an answer, a plan that ends. Mostly there is nothing, and then it
/// takes no room.
class PlatformNotices extends StatelessWidget {
  const PlatformNotices({super.key});

  /// So many days before a trial ends it is said.
  static const int daysBefore = 7;

  /// What an owner has to know about the plan. Null when all is well, and while
  /// everything is free for everyone: then no plan ends and none is unpaid.
  static Announcement? aboutPlan(CompanyPlan plan, {DateTime? now}) {
    if (PlanCatalog.freeForAll) return null;
    Announcement say(
      String title,
      String text, {
      AnnouncementTone tone = AnnouncementTone.important,
    }) => Announcement(id: 'plan', title: title, text: text, tone: tone);

    final after = plan.afterPlanId.isEmpty
        ? null
        : PlanCatalog.byId(plan.afterPlanId).label;
    if (plan.status == PlanStatus.cancelled) {
      return say(
        'Your plan was cancelled',
        'You have ${plan.label} now. Write to us if that is a mistake.',
      );
    }
    if (plan.status == PlanStatus.pastDue) {
      return say(
        'Your plan is not paid',
        'You keep ${plan.label} for now. Pay it, or write to us.',
      );
    }
    final ends = plan.trialEndsAt;
    if (ends == null) return null;
    final days = AppDates.daysUntil(ends, now: now ?? DateTime.now());
    if (plan.trialExpired) {
      // For a week. After that everybody knows.
      return days < -daysBefore
          ? null
          : say(
              'Your trial is over',
              'You have ${plan.label} now. Write to us for another plan.',
              tone: AnnouncementTone.info,
            );
    }
    return days > daysBefore
        ? null
        : say(
            days <= 0
                ? 'Your trial ends today'
                : 'Your trial ends on ${AppDates.day.format(ends)}',
            after == null
                ? 'You keep ${plan.label} after that.'
                : 'After that you have $after. Write to us if you need more.',
            tone: AnnouncementTone.info,
          );
  }

  @override
  Widget build(BuildContext context) {
    final news = context.watch<PlatformNewsProvider?>();
    if (news == null) return const SizedBox.shrink();
    final plan = context.select<SettingsProvider, CompanyPlan>((s) => s.plan);
    final owner = context.select<AuthProvider, bool>(
      (a) => a.currentUser?.isAdmin ?? false,
    );
    final cards = [
      if (owner)
        if (aboutPlan(plan) case final said?)
          AnnouncementCard(
            message: said,
            action: _Buttons([
              ('Your plan', AppRoutes.planFeatures),
              ('Write to us', AppRoutes.support),
            ]),
          ),
      if (news.newAnswers > 0)
        AnnouncementCard(
          message: Announcement(
            id: 'answer',
            title: news.newAnswers == 1
                ? 'We answered you'
                : 'We answered you, ${news.newAnswers} times',
            text: 'What you wrote, and our answer, are on the Help page.',
            tone: AnnouncementTone.good,
          ),
          onPutAway: news.answersSeen,
          action: _Buttons([('Read it', AppRoutes.help)]),
        ),
      // Three at once would push the shop itself off the page.
      for (final message
          in news.messagesFor(planId: plan.currentId, owner: owner).take(2))
        AnnouncementCard(
          message: message,
          onPutAway: () => news.putAway(message),
        ),
    ];
    if (cards.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: cards,
      ),
    );
  }
}

/// Ways on from a notice, each to a page.
class _Buttons extends StatelessWidget {
  const _Buttons(this.ways);

  final List<(String label, String route)> ways;

  /// The room beside the words of a button.
  static const double _side = 10;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    // Its first word begins where the words over it begin.
    child: Transform.translate(
      offset: const Offset(-_side, 0),
      child: Wrap(
        spacing: 4,
        children: [
          for (final (label, route) in ways)
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: _side),
              ),
              onPressed: () => Navigator.pushNamed(context, route),
              child: Text(label),
            ),
        ],
      ),
    ),
  );
}
