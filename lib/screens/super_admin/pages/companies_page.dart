import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/company_plan_model.dart';
import '../../../providers/plan_catalog_provider.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/desk.dart';
import '../../../utils/person_key.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/admin_search_bar.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/record_card.dart';
import '../../../widgets/records.dart';
import '../company/company_actions.dart';
import '../company/company_forms.dart';
import '../company_filters.dart';
import '../console_data.dart';
import '../console_scope.dart';
import '../console_widgets.dart';

export '../company_filters.dart' show CompanyFilter;

/// How a phone puts the companies in order. A table has its headings for that.
enum _Order {
  newest('Newest first'),
  name('Name, A to Z'),
  people('Most people'),
  products('Most products'),
  bills('Most bills'),
  used('Used last');

  const _Order(this.label);

  final String label;
}

/// Every company: to find one, or to do something to many at once.
class CompaniesPage extends StatefulWidget {
  const CompaniesPage({super.key, this.show = CompanyFilter.all, this.planId});

  final CompanyFilter show;

  /// Only the ones on this plan.
  final String? planId;

  @override
  State<CompaniesPage> createState() => _CompaniesPageState();
}

class _CompaniesPageState extends State<CompaniesPage> {
  late final ConsoleData _data = context.console;
  late CompanyFilter _show = widget.show;
  late String? _planId = widget.planId;
  String _query = '';
  _Order _order = _Order.newest;

  /// Null while nobody is choosing. Only what is on the list counts: with
  /// another filter one would stop companies one does not see.
  Set<String>? _chosen;

  Set<String> _chosenOf(List<CompanyModel> shown) => {
    for (final c in shown)
      if (_chosen?.contains(c.id) ?? false) c.id,
  };

  int _count(CompanyModel company, int Function(CompanyStats stats) of) {
    final stats = _data.admin.statsFor(company.id);
    return stats == null || _data.admin.statsFailedFor(company.id)
        ? -1
        : of(stats);
  }

  static int _users(CompanyStats s) => s.usersUnknown ? -1 : s.users;

  List<CompanyModel> _shown() {
    final q = _query.toLowerCase();
    final list = [
      for (final c in _data.admin.companies)
        if (_show.matches(c, _data) &&
            (_planId == null || c.plan.definition.id == _planId) &&
            (q.isEmpty || _finds(c, q)))
          c,
    ];
    final zero = DateTime.fromMillisecondsSinceEpoch(0);
    int by(int Function(CompanyModel c) of, CompanyModel a, CompanyModel b) =>
        of(b).compareTo(of(a));
    switch (_order) {
      case _Order.newest:
        // They come like that.
        break;
      case _Order.name:
        list.sort(
          (a, b) => a.displayName.toLowerCase().compareTo(
            b.displayName.toLowerCase(),
          ),
        );
      case _Order.people:
        list.sort((a, b) => by((c) => _count(c, _users), a, b));
      case _Order.products:
        list.sort((a, b) => by((c) => _count(c, (s) => s.products), a, b));
      case _Order.bills:
        list.sort((a, b) => by((c) => _count(c, (s) => s.invoices), a, b));
      case _Order.used:
        list.sort(
          (a, b) => (_data.people.lastUsed(b).at ?? zero).compareTo(
            _data.people.lastUsed(a).at ?? zero,
          ),
        );
    }
    return list;
  }

  bool _finds(CompanyModel company, String q) {
    final owner = _data.ownerOf(company);
    return [
      company.companyName,
      company.id,
      company.permanentJoinCode,
      // The invitation it came with, as it is sent and as it is stored.
      company.invitation,
      if (company.invitation.isNotEmpty)
        InvitationCode.shown(company.invitation),
      // The list shows who owns it, so that is found as well.
      owner?.name ?? '',
      owner?.email ?? '',
      owner?.phone ?? '',
    ].any((words) => words.toLowerCase().contains(q));
  }

