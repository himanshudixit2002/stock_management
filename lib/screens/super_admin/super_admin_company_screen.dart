import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_map.dart';
import '../../config/theme.dart';
import '../../models/company_model.dart';
import '../../models/company_plan_model.dart';
import '../../providers/super_admin_provider.dart';
import '../../services/super_admin_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/admin_search_bar.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/document_sheet.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/shimmer_loading.dart';
import '../orders/widgets/order_kit.dart' show orderNumber;
import 'console_widgets.dart';
import 'inspection_banner.dart';
import 'plan_editor_dialog.dart';

/// One company, in full: what it holds, who is in it, what it is on, and the
/// lifecycle controls.
///
/// Every list here is read-only. A platform admin's write powers are lifecycle
/// only — plan, status, purge — and the security rules enforce that by granting
/// only read and delete under `companies/{id}`.
class SuperAdminCompanyScreen extends StatefulWidget {
  const SuperAdminCompanyScreen({super.key, required this.company});

  final CompanyModel company;

  @override
  State<SuperAdminCompanyScreen> createState() =>
      _SuperAdminCompanyScreenState();
}

class _SuperAdminCompanyScreenState extends State<SuperAdminCompanyScreen>
    with SingleTickerProviderStateMixin {
  static const _tabs = <_TabSpec>[
    _TabSpec('Overview', null),
    _TabSpec('Users', SuperAdminSection.users),
    _TabSpec('Roles', SuperAdminSection.roles),
    _TabSpec('Products', SuperAdminSection.products),
    _TabSpec('Stock changes', SuperAdminSection.transactions),
    _TabSpec('Invoices', SuperAdminSection.invoices),
    _TabSpec('Sales orders', SuperAdminSection.salesOrders),
    _TabSpec('Purchase orders', SuperAdminSection.purchaseOrders),
    _TabSpec('Activity', SuperAdminSection.auditLogs),
    _TabSpec('Features', null),
    _TabSpec('Settings', null),
  ];

  late final TabController _tabController = TabController(
    length: _tabs.length,
    vsync: this,
  );

  /// Captured while the element is still active — see the note in
  /// SuperAdminShell: `dispose()` cannot reach an inherited widget.
  SuperAdminProvider? _provider;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _provider = context.read<SuperAdminProvider>();
  }

  @override
  void initState() {
    super.initState();
    _tabController.addListener(_subscribeToVisibleTab);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<SuperAdminProvider>()
        ..startWatchingCompanyDetail(widget.company.id)
        // The first tab names the owner. The company only knows their id.
        ..watchSection(SuperAdminSection.users);
    });
  }

  /// Opens the stream for the tab being entered.
  ///
  /// The first version subscribed to all eight collections on open and left
  /// them running after the screen was popped; this pays for what is on screen.
  void _subscribeToVisibleTab() {
    if (!mounted) return;
    final section = _tabs[_tabController.index].section;
    if (section == null) return;
    context.read<SuperAdminProvider>().watchSection(section);
  }

  @override
  void dispose() {
    _tabController.removeListener(_subscribeToVisibleTab);
    _tabController.dispose();
    // Without this the detail streams outlived the screen. Scoped to this
    // company: the teardown runs a frame later, by which point another
    // company may already have bound its own streams.
    final provider = _provider;
    final companyId = widget.company.id;
    if (provider != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => provider.stopWatchingCompanyDetail(companyId),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SuperAdminProvider>();

    if (!provider.isSuperAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Company')),
        body: const EmptyStateWidget(
          icon: Icons.lock_rounded,
          title: 'Not available',
          subtitle: 'Only the people who run the platform can open this.',
        ),
      );
    }

    // Prefer the live document over the one the route was given, so a status or
    // plan change made here is reflected without popping the screen.
    final company = provider.companyById(widget.company.id) ?? widget.company;

    return Scaffold(
      appBar: AppBar(
        title: AppBarTitleRow(
          icon: Icons.storefront_rounded,
          color: AppTheme.primaryColor,
          // Whichever of the tabs is open, nobody forgets that it is stopped.
          title: company.isActive
              ? 'Company'
              : '${company.statusLabel} company',
          subtitle: company.displayName,
        ),
        actions: [
          IconButton(
            tooltip: 'Look inside (you cannot change anything)',
            icon: const Icon(Icons.visibility_rounded),
            onPressed: () => _openCompany(context, company),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          // Left-aligned so the first tabs sit where the eye starts and the
          // remaining ones visibly run off the edge; centred, ten tabs give no
          // hint that there is anything past the fold.
          tabAlignment: TabAlignment.start,
          tabs: [for (final tab in _tabs) Tab(text: tab.label)],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _OverviewTab(
            company: company,
            onOpen: () => _openCompany(context, company),
          ),
          _UsersTab(company: company),
          const _RolesTab(),
          const _ProductsTab(),
          const _TransactionsTab(),
          const _InvoicesTab(),
          const _SalesOrdersTab(),
          const _PurchaseOrdersTab(),
          const _AuditTab(),
          const _FeaturesTab(),
          _SettingsTab(company: company),
        ],
      ),
    );
  }

  Future<void> _openCompany(BuildContext context, CompanyModel company) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Look inside ${company.displayName}?',
      message: [
        // The app shows its people nothing else, and so it does here.
        if (!company.isActive)
          'This company is ${company.statusLabel.toLowerCase()}, so you only '
              'see the page that says so.'
        else
          'You see the app as the people of this company see it, without the '
              'buttons to add, change or delete. You can only look: the server '
              'refuses every change from a platform admin.',
        'Your visit is written into the audit log.',
      ].join(' '),
      confirmLabel: 'Look inside',
      icon: Icons.visibility_rounded,
      iconColor: AppTheme.infoColor,
    );
    if (!confirmed || !context.mounted) return;
    // Pop back to the shell first: the tenant app replaces this route stack.
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (!context.mounted) return;
    enterWorkspaceInspection(context, company);
  }
}

