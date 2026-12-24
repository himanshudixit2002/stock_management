import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/company_plan_model.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/admin_search_bar.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/record_card.dart';
import '../console_widgets.dart';

/// How the company list is ordered.
enum WorkspaceSort {
  newest('Newest first', 'newest first'),
  name('Name, A to Z', 'by name'),
  users('Most people', 'most people first'),
  products('Most products', 'most products first'),
  invoices('Most bills', 'most bills first');

  const WorkspaceSort(this.label, this.said);

  /// In the menu, which cannot break a line: keep it short.
  final String label;

  /// Over the list: "8 companies, newest first".
  final String said;
}

/// Every company, searchable and sortable, with bulk lifecycle actions.
class WorkspacesSection extends StatefulWidget {
  const WorkspacesSection({super.key});

  @override
  State<WorkspacesSection> createState() => _WorkspacesSectionState();
}

class _WorkspacesSectionState extends State<WorkspacesSection> {
  String _query = '';
  CompanyStatus? _statusFilter;
  String? _planFilter;
  WorkspaceSort _sort = WorkspaceSort.newest;
  final Set<String> _selected = {};

  /// Whether the list is in selection mode.
  ///
  /// Long-press alone was the only way in — undiscoverable, and unreachable
  /// with switch access or a keyboard. The button over the list is the primary
  /// affordance; long-press stays as a shortcut.
  bool _selectMode = false;

  /// True while a bulk lifecycle change is running, so the bar cannot be fired
  /// twice and looks busy rather than frozen.
  bool _bulkBusy = false;

  bool get _selecting => _selectMode || _selected.isNotEmpty;

  List<CompanyModel> _visible(
    SuperAdminProvider provider,
    Map<String, Map<String, dynamic>> people,
  ) {
    final q = _query.toLowerCase();
    final list = provider.companies.where((c) {
      if (_statusFilter != null && c.status != _statusFilter) return false;
      if (_planFilter != null && c.plan.planId != _planFilter) return false;
      if (q.isEmpty) return true;
      final owner = people[c.adminUid];
      return [
        c.companyName,
        c.id,
        c.adminUid,
        c.permanentJoinCode,
        // The card shows who owns it, so that is found as well.
        owner?['name']?.toString() ?? '',
        owner?['email']?.toString() ?? '',
      ].any((words) => words.toLowerCase().contains(q));
    }).toList();

    int statOf(CompanyModel c, int Function(CompanyStats) pick) {
      final stats = provider.statsFor(c.id);
      return stats == null ? -1 : pick(stats);
    }

    switch (_sort) {
      case WorkspaceSort.newest:
        // watchCompanies already returns createdAt desc.
        break;
      case WorkspaceSort.name:
        list.sort(
          (a, b) => a.displayName.toLowerCase().compareTo(
            b.displayName.toLowerCase(),
          ),
        );
      case WorkspaceSort.users:
        list.sort(
          (a, b) =>
              statOf(b, (s) => s.users).compareTo(statOf(a, (s) => s.users)),
        );
      case WorkspaceSort.products:
        list.sort(
          (a, b) => statOf(
            b,
            (s) => s.products,
          ).compareTo(statOf(a, (s) => s.products)),
        );
      case WorkspaceSort.invoices:
        list.sort(
          (a, b) => statOf(
            b,
            (s) => s.invoices,
          ).compareTo(statOf(a, (s) => s.invoices)),
        );
    }
    return list;
  }

  /// Drops selected ids that the current filters have hidden.
  ///
  /// Without this, changing a filter left "3 selected" on screen while the
  /// bulk action operated on companies the admin could no longer see.
  void _reconcileSelection(List<CompanyModel> visible) {
    if (_selected.isEmpty) return;
    final visibleIds = visible.map((c) => c.id).toSet();
    _selected.removeWhere((id) => !visibleIds.contains(id));
  }

  void _toggleSelectMode() => setState(() {
    _selectMode = !_selecting;
    if (!_selectMode) _selected.clear();
  });