  void _tap(CompanyModel company) {
    final chosen = _chosen;
    if (chosen == null) {
      context.consoleNav.openCompany(company.id);
    } else {
      setState(() => chosen.remove(company.id) || chosen.add(company.id));
    }
  }

  Future<void> _toChosen(
    Future<bool> Function(BuildContext, List<CompanyModel>) work,
  ) async {
    final done = await work(context, [
      for (final c in _shown())
        if (_chosen?.contains(c.id) ?? false) c,
    ]);
    if (done && mounted) setState(() => _chosen = null);
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<SuperAdminProvider>();
    // A plan can get another name.
    context.watch<PlanCatalogProvider>();
    final plansCount = context.plansCount;
    final mayChange = admin.mayChange;
    return ListenableBuilder(
      listenable: _data.people,
      builder: (context, _) {
        final shown = _shown();
        final all = admin.companies.length;
        return ConsoleFrame(
          title: 'Companies',
          subtitle: all == 0
              ? null
              : shown.length == all
              ? companiesInWords(all)
              : '${consoleNumber(shown.length)} of ${companiesInWords(all)}',
          actions: [
            if (mayChange && all > 0)
              ConsoleHeadButton(
                icon: _chosen == null
                    ? Icons.checklist_rounded
                    : Icons.close_rounded,
                label: _chosen == null ? 'Choose several' : 'Stop choosing',
                onPressed: () => setState(
                  () => _chosen = _chosen == null ? <String>{} : null,
                ),
              ),
            if (shown.isNotEmpty)
              ConsoleHeadButton(
                icon: Icons.copy_all_rounded,
                label: 'Copy this list',
                onPressed: () => _copy(shown),
              ),
          ],
          button: mayChange
              ? FloatingActionButton.extended(
                  onPressed: () => showNewCompany(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('New company'),
                )
              : null,
          body: Column(
            children: [
              _tools(context, admin, plansCount),
              if (_chosen != null)
                _ChosenBar(
                  count: _chosenOf(shown).length,
                  onAll: _chosenOf(shown).length == shown.length
                      ? null
                      : () => setState(
                          () => _chosen = {for (final c in shown) c.id},
                        ),
                  onStop: () => _toChosen(stopCompanies),
                  onStart: () => _toChosen(startCompanies),
                  onFeature: () => _toChosen(changeFeatures),
                  onPlan: plansCount ? () => _toChosen(changePlans) : null,
                ),
              Expanded(
                child: ConsoleListState(
                  isLoading: admin.isLoading,
                  error: admin.companiesKnown ? null : admin.companiesError,
                  onRetry: admin.startWatching,
                  isEmpty: shown.isEmpty,
                  emptyIcon: all == 0
                      ? Icons.storefront_rounded
                      : Icons.search_off_rounded,
                  emptyTitle: all == 0 ? 'No companies yet' : 'Nothing found',
                  emptySubtitle: all == 0
                      ? 'Open one for somebody, or invite a shop.'
                      : _query.isNotEmpty
                      ? 'Try fewer letters, an email or a shop code.'
                      : 'No company is like that.',
                  child: _list(context, shown, plansCount),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _tools(
    BuildContext context,
    SuperAdminProvider admin,
    bool plansCount,
  ) {
    final desk = Desk.of(context);
    return ListTools(
      search: AdminSearchBar<void, _Order>(
        hintText: desk ? 'Name, owner, email, code' : 'Search companies',
        onChanged: (q) => setState(() => _query = q),
        sorts: [
          if (!desk)
            for (final o in _Order.values)
              AdminFilter(value: o, label: o.label),
        ],
        selectedSort: _order,
        onSortChanged: (o) => setState(() => _order = o),
      ),
      chips: [
        for (final filter in CompanyFilter.now)
          // Only what there is to find, and the one that is chosen.
          if (filter.index < 2 ||
              filter == _show ||
              admin.companies.any((c) => filter.matches(c, _data)))
            ChoiceChip(
              label: Text(filter.label),
              selected: filter == _show,
              onSelected: (_) => setState(
                () => _show = filter == _show ? CompanyFilter.all : filter,
              ),
            ),
      ],
      end: !plansCount
          ? null
          : PopupMenuButton<String>(
              tooltip: 'Which plan',
              onSelected: (id) =>
                  setState(() => _planId = id.isEmpty ? null : id),
              itemBuilder: (_) => [
                const PopupMenuItem(value: '', child: Text('Every plan')),
                for (final plan in PlanCatalog.all)
                  PopupMenuItem(value: plan.id, child: Text(plan.label)),
              ],
              child: MenuChoice(
                _planId == null
                    ? 'Every plan'
                    : PlanCatalog.byId(_planId!).label,
                icon: Icons.sell_rounded,
              ),
            ),
    );
  }

  Widget _list(
    BuildContext context,
    List<CompanyModel> shown,
    bool plansCount,
  ) {
    final chosen = _chosen;
    return Records<CompanyModel>(
      records: shown,
      idOf: (c) => c.id,
      onOpen: _tap,
      card: (context, c) => _card(context, c),
      columns: [
        if (chosen != null)
          RecordColumn(
            '',
            width: 24,
            cell: (_, c) => Checkbox(
              value: chosen.contains(c.id),
              semanticLabel: 'Choose ${c.displayName}',
              onChanged: (_) => _tap(c),
            ),
          ),
        RecordColumn(
          'Company',
          flex: 3,
          by: (c) => c.displayName.toLowerCase(),
          cell: (_, c) {
            final owner = _data.ownerOf(c);
            return NameCell(
              c.displayName,
              picture: LetterBlock(c.displayName, size: 36),
              line: owner == null
                  ? null
                  : '${owner.name}, ${owner.signInWords}',
            );
          },
        ),
        if (plansCount)
          RecordColumn(
            'Plan',
            width: 104,
            by: (c) => c.plan.label,
            cell: (_, c) => TextCell(c.plan.label),
          ),
        RecordColumn(
          'State',
          width: 118,
          by: (c) => _stateOf(c).$1,
          cell: (_, c) {
            final (words, color) = _stateOf(c);
            return StatusBadge(words, color: color);
          },
        ),
        _figure('People', _users, from: 640),
        _figure('Products', (s) => s.products, from: 760),
        _figure('Bills', (s) => s.invoices, from: 820),
        RecordColumn(
          'Last used',
          width: 112,
          from: 980,
          by: (c) => _data.people.lastUsed(c).at,
          cell: (_, c) => TextCell(lastUsedInWords(_data, c)),
        ),
        RecordColumn(
          'Since',
          width: 92,
          from: 1080,
          by: (c) => c.createdAt,
          cell: (_, c) => TextCell(
            c.createdAt == null ? '' : AppDates.day.format(c.createdAt!),
          ),
        ),
      ],
    );
  }

  RecordColumn<CompanyModel> _figure(
    String title,
    int Function(CompanyStats) of, {
    required double from,
  }) => RecordColumn(
    title,
    width: 70,
    end: true,
    from: from,
    by: (c) {
      final count = _count(c, of);
      return count < 0 ? null : count;
    },
    cell: (_, c) {
      if (_data.admin.statsFor(c.id) == null) return const TextCell('');
      final count = _count(c, of);
      return FigureCell(count < 0 ? '?' : consoleNumber(count), strong: false);
    },
  );

  /// The one thing to know about it: the worst.
  static (String, Color) _stateOf(CompanyModel company) {
    final plan = company.plan;
    if (!company.isActive) {
      return (stateNameOf(company), statusColorOf(company.status));
    }
    if (PlanCatalog.freeForAll) return ('Active', AppTheme.successColor);
    if (plan.status != PlanStatus.active) {
      return (planStateOf(plan), AppTheme.dangerColor);
    }
    if (plan.isUndecided) return ('Trial is over', AppTheme.warningColor);
    if (plan.isOnTrial) return ('On trial', AppTheme.violetColor);
    return ('Active', AppTheme.successColor);
  }

  Widget _card(BuildContext context, CompanyModel company) {
    final chosen = _chosen;
    final owner = _data.ownerOf(company);
    final stats = _data.admin.statsFor(company.id);
    final failed = _data.admin.statsFailedFor(company.id);
    return RecordCard(
      leading: LetterBlock(company.displayName),
      title: company.displayName,
      subtitle: owner?.name,
      badges: companyBadges(company),
      trailing: chosen == null
          ? null
          : Checkbox(
              value: chosen.contains(company.id),
              semanticLabel: 'Choose ${company.displayName}',
              onChanged: (_) => _tap(company),
            ),
      footer: Text(
        failed
            ? 'Could not be counted'
            : stats == null
            ? 'Counting'
            : countsInWords(stats),
        style: consoleQuiet(context),
      ),
      onTap: () => _tap(company),
    );
  }

  Future<void> _copy(List<CompanyModel> companies) => copyRowsAsTsv(
    context,
    headers: [
      'Company',
      'Owner',
      'Email',
      'Phone',
      if (!PlanCatalog.freeForAll) 'Plan',
      'State',
      'People',
      'Products',
      'Bills',
      'Last used',
      'Since',
      'Shop code',
      'Id',
    ],
    rows: [
      for (final c in companies)
        [
          c.displayName,
          _data.ownerOf(c)?.name ?? '',
          _data.ownerOf(c)?.email ?? '',
          _data.ownerOf(c)?.phone ?? '',
          if (!PlanCatalog.freeForAll) c.plan.label,
          _stateOf(c).$1,
          for (final of in [
            _users,
            (CompanyStats s) => s.products,
            (CompanyStats s) => s.invoices,
          ])
            switch (_count(c, of)) {
              < 0 => '?',
              final count => '$count',
            },
          lastUsedInWords(_data, c),
          if (c.createdAt case final day?) AppDates.isoDay.format(day) else '',
          c.permanentJoinCode,
          c.id,
        ],
    ],
  );
}

/// What to do with the ones that are chosen.
class _ChosenBar extends StatelessWidget {
  const _ChosenBar({
    required this.count,
    required this.onAll,
    required this.onStop,
    required this.onStart,
    required this.onFeature,
    required this.onPlan,
  });

  final int count;

  /// Null when all of them are chosen.
  final VoidCallback? onAll;
  final VoidCallback onStop;
  final VoidCallback onStart;
  final VoidCallback onFeature;

  /// Null while no plan counts.
  final VoidCallback? onPlan;

  @override
  Widget build(BuildContext context) {
    final any = count > 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Responsive.horizontalPadding(context),
        0,
        Responsive.horizontalPadding(context),
        8,
      ),
      child: Material(
        color: AppTheme.primaryTint(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              Text(
                any
                    ? '${consoleNumber(count)} chosen'
                    : 'Tap the ones you mean',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: onAll,
                child: const Text('All in this list'),
              ),
              TextButton.icon(
                onPressed: any ? onFeature : null,
                icon: const Icon(Icons.toggle_on_rounded, size: 20),
                label: const Text('A feature'),
              ),
              if (onPlan case final onPlan?)
                TextButton.icon(
                  onPressed: any ? onPlan : null,
                  icon: const Icon(Icons.sell_rounded, size: 20),
                  label: const Text('Change plan'),
                ),
              TextButton.icon(
                onPressed: any ? onStop : null,
                icon: const Icon(Icons.pause_rounded, size: 20),
                label: const Text('Stop'),
              ),
              TextButton.icon(
                onPressed: any ? onStart : null,
                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                label: const Text('Start again'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
