import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_map.dart';
import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/company_plan_model.dart';
import '../../../models/platform_config_model.dart';
import '../../../providers/plan_catalog_provider.dart';
import '../../../providers/platform_news_provider.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/desk.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/brand/toy_elephant.dart';
import '../company/company_forms.dart';
import '../company_filters.dart';
import '../console_bars.dart';
import '../console_data.dart';
import '../console_parts.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import '../invitation_forms.dart';
import '../platform_claim_card.dart';
import '../platform_log_words.dart';

/// How the platform is today, and what needs a decision.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final ConsoleData _data = context.console;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _data.newestLog.start();
      _data.aiMonth().start();
    });
  }

  bool _counting = false;

  Future<void> _countAgain() async {
    setState(() => _counting = true);
    // Live already, unless it broke off.
    _data.feedback.start();
    await Future.wait([
      _data.admin.reloadAllStats(),
      _data.people.again(),
      _data.aiMonth().again(),
    ]);
    if (mounted) setState(() => _counting = false);
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<SuperAdminProvider>();
    final invites =
        context.watch<PlatformNewsProvider>().config.newShops ==
        NewShops.byInvitation;
    return ConsoleFrame(
      title: 'Your platform',
      subtitle: 'Every company and every person',
      actions: [
        if (invites && admin.mayChange)
          ConsoleHeadButton(
            icon: Icons.confirmation_number_rounded,
            label: 'Invite a shop',
            onPressed: () => showNewInvitation(context),
          ),
        // On a computer it is in the menu beside the page.
        if (!Desk.of(context))
          ConsoleHeadButton(
            icon: Icons.search_rounded,
            label: 'Search',
            onPressed: context.consoleNav.search,
          ),
        ConsoleHeadButton(
          icon: Icons.refresh_rounded,
          label: 'Count again',
          busy: _counting,
          onPressed: _countAgain,
        ),
      ],
      body: ListenableBuilder(
        listenable: Listenable.merge([
          _data.people,
          _data.feedback,
          _data.newestLog,
          _data.aiMonth(),
        ]),
        builder: (context, _) => _page(context, admin),
      ),
    );
  }

  Widget _page(BuildContext context, SuperAdminProvider admin) {
    final companies = admin.companies;
    // Without the list there is nothing to say. "0 companies" would be wrong.
    if (!admin.companiesKnown) {
      return ConsoleListState(
        isLoading: admin.isLoading,
        error: admin.companiesError,
        onRetry: admin.startWatching,
        isEmpty: false,
        emptyIcon: Icons.storefront_rounded,
        emptyTitle: '',
        child: const SizedBox.shrink(),
      );
    }
    final hero = FadeSlideIn(
      child: _Hero(admin: admin, data: _data),
    );
    if (companies.isEmpty) {
      return ConsolePageList(
        children: [
          if (!admin.mayChange) const PlatformClaimCard(),
          ConsolePair(first: hero, second: const _StartHere()),
          _LastDone(data: _data),
        ],
      );
    }
    final attention = _Attention(
      admin: admin,
      data: _data,
      onAgain: _counting ? null : _countAgain,
    );
    final signups = _Signups(companies: companies);
    final shares = _Shares(companies: companies);
    final features = _Features(companies: companies);
    final newest = _Newest(companies: companies);
    final last = _LastDone(data: _data);
    return LayoutBuilder(
      builder: (context, box) => ConsolePageList(
        children: [
          if (!admin.mayChange) const PlatformClaimCard(),
          // Two columns that each go on by themselves. In rows, a short one left
          // a hole beside a long one.
          if (ConsolePair.fits(context, box.maxWidth))
            ConsolePair(
              first: _Column([hero, signups, newest]),
              second: _Column([attention, shares, features, last]),
            )
          else
            _Column([hero, attention, signups, shares, features, newest, last]),
        ],
      ),
    );
  }
}

class _Column extends StatelessWidget {
  const _Column(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: children,
  );
}

/// How many companies there are, and what all of them hold together.
class _Hero extends StatelessWidget {
  const _Hero({required this.admin, required this.data});

  final SuperAdminProvider admin;
  final ConsoleData data;