  /// `Asha Stores, Cafe Aroma and 7 more`. Whoever is asked sees which ones.
  static String _named(List<String> names) {
    const most = 5;
    if (names.length == 1) return names.first;
    if (names.length <= most) {
      return '${names.take(names.length - 1).join(', ')} and ${names.last}';
    }
    return '${names.take(most).join(', ')} and '
        '${consoleNumber(names.length - most)} more';
  }

  Future<void> _bulkStatus(
    SuperAdminProvider provider,
    CompanyStatus status,
  ) async {
    if (_bulkBusy) return;
    final ids = _selected.toList();
    if (ids.isEmpty) return;
    final start = status == CompanyStatus.active;
    final many = companiesInWords(ids.length);
    final who = _named([
      for (final id in ids) provider.companyById(id)?.displayName ?? id,
    ]);
    final confirmed = await showConfirmDialog(
      context,
      title: start ? 'Start $many again?' : 'Stop $many?',
      message: start
          ? '$who can save new data again at once.'
          : '$who cannot save anything new until you start '
                '${ids.length == 1 ? 'it' : 'them'} again. The app tells the '
                'people there that the business is stopped. No data is lost.',
      confirmLabel: start ? 'Start again' : 'Stop',
      icon: start ? Icons.play_arrow_rounded : Icons.pause_rounded,
      iconColor: start ? AppTheme.successColor : AppTheme.dangerColor,
    );
    if (!confirmed) return;

    setState(() => _bulkBusy = true);
    // What the company reads. It is stored, so its words stay as they are.
    final verb = start ? 'Reactivate' : 'Suspend';
    var failed = 0;
    for (final id in ids) {
      final ok = await provider.setStatus(
        companyId: id,
        status: status,
        note: 'Bulk $verb from the platform console',
      );
      if (!ok) failed++;
    }
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _selectMode = false;
      _bulkBusy = false;
    });
    if (failed == 0) {
      showSuccessSnackBar(
        context,
        start ? '$many started again' : '$many stopped',
      );
    } else {
      showErrorSnackBar(
        context,
        'Could not change ${consoleNumber(failed)} of $many',
      );
    }
  }

  void _copy(SuperAdminProvider provider, List<CompanyModel> visible) {
    // Empty where it is not known. A 0 in a spreadsheet looks like a count.
    String count(CompanyModel company, int? Function(CompanyStats) pick) {
      if (provider.statsFailedFor(company.id)) return '';
      final stats = provider.statsFor(company.id);
      return stats == null ? '' : '${pick(stats) ?? ''}';
    }

    copyRowsAsTsv(
      context,
      headers: const [
        'Company',
        'Id',
        'Status',
        'Plan',
        'Users',
        'Products',
        'Invoices',
        'Created',
      ],
      rows: [
        for (final c in visible)
          [
            c.displayName,
            c.id,
            c.statusLabel,
            c.plan.label,
            count(c, (s) => s.usersUnknown ? null : s.users),
            count(c, (s) => s.products),
            count(c, (s) => s.invoices),
            c.createdAt == null ? '' : AppDates.isoDay.format(c.createdAt!),
          ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SuperAdminProvider>();
    final companies = provider.companies;
    final people = {
      for (final user in provider.globalUsers) '${user['id']}': user,
    };
    final visible = _visible(provider, people);
    _reconcileSelection(visible);
    final choose = _selecting ? 'Done choosing' : 'Choose companies';
    void copy() => _copy(provider, visible);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSearch<WorkspaceSort>(
          hint: 'Search companies',
          wideHint: 'Search by name, owner, company code or id',
          onChanged: (v) => setState(() => _query = v),
          sorts: [
            for (final sort in WorkspaceSort.values)
              AdminFilter(value: sort, label: sort.label),
          ],
          sort: _sort,
          onSort: (v) => setState(() => _sort = v),
          trailing: Responsive.isDesktop(context)
              ? [
                  TextButton.icon(
                    onPressed: _toggleSelectMode,
                    icon: const Icon(Icons.checklist_rounded, size: 20),
                    label: Text(choose),
                  ),
                  ConsoleCopyButton(onPressed: copy),
                ]
              // The field needs the room. In a menu both still have a name.
              : [
                  PopupMenuButton<VoidCallback>(
                    tooltip: 'More',
                    icon: const Icon(Icons.more_vert_rounded),
                    onSelected: (run) => run(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: _toggleSelectMode,
                        child: Text(choose),
                      ),
                      PopupMenuItem(
                        value: copy,
                        child: const Text('Copy this list'),
                      ),
                    ],
                  ),
                ],
          chips: [
            [
              ChoiceChip(
                label: const Text('All'),
                selected: _statusFilter == null,
                onSelected: (_) => setState(() => _statusFilter = null),
              ),
              for (final status in CompanyStatus.values)
                ChoiceChip(
                  label: Text(
                    '${statusNameOf(status)} '
                    '(${companies.where((c) => c.status == status).length})',
                  ),
                  selected: _statusFilter == status,
                  onSelected: (_) => setState(
                    () =>
                        _statusFilter = _statusFilter == status ? null : status,
                  ),
                ),
            ],
            [
              ChoiceChip(
                label: const Text('Any plan'),
                selected: _planFilter == null,
                onSelected: (_) => setState(() => _planFilter = null),
              ),
              for (final plan in PlanCatalog.all)
                ChoiceChip(
                  label: Text(
                    '${plan.label} '
                    '(${companies.where((c) => c.plan.planId == plan.id).length})',
                  ),
                  selected: _planFilter == plan.id,
                  onSelected: (_) => setState(
                    () => _planFilter = _planFilter == plan.id ? null : plan.id,
                  ),
                ),
            ],
          ],
        ),
        if (_selecting)
          _SelectionBar(
            count: _selected.length,
            busy: _bulkBusy,
            onStart: () => _bulkStatus(provider, CompanyStatus.active),
            onStop: () => _bulkStatus(provider, CompanyStatus.suspended),
            onClose: () => setState(() {
              _selected.clear();
              _selectMode = false;
            }),
          ),
        Expanded(
          child: ConsoleListState(
            isLoading: provider.isLoading && companies.isEmpty,
            // The company stream's own error only. provider.errorMessage is the
            // shared *mutation* error, so a failed bulk stop used to blank the
            // entire company list.
            error: companies.isEmpty ? provider.errorMessage : null,
            isEmpty: visible.isEmpty,
            emptyIcon: Icons.storefront_rounded,
            emptyTitle: companies.isEmpty
                ? 'No companies yet'
                : 'Nothing found',
            emptySubtitle: companies.isEmpty
                ? 'They show here as soon as someone signs up.'
                : 'You can search by name, owner, company code or id. Or choose '
                      'another state or plan.',
            onRetry: () => loadCompaniesAgain(provider),
            child: ConsoleRecords(
              said: '${companiesInWords(visible.length)}, ${_sort.said}',
              count: visible.length,
              card: (context, i) => _CompanyCard(
                company: visible[i],
                owner: personNameOf(people[visible[i].adminUid]),
                selected: _selected.contains(visible[i].id),
                selecting: _selecting,
                onToggle: () => setState(() {
                  final id = visible[i].id;
                  _selected.contains(id)
                      ? _selected.remove(id)
                      : _selected.add(id);
                  if (_selected.isNotEmpty) _selectMode = true;
                }),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// How many companies are chosen, and what can be done with all of them.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.count,
    required this.busy,
    required this.onStart,
    required this.onStop,
    required this.onClose,
  });

  final int count;
  final bool busy;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    const room = EdgeInsets.symmetric(horizontal: 8);
    final what = busy
        ? const Padding(
            padding: EdgeInsets.all(13),
            child: SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        : count == 0
        ? null
        // They keep their names on a phone too: these switch businesses off.
        : Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: onStart,
                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                label: const Text('Start again'),
                style: TextButton.styleFrom(padding: room),
              ),
              TextButton.icon(
                onPressed: onStop,
                icon: const Icon(Icons.pause_rounded, size: 20),
                label: const Text('Stop'),
                style: TextButton.styleFrom(
                  padding: room,
                  foregroundColor: AppTheme.danger(context),
                ),
              ),
            ],
          );
    return Padding(
      padding: EdgeInsets.fromLTRB(side, 8, side, 0),
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
        child: LayoutBuilder(
          builder: (context, box) {
            final narrow =
                box.maxWidth < MediaQuery.textScalerOf(context).scale(420);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: room,
                        child: Text(
                          count == 0
                              ? 'Tap the companies you want'
                              : '${consoleNumber(count)} chosen',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ),
                    if (!narrow) ?what,
                    IconButton(
                      tooltip: 'Done choosing',
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: busy ? null : onClose,
                    ),
                  ],
                ),
                if (narrow) ?what,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CompanyCard extends StatefulWidget {
  const _CompanyCard({
    required this.company,
    required this.owner,
    required this.selected,
    required this.selecting,
    required this.onToggle,
  });

  final CompanyModel company;

  /// The name or the mail of whoever owns it, when that is known.
  final String? owner;
  final bool selected;
  final bool selecting;
  final VoidCallback onToggle;

  @override
  State<_CompanyCard> createState() => _CompanyCardState();
}

class _CompanyCardState extends State<_CompanyCard> {
  @override
  void initState() {
    super.initState();
    // Fetched here rather than scheduled from build(): the tile watches the
    // provider, so the old placement re-ran for every visible tile on every
    // notification and was saved from looping only by the provider's dedupe.
    _count();
  }

  @override
  void didUpdateWidget(_CompanyCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.company.id != widget.company.id) _count();
  }

  void _count() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      context.read<SuperAdminProvider>().loadStats(widget.company.id);
    }
  });

  @override
  Widget build(BuildContext context) {
    final company = widget.company;
    final selected = widget.selected;
    // select() so a tile rebuilds only when its own counts change, not on
    // every provider notification across the estate.
    final stats = context.select<SuperAdminProvider, CompanyStats?>(
      (p) => p.statsFailedFor(company.id) ? null : p.statsFor(company.id),
    );
    final failed = context.select<SuperAdminProvider, bool>(
      (p) => p.statsFailedFor(company.id),
    );

    return Semantics(
      selected: widget.selecting ? selected : null,
      // Long-press starts a selection; once one is active a tap extends it, so
      // bulk actions never need a separate "select mode" toggle. A screen
      // reader has the button over the list for it.
      child: GestureDetector(
        excludeFromSemantics: true,
        onLongPress: widget.onToggle,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
            border: selected
                ? Border.all(color: AppTheme.primary(context), width: 2)
                : null,
          ),
          child: RecordCard(
            leading: LetterBlock(company.displayName),
            title: company.displayName,
            subtitle: widget.owner,
            badges: companyBadges(company),
            trailing: !widget.selecting
                ? null
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(
                      selected
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      color: selected
                          ? AppTheme.primary(context)
                          : AppTheme.iconMute(context),
                    ),
                  ),
            footer: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 16,
              children: [
                // A count that could not be read is said to be unknown, not 0:
                // a confident zero here is what hid the rules gap in the first
                // place.
                Text(
                  stats != null
                      ? countsInWords(stats)
                      : failed
                      ? 'Could not be counted'
                      : 'Counting…',
                  style: consoleQuiet(context),
                ),
                if (company.createdAt case final day?)
                  Text(
                    'Since ${AppDates.day.format(day)}',
                    style: consoleQuiet(context),
                  ),
              ],
            ),
            onTap: () => widget.selecting
                ? widget.onToggle()
                : Navigator.pushNamed(
                    context,
                    AppRoutes.superAdminCompany,
                    arguments: company,
                  ),
          ),
        ),
      ),
    );
  }
}