class _TabSpec {
  const _TabSpec(this.label, this.section);
  final String label;
  final SuperAdminSection? section;
}

// -----------------------------------------------------------------------------
// Overview
// -----------------------------------------------------------------------------

class _OverviewTab extends StatelessWidget {
  const _OverviewTab({required this.company, required this.onOpen});

  final CompanyModel company;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SuperAdminProvider>();
    final failed = provider.statsFailedFor(company.id);
    final stats = failed
        ? null
        : provider.expandedStatsFor(company.id) ??
              provider.statsFor(company.id);

    return ConsolePageList(
      // On a laptop as wide as the lists on the other tabs.
      maxWidth: 1184,
      children: [
        ConsolePair(
          first: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              _AboutCard(company: company, onOpen: onOpen),
              ConsoleCard(
                title: 'What is in it',
                child: stats == null
                    ? Text(
                        failed ? 'Could not be counted.' : 'Counting…',
                        style: consoleQuiet(context),
                      )
                    : ConsoleFigures([
                        ('Users', stats.usersUnknown ? null : stats.users),
                        ('Roles', stats.roles),
                        ('Products', stats.products),
                        ('Categories', stats.categories),
                        ('Invoices', stats.invoices),
                        ('Sales orders', stats.salesOrders),
                        ('Purchase orders', stats.purchaseOrders),
                        ('Stock changes', stats.transactions),
                        ('Customers', stats.customers),
                        ('Suppliers', stats.vendors),
                        ('Batches', stats.batches),
                        ('Returns', stats.returns),
                        // The other features are counted on their own tab, but a
                        // company's total belongs next to the core figures —
                        // otherwise this card reads as the whole company when it
                        // is only part of it.
                        (
                          'In other features',
                          provider.moduleCounts.isEmpty &&
                                  (provider.moduleCountsLoading ||
                                      provider.moduleCountsError != null)
                              ? null
                              : provider.moduleDocumentTotal,
                        ),
                      ]),
              ),
            ],
          ),
          second: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              _PlanCard(company: company, stats: stats, failed: failed),
              _DangerZone(company: company),
            ],
          ),
        ),
      ],
    );
  }
}