  /// Why the totals may be too low.
  String? get _missing {
    final companies = admin.companies;
    final counted = admin.statsLoadedCount;
    if (counted < companies.length) {
      return 'Counted so far: ${consoleNumber(counted)} of '
          '${companiesInWords(companies.length)}.';
    }
    final failed = companies.where((c) => admin.statsFailedFor(c.id)).length;
    if (failed > 0) {
      return '${companiesInWords(failed)} could not be counted, so there may '
          'be more.';
    }
    if (data.records.error != null || data.accounts.error != null) {
      return 'It is not known who used the app this week.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final companies = admin.companies;
    final totals = admin.totalsAcrossCompanies;
    // Before the first answer a zero would be a guess.
    final counted = admin.statsLoadedCount > 0 || companies.isEmpty;
    final week = DateTime.now().subtract(const Duration(days: 7));
    final month = DateTime.now().subtract(const Duration(days: 30));
    final people = data.people;
    const quiet = TextStyle(
      fontSize: 14,
      height: 1.4,
      fontWeight: FontWeight.w600,
      color: AppTheme.sceneQuiet,
    );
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
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          CountUpText(
                            companies.length,
                            formatter: (n) => consoleNumber(n.round()),
                            style: AppTheme.display(
                              44,
                              height: 1.15,
                              color: AppTheme.onGradient,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Text(
                            companies.length == 1 ? 'company' : 'companies',
                            style: quiet.copyWith(
                              fontSize: 17,
                              color: AppTheme.onGradient,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                const ToyElephant(width: 104),
              ],
            ),
            const SizedBox(height: 18),
            ConsoleFigures(
              [
                // As the page of the people counts them.
                (
                  'people',
                  data.records.value == null ? null : people.all.length,
                ),
                (
                  'used it this week',
                  !people.isKnown
                      ? null
                      : people.all
                            .where((p) => p.seenAt?.isAfter(week) ?? false)
                            .length,
                ),
                (
                  'new in 30 days',
                  companies
                      .where((c) => c.createdAt?.isAfter(month) ?? false)
                      .length,
                ),
                ('products', counted ? totals.products : null),
                ('bills', counted ? totals.invoices : null),
                (
                  'AI this month',
                  switch (data.aiMonth().value?.total) {
                    null => null,
                    final total => rupees(total),
                  },
                ),
              ],
              size: 21,
              least: 92,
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

/// The first steps on an empty platform.
class _StartHere extends StatelessWidget {
  const _StartHere();

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<PlanCatalogProvider>();
    final published = catalog.isPublished;
    final nav = context.consoleNav;
    final mayChange = context.mayChange;
    final config = context.watch<PlatformNewsProvider>().config;
    final invites = config.newShops == NewShops.byInvitation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSectionTitle(
          title: 'Start here',
          hint: mayChange
              ? 'Nobody has a company yet. This order works well.'
              : 'Nobody has a company yet.',
        ),
        RowPanel(
          children: [
            if (!config.freeForAll)
              ConsoleRow(
                leading: ToyBlock(
                  icon: published ? Icons.check_rounded : Icons.sell_rounded,
                  color: published
                      ? AppTheme.successColor
                      : AppTheme.primaryColor,
                ),
                title: 'Look at the plans',
                detail: !mayChange || !catalog.loaded
                    ? 'What each costs, allows and locks.'
                    : published
                    ? 'They are published, so you can change them.'
                    : 'Publish them first. Then you can change prices and '
                          'limits.',
                onTap: () => nav.go(ConsolePage.plans),
              ),
            ConsoleRow(
              leading: const ToyBlock(
                icon: Icons.tune_rounded,
                color: AppTheme.primaryColor,
              ),
              title: mayChange ? 'Look at the settings' : 'The settings',
              detail: 'Who may come in, what it costs, how people reach you.',
              onTap: () => nav.go(ConsolePage.settings),
            ),
            ConsoleRow(
              leading: const ToyBlock(
                icon: Icons.toggle_on_rounded,
                color: AppTheme.primaryColor,
              ),
              title: mayChange
                  ? 'Say what shops can use'
                  : 'What shops can use',
              detail: 'Every feature has a switch for all shops.',
              onTap: () => nav.go(ConsolePage.features),
            ),
            if (mayChange && invites)
              ConsoleRow(
                leading: const ToyBlock(
                  icon: Icons.confirmation_number_rounded,
                  color: AppTheme.primaryColor,
                ),
                title: 'Invite the first shop',
                detail:
                    'Make a code and send it on WhatsApp. They open their shop '
                    'with it.',
                onTap: () => showNewInvitation(context),
              ),
            if (mayChange)
              ConsoleRow(
                leading: const ToyBlock(
                  icon: Icons.storefront_rounded,
                  color: AppTheme.primaryColor,
                ),
                title: 'Open the first company',
                detail: invites
                    ? 'Here, for somebody. That needs no invitation.'
                    : 'Here, for somebody. Or let them sign up in the app: they '
                          'show up by themselves.',
                onTap: () => showNewCompany(context),
              ),
          ],
        ),
      ],
    );
  }
}

/// What somebody should look at, one line for each kind of trouble.
class _Attention extends StatelessWidget {
  const _Attention({
    required this.admin,
    required this.data,
    required this.onAgain,
  });

  final SuperAdminProvider admin;
  final ConsoleData data;

  /// Null while it is at it.
  final VoidCallback? onAgain;

  @override
  Widget build(BuildContext context) {
    final nav = context.consoleNav;
    final waiting = data.waiting ?? 0;
    final found = [
      for (final one in Attention.now)
        (one, admin.companies.where((c) => one.filter.matches(c, data)).length),
    ].where((f) => f.$2 > 0).toList();
    final unsure = whyUnsure(data);
    final nothing = found.isEmpty && waiting == 0;

    Widget row(
      IconData icon,
      Color color,
      String title,
      String detail,
      int count,
      VoidCallback onTap,
    ) => ConsoleRow(
      leading: ToyBlock(icon: icon, color: color),
      title: title,
      detail: detail,
      trailing: Text(
        consoleNumber(count),
        style: AppTheme.display(
          20,
          color: AppTheme.adaptiveAccent(context, color),
        ),
      ),
      onTap: onTap,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (unsure != null && (nothing || unsure.failed))
          ConsoleNote(
            nothing ? 'Nothing found so far. ${unsure.words}' : unsure.words,
            icon: Icons.help_rounded,
            color: AppTheme.infoColor,
            action: unsure.failed
                ? TextButton(onPressed: onAgain, child: const Text('Try again'))
                : null,
          )
        else if (nothing)
          const ConsoleNote(
            'Nothing needs you. Every company is active, inside its limits, '
            'and in use.',
            icon: Icons.check_circle_rounded,
            color: AppTheme.successColor,
          ),
        if (!nothing)
          RowPanel(
            children: [
              if (waiting > 0)
                row(
                  Icons.forum_rounded,
                  AppTheme.dangerColor,
                  'Waiting for an answer',
                  'Somebody wrote to you from the app.',
                  waiting,
                  () => nav.go(ConsolePage.messages),
                ),
              for (final (one, count) in found)
                row(
                  one.icon,
                  one.color,
                  one.title,
                  one.detail,
                  count,
                  () => nav.go(ConsolePage.companies, ask: one.filter),
                ),
            ],
          ),
      ],
    );
  }
}

/// New companies, week by week.
class _Signups extends StatelessWidget {
  const _Signups({required this.companies});

  final List<CompanyModel> companies;

  static const _weeks = 12;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final monday = DateTime(
      today.year,
      today.month,
      today.day - (today.weekday - 1),
    );
    final bars = <ConsoleBar>[];
    var before = 0;
    for (var i = _weeks - 1; i >= 0; i--) {
      final from = DateTime(monday.year, monday.month, monday.day - 7 * i);
      final to = DateTime(from.year, from.month, from.day + 7);
      final count = companies.where((c) {
        final day = c.createdAt;
        return day != null && !day.isBefore(from) && day.isBefore(to);
      }).length;
      final last = to.subtract(const Duration(days: 1));
      bars.add(
        ConsoleBar(
          value: count,
          tip:
              '${AppDates.shortDay.format(from)} to '
              '${AppDates.shortDay.format(last)}: ${companiesInWords(count)}',
          label: from.month == before ? '' : AppDates.of('MMM').format(from),
        ),
      );
      before = from.month;
    }
    final sum = bars.fold(0, (sum, bar) => sum + bar.value);
    return ConsoleCard(
      title: 'New companies, week by week',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            sum == 0
                ? 'None in the last $_weeks weeks.'
                : '${companiesInWords(sum)} in the last $_weeks weeks.',
            style: consoleQuiet(context),
          ),
          const SizedBox(height: 14),
          ConsoleBars(bars),
        ],
      ),
    );
  }
}

/// What all shops can use, and how many have it another way.
class _Features extends StatelessWidget {
  const _Features({required this.companies});

  final List<CompanyModel> companies;

  @override
  Widget build(BuildContext context) {
    final config = context.watch<PlatformNewsProvider>().config;
    final all = FeatureMap.lockable;
    final off = [
      for (final f in all)
        if (config.offFeatures.contains(f.id)) f.label,
    ];
    final own = companies
        .where((c) => !c.isDeleted && c.plan.featureOverrides.isNotEmpty)
        .length;
    return ConsoleCard(
      title: 'What shops can use',
      trailing: TextButton(
        onPressed: () => context.consoleNav.go(ConsolePage.features),
        child: const Text('To the features'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(
            [
              off.isEmpty
                  ? 'Everything. All ${all.length} features are on.'
                  : '${off.length} of ${all.length} features are switched off '
                        'for all shops:',
              if (!config.aiOn) 'The AI is off.',
              if (own > 0 && off.isEmpty)
                '${howMany(own, 'shop has', 'shops have')} some another way.',
            ].join(' '),
            style: consoleQuiet(context),
          ),
          if (off.isNotEmpty) ConsoleNames(off),
          if (own > 0 && off.isNotEmpty)
            Text(
              '${howMany(own, 'shop has', 'shops have')} some another way.',
              style: consoleQuiet(context),
            ),
        ],
      ),
    );
  }
}