/// Which company it is, who owns it, and the ids people ask for.
class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.company, required this.onOpen});

  final CompanyModel company;
  final VoidCallback onOpen;

  /// Who owns it, from whichever list of users has been read already.
  String? _owner(SuperAdminProvider provider) {
    for (final user in [...provider.companyUsers, ...provider.globalUsers]) {
      if (user['id'] != company.adminUid) continue;
      final name = personNameOf(user);
      final email = (user['email']?.toString() ?? '').trim();
      return [?name, if (email.isNotEmpty && email != name) email].join('\n');
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final owner = _owner(context.watch<SuperAdminProvider>());
    final code = company.permanentJoinCode;
    return ConsoleCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              LetterBlock(company.displayName, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      container: true,
                      header: true,
                      child: Text(
                        company.displayName,
                        style: TextStyle(
                          fontSize: 19,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: [
                        if (company.isActive)
                          StatusBadge(
                            company.statusLabel,
                            color: statusColorOf(company.status),
                          ),
                        ...companyBadges(company),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (company.statusNote.isNotEmpty)
            ConsoleFact('Note', company.statusNote),
          if (owner != null && owner.isNotEmpty) ConsoleFact('Owner', owner),
          ConsoleFact(
            'Since',
            company.createdAt == null
                ? 'Not known'
                : AppDates.dayTime.format(company.createdAt!),
          ),
          if (company.statusChangedAt case final day?)
            ConsoleFact('State changed', AppDates.dayTime.format(day)),
          ConsoleFact(
            'Company code',
            code.isEmpty ? 'None' : code,
            copyAs: code.isEmpty ? null : 'Company code',
          ),
          ConsoleFact('Company id', company.id, copyAs: 'Company id'),
          ConsoleFact(
            'Owner id',
            company.adminUid.isEmpty ? 'None' : company.adminUid,
            copyAs: company.adminUid.isEmpty ? null : 'Owner id',
          ),
          // Inside a company that is stopped there is nothing to see.
          if (company.isActive) ...[
            const SizedBox(height: 14),
            ShimmerButton(
              label: 'Look inside',
              icon: Icons.visibility_rounded,
              onPressed: onOpen,
            ),
          ],
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.company,
    required this.stats,
    required this.failed,
  });

  final CompanyModel company;
  final CompanyStats? stats;

  /// The company could not be counted, so there are no [stats].
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final plan = company.plan;
    return ConsoleCard(
      title: 'Plan',
      trailing: TextButton(
        onPressed: () => showPlanEditor(context, company),
        child: const Text('Change'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Text(
                plan.label,
                style: AppTheme.display(22, color: AppTheme.textPri(context)),
              ),
              StatusBadge(
                CompanyPlan.statusLabel(plan.status),
                color: plan.isActive
                    ? AppTheme.successColor
                    : AppTheme.dangerColor,
              ),
            ],
          ),
          if (plan.definition.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(plan.definition.description, style: consoleQuiet(context)),
          ],
          const SizedBox(height: 8),
          if (plan.startedAt case final day?)
            ConsoleFact('Since', AppDates.day.format(day)),
          if (plan.trialEndsAt case final day?)
            ConsoleFact(
              plan.trialExpired ? 'Trial ended' : 'Trial ends',
              AppDates.day.format(day),
            ),
          if (plan.note.isNotEmpty) ConsoleFact('Note', plan.note),
          if (plan.limitOverrides.isNotEmpty)
            ConsoleFact(
              'Own limits',
              [
                for (final MapEntry(:key, :value)
                    in plan.limitOverrides.entries)
                  '${PlanLimitKeys.labelOf(key)}: '
                      '${value < 0 ? 'no limit' : consoleNumber(value)}',
              ].join('\n'),
            ),
          const SizedBox(height: 6),
          ConsoleLimits(plan: plan, stats: stats, failed: failed),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// List tabs
// -----------------------------------------------------------------------------

/// What a list says about one document, on its card and in the copied table.
class _Entry {
  const _Entry({
    required this.leading,
    required this.title,
    this.facts = const [],
    this.amount,
    this.states = const [],
  });

  final Widget leading;
  final String title;

  /// The first stands under the title, the others as wide as the card.
  final List<String> facts;
  final String? amount;
  final List<(String word, Color color)> states;

  Iterable<String> get words => [
    ...facts,
    ?amount,
    for (final (word, _) in states) word,
  ].where((said) => said.isNotEmpty);
}

/// A searchable, read-only view of one company subcollection.
///
/// Every list tab is this widget with a different projection, so none of them
/// can drift into skipping the loading/empty/error triad or the document sheet.
class _SectionList extends StatefulWidget {
  const _SectionList({
    required this.section,
    required this.one,
    required this.many,
    required this.icon,
    required this.searchFields,
    required this.entryOf,
  });

  final SuperAdminSection section;

  /// `invoice` and `invoices`.
  final String one;
  final String many;
  final IconData icon;

  /// Document keys the search box matches against, beside what the card says.
  final List<String> searchFields;

  final _Entry Function(SuperAdminProvider, Map<String, dynamic>) entryOf;

  @override
  State<_SectionList> createState() => _SectionListState();
}

class _SectionListState extends State<_SectionList> {
  /// How many documents of a kind the provider reads. Users and roles come
  /// whole.
  static const _most = 200;

  String _query = '';

  @override
  void initState() {
    super.initState();
    // Also subscribed by the tab controller listener; watchSection is
    // idempotent, and this covers the tab that is selected on open.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<SuperAdminProvider>().watchSection(widget.section);
      }
    });
  }

  /// `12 invoices`, or that there may be more than the ones that are here.
  String _howMany(int found, int all) {
    final said = howMany(found, widget.one, widget.many);
    final whole = switch (widget.section) {
      SuperAdminSection.users || SuperAdminSection.roles => true,
      _ => all < _most,
    };
    if (whole) return said;
    return _query.isEmpty
        ? 'The newest $said'
        : '$said, among the newest ${consoleNumber(all)}';
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SuperAdminProvider>();
    final q = _query.toLowerCase();
    final all = [
      for (final row in provider.sectionData(widget.section))
        (row, widget.entryOf(provider, row)),
    ];
    final visible = q.isEmpty
        ? all
        : [
            for (final (row, entry) in all)
              if ([
                for (final field in widget.searchFields)
                  row[field]?.toString() ?? '',
                entry.title,
                ...entry.words,
              ].any((words) => words.toLowerCase().contains(q)))
                (row, entry),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSearch<void>(
          hint: 'Search ${widget.many}',
          onChanged: (v) => setState(() => _query = v),
          trailing: [
            ConsoleCopyButton(
              onPressed: () => copyRowsAsTsv(
                context,
                headers: const ['Id', 'Title', 'Detail'],
                rows: [
                  for (final (row, entry) in visible)
                    [
                      row['id']?.toString() ?? '',
                      entry.title,
                      entry.words.join(' · ').replaceAll('\n', ' · '),
                    ],
                ],
              ),
            ),
          ],
        ),
        Expanded(
          child: ConsoleListState(
            isLoading: provider.sectionLoading(widget.section),
            error: provider.sectionError(widget.section),
            isEmpty: visible.isEmpty,
            emptyIcon: widget.icon,
            emptyTitle: all.isEmpty ? 'No ${widget.many}' : 'Nothing found',
            emptySubtitle: all.isEmpty
                ? 'This company has none.'
                : 'Try other words.',
            onRetry: () =>
                context.read<SuperAdminProvider>().retrySection(widget.section),
            child: ConsoleRecords(
              said: _howMany(visible.length, all.length),
              count: visible.length,
              card: (context, i) {
                final (row, entry) = visible[i];
                return ConsoleDocTile(
                  data: row,
                  leading: entry.leading,
                  title: entry.title,
                  subtitle: entry.facts.firstOrNull,
                  below: entry.facts.skip(1).join('\n'),
                  amount: entry.amount,
                  badges: [
                    for (final (word, color) in entry.states)
                      StatusBadge(word, color: color),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// [key] as text, or [fallback] when there is nothing in it.
String _str(Map<String, dynamic> row, String key, [String fallback = '']) {
  final text = (row[key]?.toString() ?? '').trim();
  return text.isEmpty ? fallback : text;
}

/// The day and time of [key], or nothing.
String _when(Map<String, dynamic> row, String key) {
  final value = row[key];
  return value is Timestamp ? AppDates.dayTime.format(value.toDate()) : '';
}

/// The parts that are there, with a comma between them.
String _line(List<String> parts) =>
    parts.where((part) => part.isNotEmpty).join(', ');

/// An amount as the company writes its money.
///
/// Until its settings are here nobody knows the currency, and then there is only
/// the number.
String? _money(SuperAdminProvider provider, Object? amount) {
  if (amount is! num) {
    final said = (amount?.toString() ?? '').trim();
    return said.isEmpty ? null : said;
  }
  if (provider.companySettingsLoading ||
      provider.companySettingsError != null) {
    return Money.number(amount, symbol: Money.fallbackSymbol);
  }
  final billing = provider.companySettings?['billing'];
  return Money.short(
    Money.symbolOrFallback(
      billing is Map ? billing['currencySymbol']?.toString() : null,
    ),
    amount,
  );
}

/// The state of a bill or an order, by the word the company itself is shown.
List<(String, Color)> _stateOf(Map<String, dynamic> row) {
  final stored = _str(row, 'status');
  if (stored.isEmpty) return const [];
  return [
    (
      switch (stored) {
        'partiallyPaid' => 'Part paid',
        'overdue' => 'Late',
        'partial' => 'Some received',
        _ => plainWords(stored),
      },
      switch (stored) {
        'paid' || 'delivered' || 'received' => AppTheme.successColor,
        'overdue' || 'cancelled' => AppTheme.dangerColor,
        'partiallyPaid' || 'partial' => AppTheme.warningColor,
        'draft' => AppTheme.textMuted,
        _ => AppTheme.infoColor,
      },
    ),
  ];
}

class _UsersTab extends StatelessWidget {
  const _UsersTab({required this.company});

  final CompanyModel company;

  @override
  Widget build(BuildContext context) {
    return _SectionList(
      section: SuperAdminSection.users,
      one: 'user',
      many: 'users',
      icon: Icons.people_alt_rounded,
      searchFields: const ['name', 'email', 'id', 'role'],
      entryOf: (_, row) => _Entry(
        leading: LetterBlock(personNameOf(row) ?? ''),
        title: _str(row, 'name', 'No name'),
        facts: [_str(row, 'email', 'No email')],
        states: [
          if (row['id'] == company.adminUid) ('Owner', AppTheme.successColor),
          if (_str(row, 'role').isNotEmpty)
            (plainWords(_str(row, 'role')), AppTheme.primaryColor),
        ],
      ),
    );
  }
}

class _RolesTab extends StatelessWidget {
  const _RolesTab();

  @override
  Widget build(BuildContext context) {
    return _SectionList(
      section: SuperAdminSection.roles,
      one: 'role',
      many: 'roles',
      icon: Icons.badge_rounded,
      searchFields: const ['name', 'id', 'description'],
      entryOf: (_, row) {
        final permissions = row['permissions'];
        final allowed = permissions is Map
            ? permissions.values.where((v) => v == true).length
            : 0;
        return _Entry(
          leading: const ToyBlock(
            icon: Icons.badge_rounded,
            color: AppTheme.violetColor,
            size: 44,
          ),
          title: _str(row, 'name', 'No name'),
          facts: [
            _str(row, 'description', 'No description'),
            'Can do ${howMany(allowed, 'thing', 'things')}',
          ],
          states: [
            if (row['isSystem'] == true) ('Built in', AppTheme.infoColor),
          ],
        );
      },
    );
  }
}

class _ProductsTab extends StatelessWidget {
  const _ProductsTab();

  @override
  Widget build(BuildContext context) {
    return _SectionList(
      section: SuperAdminSection.products,
      one: 'product',
      many: 'products',
      icon: Icons.inventory_2_rounded,
      searchFields: const ['name', 'barcode', 'categoryName', 'id'],
      entryOf: (_, row) {
        final name = _str(row, 'name', 'No name');
        final category = _str(row, 'categoryName');
        final changed = _when(row, 'updatedAt');
        return _Entry(
          leading: ProductAvatar(
            look: ProductLook.named(name, category: category),
          ),
          title: name,
          facts: [
            category.isEmpty ? 'No category' : category,
            if (changed.isNotEmpty) 'Changed $changed',
          ],
          amount: '${_str(row, 'quantity', '0')} ${_str(row, 'unit')}'.trim(),
        );
      },
    );
  }
}

class _TransactionsTab extends StatelessWidget {
  const _TransactionsTab();

  @override
  Widget build(BuildContext context) {
    return _SectionList(
      section: SuperAdminSection.transactions,
      one: 'stock change',
      many: 'stock changes',
      icon: Icons.swap_vert_rounded,
      searchFields: const ['productName', 'type', 'location', 'userName'],
      entryOf: (_, row) {
        final product = _str(row, 'productName');
        final what = plainWords(_str(row, 'type', 'stock change'));
        final place = _str(row, 'location');
        return _Entry(
          leading: ProductAvatar(look: ProductLook.named(product)),
          title: product.isEmpty ? what : product,
          facts: [
            _line([
              if (product.isNotEmpty) what,
              if (place.isNotEmpty) 'at $place',
              'by ${_str(row, 'userName', 'someone not known')}',
            ]),
            _when(row, 'date'),
          ],
          amount: _str(row, 'quantity', '0'),
        );
      },
    );
  }
}

class _InvoicesTab extends StatelessWidget {
  const _InvoicesTab();

  @override
  Widget build(BuildContext context) {
    return _SectionList(
      section: SuperAdminSection.invoices,
      one: 'invoice',
      many: 'invoices',
      icon: Icons.receipt_long_rounded,
      searchFields: const ['invoiceNumber', 'customerName', 'vendorName', 'id'],
      entryOf: (provider, row) {
        final party = _str(row, 'customerName', _str(row, 'vendorName'));
        return _Entry(
          leading: LetterBlock(party),
          title: party.isEmpty ? 'No customer name' : party,
          facts: [
            _str(row, 'invoiceNumber', 'No number'),
            _when(row, 'createdAt'),
          ],
          amount: _money(provider, row['total'] ?? row['grandTotal']),
          states: _stateOf(row),
        );
      },
    );
  }
}

class _SalesOrdersTab extends StatelessWidget {
  const _SalesOrdersTab();

  @override
  Widget build(BuildContext context) {
    return _SectionList(
      section: SuperAdminSection.salesOrders,
      one: 'sales order',
      many: 'sales orders',
      icon: Icons.local_shipping_rounded,
      searchFields: const ['orderNumber', 'customerName', 'status', 'id'],
      entryOf: (provider, row) => _orderEntry(
        provider,
        row,
        kind: 'SO',
        party: _str(row, 'customerName'),
        nobody: 'No customer name',
      ),
    );
  }
}

class _PurchaseOrdersTab extends StatelessWidget {
  const _PurchaseOrdersTab();

  @override
  Widget build(BuildContext context) {
    return _SectionList(
      section: SuperAdminSection.purchaseOrders,
      one: 'purchase order',
      many: 'purchase orders',
      icon: Icons.shopping_cart_rounded,
      searchFields: const ['orderNumber', 'vendorName', 'status', 'id'],
      entryOf: (provider, row) => _orderEntry(
        provider,
        row,
        kind: 'PO',
        party: _str(row, 'vendorName'),
        nobody: 'No supplier name',
      ),
    );
  }
}

_Entry _orderEntry(
  SuperAdminProvider provider,
  Map<String, dynamic> row, {
  required String kind,
  required String party,
  required String nobody,
}) => _Entry(
  leading: LetterBlock(party),
  title: party.isEmpty ? nobody : party,
  facts: [
    // The number the company knows it by. It is made from the id and is not
    // stored, so every order here was only called "Sales order".
    _str(row, 'orderNumber', orderNumber(kind, _str(row, 'id'))),
    _when(row, 'createdAt'),
  ],
  amount: _money(provider, row['totalAmount']),
  states: _stateOf(row),
);

class _AuditTab extends StatelessWidget {
  const _AuditTab();

  @override
  Widget build(BuildContext context) {
    return _SectionList(
      section: SuperAdminSection.auditLogs,
      one: 'change',
      many: 'changes',
      icon: Icons.history_rounded,
      searchFields: const ['action', 'entityType', 'entityName', 'userName'],
      entryOf: (_, row) {
        final done = plainWords(_str(row, 'action', 'something'));
        final kind = plainWords(_str(row, 'entityType'));
        final about = _str(row, 'entityName', kind);
        return _Entry(
          leading: const ToyBlock(
            icon: Icons.history_rounded,
            color: AppTheme.accentColor,
            size: 44,
          ),
          title: about.isEmpty ? done : about,
          facts: [
            _line([
              if (about.isNotEmpty) done,
              'by ${_str(row, 'userName', 'someone not known')}',
            ]),
            _when(row, 'timestamp'),
          ],
          states: [
            if (kind.isNotEmpty && kind != about) (kind, AppTheme.accentColor),
          ],
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Features
// -----------------------------------------------------------------------------

/// Every feature this company has data in, and a read-only browser over any of
/// them.
///
/// Driven by [SuperAdminService.moduleCollections], so a feature added later
/// appears here the moment it is listed — the console cannot fall behind the
/// schema the way the purge list once did.
class _FeaturesTab extends StatefulWidget {
  const _FeaturesTab();

  /// The feature behind a collection, so that it has the name and the picture
  /// it has everywhere else. Most are stored under the id of their feature.
  static FeatureEntry? _featureOf(String collection) => FeatureMap.getById(
    const {
          'commissionPlans': 'commissions',
          'jobWorkOrders': 'jobWork',
        }[collection] ??
        collection,
  );

  static String nameOf(String collection) =>
      _featureOf(collection)?.label ??
      SuperAdminService.collectionNamed(collection)?.label ??
      collection;

  static IconData iconOf(String collection) =>
      _featureOf(collection)?.icon ?? Icons.dataset_rounded;

  @override
  State<_FeaturesTab> createState() => _FeaturesTabState();
}

class _FeaturesTabState extends State<_FeaturesTab> {
  /// Back to the list. The provider forgets the open feature without telling
  /// anybody, so this page has to draw itself again.
  void _close(SuperAdminProvider provider) =>
      setState(provider.closeModuleCollection);

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SuperAdminProvider>();
    final open = provider.browsingCollection;
    if (open != null) {
      return _CollectionBrowser(name: open, onBack: () => _close(provider));
    }

    final counts = provider.moduleCounts;
    final features = SuperAdminService.moduleCollections;
    final used = provider.modulesInUse;
    final unused = [
      for (final feature in features)
        if ((counts[feature.name] ?? 0) == 0) _FeaturesTab.nameOf(feature.name),
    ];

    return ConsoleListState(
      isLoading: provider.moduleCountsLoading && counts.isEmpty,
      error: counts.isEmpty ? provider.moduleCountsError : null,
      isEmpty: false,
      emptyIcon: Icons.extension_rounded,
      emptyTitle: 'No features',
      onRetry: provider.refreshModuleCounts,
      child: ConsolePageList(
        maxWidth: 760,
        children: [
          ConsoleCard(
            title: '${used.length} of ${features.length} other features in use',
            trailing: IconButton(
              tooltip: 'Count again',
              onPressed: provider.moduleCountsLoading
                  ? null
                  : provider.refreshModuleCounts,
              icon: const Icon(Icons.refresh_rounded),
            ),
            child: Text(
              '${howMany(provider.moduleDocumentTotal, 'record', 'records')} '
              'in them. Which features a plan has is set on the Plans page.',
              style: consoleQuiet(context),
            ),
          ),
          if (used.isNotEmpty) ...[
            const ConsoleSectionTitle(title: 'In use'),
            RowPanel(
              children: [
                for (final feature in used)
                  ConsoleRow(
                    leading: ToyBlock(
                      icon: _FeaturesTab.iconOf(feature.name),
                      color: AppTheme.violetColor,
                    ),
                    title: _FeaturesTab.nameOf(feature.name),
                    detail: howMany(
                      counts[feature.name] ?? 0,
                      'record',
                      'records',
                    ),
                    onTap: () => provider.openModuleCollection(feature.name),
                  ),
              ],
            ),
          ],
          if (unused.isNotEmpty) ...[
            const ConsoleSectionTitle(title: 'Never used here'),
            GlassPanel(
              useContentVariant: true,
              padding: const EdgeInsets.all(16),
              child: ConsoleNames(unused),
            ),
          ],
        ],
      ),
    );
  }
}

/// A read-only page over one company subcollection.
class _CollectionBrowser extends StatefulWidget {
  const _CollectionBrowser({required this.name, required this.onBack});

  final String name;
  final VoidCallback onBack;

  @override
  State<_CollectionBrowser> createState() => _CollectionBrowserState();
}

class _CollectionBrowserState extends State<_CollectionBrowser> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SuperAdminProvider>();
    final spec = SuperAdminService.collectionNamed(widget.name);
    final label = _FeaturesTab.nameOf(widget.name);
    final icon = _FeaturesTab.iconOf(widget.name);
    final rows = provider.moduleRows;
    final q = _query.toLowerCase();
    // Searched across whatever the document happens to carry: the browser is
    // generic and has no schema to name fields from.
    final visible = q.isEmpty
        ? rows
        : rows
              .where(
                (row) => row.values.any(
                  (v) => (v?.toString().toLowerCase() ?? '').contains(q),
                ),
              )
              .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            Responsive.horizontalPadding(context) - 8,
            8,
            Responsive.horizontalPadding(context),
            0,
          ),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back to the features',
                onPressed: widget.onBack,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              Expanded(
                child: AdminSearchBar<void, void>(
                  hintText: 'Search ${label.toLowerCase()}',
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ConsoleListState(
            isLoading: false,
            error: provider.moduleRowsError,
            isEmpty: visible.isEmpty,
            emptyIcon: icon,
            emptyTitle: rows.isEmpty ? 'Nothing here' : 'Nothing found',
            emptySubtitle: rows.isEmpty
                ? 'The newest 200 records show here.'
                : 'Try other words.',
            // Let go of first: the provider does nothing when it is asked for
            // the one that is open already.
            onRetry: () => provider
              ..closeModuleCollection()
              ..openModuleCollection(widget.name),
            child: ConsoleRecords(
              said:
                  '${rows.length < 200 ? '' : 'From the newest 200: '}'
                  '${howMany(visible.length, 'record', 'records')}, saved in '
                  'companies/…/${widget.name}',
              count: visible.length,
              card: (context, i) => ConsoleDocTile(
                data: visible[i],
                leading: ToyBlock(
                  icon: icon,
                  color: AppTheme.violetColor,
                  size: 44,
                ),
                sheetTitle: label,
                title: _titleOf(visible[i]),
                subtitle: _factsOf(visible[i], spec),
                amount: _amountsOf(provider, visible[i]).firstOrNull?.$2,
                below: [
                  for (final (key, amount) in _amountsOf(
                    provider,
                    visible[i],
                  ).skip(1))
                    '${plainWords(key)}: $amount',
                ].join('\n'),
                badges: [
                  for (final (word, color) in _stateOf(visible[i]))
                    StatusBadge(word, color: color),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The most name-like field the document has, falling back to its id.
  ///
  /// Generic by necessity: fifteen collections with fifteen shapes, and a
  /// browser that hard-coded one of them would be wrong for the other fourteen.
  String _titleOf(Map<String, dynamic> row) {
    for (final key in const [
      'name',
      'quoteNumber',
      'shipmentNumber',
      'jobNumber',
      'referenceNumber',
      'registerName',
      'serialNumber',
      'productName',
      'outputProductName',
      'customerName',
      'vendorName',
      'reference',
    ]) {
      final value = _str(row, key);
      if (value.isNotEmpty) return value;
    }
    return _str(row, 'id', 'Record');
  }

  String _factsOf(Map<String, dynamic> row, CompanyCollection? spec) {
    final stamp = spec == null || spec.orderBy.isEmpty
        ? null
        : row[spec.orderBy];
    return _line([
      if (stamp is Timestamp) AppDates.day.format(stamp.toDate()),
      _str(row, 'id'),
    ]);
  }

  /// The biggest first. Most records only have one.
  List<(String key, String amount)> _amountsOf(
    SuperAdminProvider provider,
    Map<String, dynamic> row,
  ) => [
    for (final key in const ['grandTotal', 'total', 'amount'])
      if (_money(provider, row[key]) case final amount?) (key, amount),
  ];
}

// -----------------------------------------------------------------------------
// Settings
// -----------------------------------------------------------------------------

class _SettingsTab extends StatelessWidget {
  const _SettingsTab({required this.company});

  final CompanyModel company;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SuperAdminProvider>();
    final settings = provider.companySettings;

    // A null map used to mean all three of loading, failed, and genuinely
    // absent — so every visit flashed "No settings stored" before the read
    // landed, and a denied read said it permanently.
    if (provider.companySettingsLoading) {
      return const ShimmerLoading(layout: ShimmerLayout.detail);
    }
    if (provider.companySettingsError case final error?) {
      return EmptyStateWidget(
        icon: Icons.cloud_off_rounded,
        title: 'This did not load',
        subtitle: error,
      );
    }
    if (settings == null) {
      return const EmptyStateWidget(
        icon: Icons.tune_rounded,
        title: 'No settings saved',
        subtitle:
            'This company never changed a setting, so it uses the ones '
            'everybody starts with.',
      );
    }

    // Rendered from the raw map rather than a hand-picked handful of keys: the
    // billing model alone carries ~25 fields and grows, and a curated list goes
    // stale silently.
    final keys = settings.keys.toList()..sort();
    return ConsolePageList(
      maxWidth: 760,
      children: [
        ConsoleCard(
          title: howMany(settings.length, 'saved setting', 'saved settings'),
          trailing: TextButton(
            onPressed: () => showDocumentSheet(
              context,
              title: 'Settings',
              subtitle: company.displayName,
              data: settings,
            ),
            child: const Text('See all'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, key) in keys.indexed) ...[
                if (i > 0) const Divider(),
                _Setting(key, settings[key]),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One saved setting by the name it is stored under. Some hold a whole group,
/// the ones of billing for example, and open.
class _Setting extends StatelessWidget {
  const _Setting(this.name, this.value);

  final String name;
  final dynamic value;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    if (value is! Map || value.isEmpty) {
      return ConsoleFact(name, formatDocumentValue(value), stacked: true);
    }
    final names = [for (final key in value.keys) '$key']..sort();
    return ConsoleRow(
      side: 0,
      title: name,
      detail: howMany(value.length, 'setting', 'settings'),
      more: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final key in names)
            ConsoleFact(key, formatDocumentValue(value[key]), stacked: true),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Lifecycle
// -----------------------------------------------------------------------------

class _DangerZone extends StatelessWidget {
  const _DangerZone({required this.company});

  final CompanyModel company;

  /// [note] is stored, and the people of the company read it.
  Future<void> _setStatus(
    BuildContext context,
    CompanyStatus status,
    String note,
  ) async {
    final provider = context.read<SuperAdminProvider>();
    final ok = await provider.setStatus(
      companyId: company.id,
      status: status,
      note: note,
    );
    if (!context.mounted) return;
    if (ok) {
      showSuccessSnackBar(context, switch (status) {
        CompanyStatus.active => 'The company is active again',
        CompanyStatus.suspended => 'The company is stopped',
        CompanyStatus.deleted => 'The company is deleted',
      });
    } else {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'Could not change the company.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final quiet = consoleQuiet(context);
    final (title, words) = switch (company.status) {
      CompanyStatus.active => (
        'Stop or delete',
        'If you stop it, nobody there can save anything new. The app tells its '
            'people that the business is stopped, and why. No data is lost, '
            'and you can start it again.',
      ),
      CompanyStatus.suspended => (
        'Start again or delete',
        'This company is stopped. Nobody there can save anything new, and the '
            'app tells its people why. No data is lost.',
      ),
      CompanyStatus.deleted => (
        'Bring back or delete forever',
        'This company is deleted. Its people are locked out, but the data is '
            'still here, so you can bring it back.',
      ),
    };
    return ConsoleCard(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(words, style: quiet),
          const SizedBox(height: 14),

          if (company.isActive)
            _DangerButton(
              icon: Icons.pause_rounded,
              label: 'Stop this company',
              onPressed: () async {
                final confirmed = await showConfirmDialog(
                  context,
                  title: 'Stop this company?',
                  message:
                      '${company.displayName} will not be able to add or '
                      'change anything until you start it again.',
                  confirmLabel: 'Stop',
                  icon: Icons.pause_rounded,
                );
                if (!confirmed || !context.mounted) return;
                await _setStatus(
                  context,
                  CompanyStatus.suspended,
                  'Suspended by platform admin',
                );
              },
            ),

          if (company.isSuspended)
            OutlinedButton.icon(
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Start it again'),
              onPressed: () => _setStatus(context, CompanyStatus.active, ''),
            ),

          if (!company.isDeleted) ...[
            const SizedBox(height: 10),
            _DangerButton(
              icon: Icons.delete_rounded,
              label: 'Delete this company',
              onPressed: () async {
                final ok = await _confirmByName(
                  context,
                  title: 'Delete this company?',
                  message:
                      '${company.displayName} is marked as deleted, and its '
                      'people are locked out at once. The data stays, and you '
                      'can bring the company back.',
                  confirmLabel: 'Delete',
                );
                if (!ok || !context.mounted) return;
                await _setStatus(
                  context,
                  CompanyStatus.deleted,
                  'Deleted by platform admin',
                );
              },
            ),
          ],

          if (company.isDeleted) ...[
            OutlinedButton.icon(
              icon: const Icon(Icons.restore_from_trash_rounded),
              label: const Text('Bring it back'),
              onPressed: () => _setStatus(context, CompanyStatus.active, ''),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Divider(),
            ),
            Text(
              'Or erase everything in this company forever. There are no '
              'backups, so this cannot be undone.',
              style: quiet.copyWith(
                fontWeight: FontWeight.w600,
                color: AppTheme.danger(context),
              ),
            ),
            const SizedBox(height: 10),
            _DangerButton(
              icon: Icons.delete_forever_rounded,
              label: 'Delete forever',
              onPressed: () => _purge(context),
            ),
          ],
        ],
      ),
    );
  }

  /// What the purge is at. The service names the collection.
  static String _purging(String part, int done) {
    if (part == 'users detached') {
      return 'Taking the users out: ${consoleNumber(done)}';
    }
    final label = SuperAdminService.collectionNamed(part)?.label ?? part;
    return 'Deleting ${label.toLowerCase()}: ${consoleNumber(done)}';
  }

  Future<void> _purge(BuildContext context) async {
    final ok = await _confirmByName(
      context,
      title: 'Delete forever?',
      message:
          'Every product, invoice, order and stock change of '
          '${company.displayName} is erased. There are no backups. This cannot '
          'be undone.',
      confirmLabel: 'Delete forever',
    );
    if (!ok || !context.mounted) return;

    final provider = context.read<SuperAdminProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final progress = ValueNotifier<String>('Starting…');

    // Captured from the dialog's own builder so the dismissal below pops the
    // dialog rather than whatever route happens to be on top. The previous
    // version used positional `navigator.canPop()` guesses, so a hardware back
    // press during the purge popped the company screen and then the console —
    // ejecting the admin from the middle of an irreversible operation.
    BuildContext? dialogContext;

    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          dialogContext = ctx;
          // barrierDismissible alone does not stop the Android back gesture.
          return PopScope(
            canPop: false,
            child: AlertDialog(
              content: Row(
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ValueListenableBuilder<String>(
                      valueListenable: progress,
                      builder: (_, text, _) => Text(text),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    // The service reports progress per collection; a purge on a large tenant
    // takes minutes, and a blind spinner gives no way to tell it apart from a
    // hang.
    final purged = await provider.purgeCompany(
      companyId: company.id,
      onProgress: (part, done) => progress.value = _purging(part, done),
    );

    final ctx = dialogContext;
    if (ctx != null && ctx.mounted) Navigator.of(ctx).pop();
    // Disposed only after the dialog is gone: while it was still listening,
    // a late onProgress callback wrote to a disposed notifier.
    progress.dispose();

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          purged
              ? 'The company is deleted forever'
              : provider.errorMessage ??
                    'Could not delete the company forever.',
        ),
      ),
    );
    // Leave the (now deleted) company screen behind on success.
    if (purged && navigator.canPop()) navigator.pop();
  }

  Future<bool> _confirmByName(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => _TypeTheNameDialog(
        title: title,
        message: message,
        name: company.displayName.trim(),
        confirmLabel: confirmLabel,
      ),
    );
    return sure == true;
  }
}

/// Asks for the name of the company before something is taken away for good. The
/// button stays shut until every letter of it is there.
class _TypeTheNameDialog extends StatefulWidget {
  const _TypeTheNameDialog({
    required this.title,
    required this.message,
    required this.name,
    required this.confirmLabel,
  });

  final String title;
  final String message;
  final String name;
  final String confirmLabel;

  @override
  State<_TypeTheNameDialog> createState() => _TypeTheNameDialogState();
}

class _TypeTheNameDialogState extends State<_TypeTheNameDialog> {
  // Kept here and not beside the call: the dialog is still drawn while it
  // closes, and a controller thrown away too early broke it then.
  final _typed = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final matches = _typed.text.trim() == widget.name;
    return AlertDialog(
      // Scrollable because the field autofocuses: the keyboard always opens
      // over this dialog, and a fixed Column overflowed on every standard phone
      // — on the delete and purge confirmations of all places.
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 440),
      title: Row(
        children: [
          const ToyBlock(
            icon: Icons.delete_forever_rounded,
            color: AppTheme.dangerColor,
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(widget.title)),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          const SizedBox(height: 16),
          const Text('To go on, type the name of the company:'),
          Text(
            widget.name,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: AppTheme.textPri(context),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _typed,
            autofocus: true,
            autocorrect: false,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Name of the company'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.dangerColor,
            foregroundColor: Colors.white,
          ),
          onPressed: matches ? () => Navigator.pop(context, true) : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// A button for what takes something away from a business. Always red.
class _DangerButton extends StatelessWidget {
  const _DangerButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final red = AppTheme.danger(context);
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: red,
        side: BorderSide(color: red.withValues(alpha: 0.5), width: 1.2),
      ),
    );
  }
}