/// How the companies are, and once the plans count which one they are on.
class _Shares extends StatelessWidget {
  const _Shares({required this.companies});

  final List<CompanyModel> companies;

  @override
  Widget build(BuildContext context) {
    // Watched: a plan can get another name on the page beside.
    context.watch<PlanCatalogProvider>();
    int how(CompanyStatus status) =>
        companies.where((c) => c.status == status).length;
    int on(PlanDefinition plan) =>
        companies.where((c) => c.plan.definition.id == plan.id).length;
    final plans = {
      for (final plan in PlanCatalog.all) plan.id: plan,
      // One that is not in the list any more, and still counts for somebody.
      for (final company in companies)
        company.plan.definition.id: company.plan.definition,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        ConsoleCard(
          title: 'How they are',
          child: ConsoleShares([
            ConsoleShare(
              statusNameOf(CompanyStatus.active),
              how(CompanyStatus.active),
              paint: AppTheme.leaf,
              ink: AppTheme.success(context),
            ),
            ConsoleShare(
              statusNameOf(CompanyStatus.suspended),
              how(CompanyStatus.suspended),
              paint: AppTheme.marigoldDeep,
              ink: AppTheme.warning(context),
            ),
            ConsoleShare(
              statusNameOf(CompanyStatus.deleted),
              how(CompanyStatus.deleted),
              paint: AppTheme.rani,
              ink: AppTheme.danger(context),
            ),
          ]),
        ),
        if (context.plansCount)
          ConsoleCard(
            title: 'Which plan they are on',
            child: ConsoleShares([
              for (final (i, plan) in plans.values.indexed)
                if (!plan.archived || on(plan) > 0)
                  ConsoleShare(
                    plan.label,
                    on(plan),
                    paint: planPaint(context, i),
                  ),
            ]),
          ),
      ],
    );
  }
}

class _Newest extends StatelessWidget {
  const _Newest({required this.companies});

  final List<CompanyModel> companies;

  @override
  Widget build(BuildContext context) {
    final nav = context.consoleNav;
    final data = context.console;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSectionTitle(
          title: 'Newest companies',
          trailing: TextButton(
            onPressed: () => nav.go(ConsolePage.companies),
            child: const Text('All companies'),
          ),
        ),
        RowPanel(
          children: [
            // They come newest first.
            for (final company in companies.take(5))
              ConsoleRow(
                leading: LetterBlock(company.displayName, size: 40),
                title: company.displayName,
                detail: [
                  ?data.ownerOf(company)?.name,
                  if (!PlanCatalog.freeForAll) company.plan.label,
                  if (company.createdAt case final day?)
                    'since ${AppDates.day.format(day)}'
                  else
                    'start date not known',
                ].join(', '),
                onTap: () => nav.openCompany(company.id),
              ),
          ],
        ),
      ],
    );
  }
}

/// The last things that were changed here.
class _LastDone extends StatelessWidget {
  const _LastDone({required this.data});

  final ConsoleData data;

  @override
  Widget build(BuildContext context) {
    final log = data.newestLog;
    final lines = [
      for (final line in (log.value ?? const <Map<String, dynamic>>[]).take(5))
        PlatformLogLine(line),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSectionTitle(
          title: 'Done last',
          trailing: TextButton(
            onPressed: () => context.consoleNav.go(ConsolePage.log),
            child: const Text('Whole log'),
          ),
        ),
        if (lines.isEmpty)
          ConsoleNote(
            log.error ??
                (log.loading
                    ? 'Loading'
                    : 'Nothing yet. Whatever is changed here gets a line.'),
            icon: log.error == null
                ? Icons.history_rounded
                : Icons.error_outline_rounded,
            color: log.error == null
                ? AppTheme.infoColor
                : AppTheme.dangerColor,
          )
        else
          RowPanel(
            children: [
              for (final line in lines)
                ConsoleRow(
                  leading: ToyBlock(icon: line.icon, color: line.color),
                  title: line.words,
                  detail: [
                    whoDid(data, line),
                    if (line.at case final at?) AppDates.dayTime.format(at),
                    ?line.trouble,
                  ].join(', '),
                ),
            ],
          ),
      ],
    );
  }
}
