import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/on_open.dart';
import '../../widgets/permission_gate.dart';
import '../../config/theme.dart';
import '../../providers/audit_log_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../models/audit_log_model.dart';
import '../../services/change_book.dart' show ChangeKind;
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/product_look.dart';
import '../../utils/product_words.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/empty_state_widget.dart';

final _newWord = RegExp('([a-z])([A-Z])');

/// `counter_sale` is "Counter sale" and `quantityChange` "Quantity change".
String _plain(String stored) {
  final words = stored
      .replaceAllMapped(_newWord, (m) => '${m[1]} ${m[2]}')
      .replaceAll('_', ' ')
      .trim()
      .toLowerCase();
  if (words.isEmpty) return '';
  return '${words[0].toUpperCase()}${words.substring(1)}';
}

/// The word for what an entry is about.
String _kindName(String stored) => switch (stored.toLowerCase()) {
  'vendor' => 'Supplier',
  'bom' => 'Recipe',
  'assistant' => 'Nova',
  _ => _plain(stored),
};

class AuditLogScreen extends StatefulWidget {
  const AuditLogScreen({super.key});

  @override
  State<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends State<AuditLogScreen> {
  String _selectedEntity = 'All';
  String _searchQuery = '';
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  int _visibleCount = 50;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      setState(() => _visibleCount += 30);
    }
  }

  List<AuditLogModel> _filteredLogs(List<AuditLogModel> all, {int? most}) {
    Iterable<AuditLogModel> result = all;

    if (_selectedEntity != 'All') {
      final filter = _selectedEntity.toLowerCase();
      result = result.where((l) => l.entityType.toLowerCase() == filter);
    }

    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      result = result.where(
        (l) => [
          l.entityName,
          l.action,
          // As it is written on the card, too.
          _done(l),
          _kindName(l.entityType),
          l.userName,
        ].any((words) => words.toLowerCase().contains(q)),
      );
    }

    return result.take(most ?? _visibleCount).toList();
  }

  IconData _actionIcon(String action) {
    final a = action.toLowerCase();
    if (a.contains('create') || a.contains('add')) {
      return Icons.add_circle_rounded;
    }
    if (a.contains('update') || a.contains('edit')) return Icons.edit_rounded;
    if (a.contains('delete') || a.contains('remove')) {
      return Icons.delete_rounded;
    }
    if (a.contains('stock_in') || a.contains('receive')) {
      return Icons.archive_rounded;
    }
    if (a.contains('stock_out') || a.contains('dispatch')) {
      return Icons.unarchive_rounded;
    }
    if (a.contains('transfer')) return Icons.swap_horiz_rounded;
    if (a.contains('damage')) return Icons.report_problem_rounded;
    return Icons.history_rounded;
  }

  Color _actionColor(String action) {
    final a = action.toLowerCase();
    if (a.contains('create') || a.contains('add')) {
      return AppTheme.successColor;
    }
    if (a.contains('delete') || a.contains('remove')) {
      return AppTheme.dangerColor;
    }
    if (a.contains('damage')) return AppTheme.dangerColor;
    if (a.contains('update') || a.contains('edit')) return AppTheme.infoColor;
    if (a.contains('transfer')) return AppTheme.indigoColor;
    return AppTheme.primaryColor;
  }

  /// The heading over the entries of a day.
  String _dayOf(DateTime at) {
    final today = DateUtils.dateOnly(DateTime.now());
    final day = DateUtils.dateOnly(at);
    if (day == today) return 'Today';
    if (day == DateUtils.addDaysToDate(today, -1)) return 'Yesterday';
    return AppDates.day.format(day);
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewAuditLog,
      featureName: 'Who did what',
      child: OnOpen(
        action: _load,
        child: Builder(builder: _buildContent),
      ),
    );
  }

  static void _load(BuildContext context) => context
      .read<AuditLogProvider>()
      .open(context.read<AuthProvider>().currentUser?.companyId ?? '');

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<AuditLogProvider>();
    // In a table all of them at once, or only the first few would be put in
    // order by a click on a heading.
    final desk = Desk.of(context);
    final logs = _filteredLogs(
      provider.logs,
      most: desk ? provider.logs.length : null,
    );
    // Only kinds that are in the log. The fixed choices there were never found
    // anything, four out of six: nothing is stored under those names.
    final kinds = <String, String>{};
    for (final AuditLogModel(entityType: kind) in provider.logs) {
      if (kind.isEmpty) continue;
      kinds.putIfAbsent(kind.toLowerCase(), () => _kindName(kind));
    }
    final side = Responsive.horizontalPadding(context);

    final search = TextField(
      controller: _searchController,
      decoration: InputDecoration(
        hintText: 'Search a product, a person or a change',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  _searchController.clear();
                  setState(() {
                    _searchQuery = '';
                    _visibleCount = 50;
                  });
                },
              )
            : null,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
      ),
      onChanged: (v) => setState(() {
        _searchQuery = v;
        _visibleCount = 50;
      }),
    );
    final chips = [
      // One kind is nothing to choose from.
      if (kinds.length > 1 || _selectedEntity != 'All')
        for (final MapEntry(key: filter, value: label) in {
          'All': 'All',
          ...kinds,
        }.entries)
          ChoiceChip(
            label: Text(label),
            selected: _selectedEntity == filter,
            onSelected: (_) => setState(() {
              _selectedEntity = filter;
              _visibleCount = 50;
            }),
          ),
    ];
    final list =
        provider.isLoading ||
            (!provider.hasLoaded && provider.errorMessage == null)
        ? const ShimmerLoading(layout: ShimmerLayout.listTile)
        : provider.logs.isEmpty && provider.errorMessage != null
        ? EmptyStateWidget(
            icon: Icons.cloud_off_rounded,
            title: 'The audit log did not load',
            subtitle: provider.errorMessage!,
            buttonText: 'Try again',
            onButtonPressed: () => _load(context),
          )
        : logs.isEmpty
        ? EmptyStateWidget(
            icon: Icons.history_rounded,
            title: provider.logs.isEmpty ? 'Nothing yet' : 'Nothing found',
            subtitle: provider.logs.isEmpty
                ? 'Who changed what in this business shows here.'
                : 'Try other words, or choose All.',
          )
        : RefreshIndicator(
            color: AppTheme.primary(context),
            onRefresh: () async {
              final companyId = context
                  .read<AuthProvider>()
                  .currentUser!
                  .companyId;
              context.read<AuditLogProvider>().initialize(companyId: companyId);
            },
            child: desk ? _table(logs) : _cards(logs, side),
          );

    if (desk) {
      return AppScreenScaffold(
        icon: Icons.history_edu_rounded,
        iconColor: AppTheme.indigoColor,
        title: 'Who did what',
        maxWidth: 1440,
        body: Column(
          children: [
            ListTools(search: search, chips: chips),
            Expanded(child: list),
          ],
        ),
      );
    }

    return AppScreenScaffold(
      icon: Icons.history_edu_rounded,
      iconColor: AppTheme.indigoColor,
      title: 'Who did what',
      constrainWidth: false,
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: Responsive.formMaxWidth(context),
          ),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(side, 8, side, 4),
                child: search,
              ),
              if (chips.isNotEmpty)
                SizedBox(
                  width: double.infinity,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: Row(spacing: 8, children: chips),
                  ),
                ),
              Expanded(child: list),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cards(List<AuditLogModel> logs, double side) => ListView.builder(
    controller: _scrollController,
    physics: const AlwaysScrollableScrollPhysics(),
    padding: EdgeInsets.fromLTRB(side, 4, side, 32),
    itemCount: logs.length,
    itemBuilder: (context, i) {
      final day = _dayOf(logs[i].timestamp);
      final tile = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (i == 0 || day != _dayOf(logs[i - 1].timestamp))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(day, style: Theme.of(context).textTheme.titleLarge),
            ),
          _tile(logs[i]),
          const SizedBox(height: 8),
        ],
      );
      // Animate only the first items so long logs stay
      // smooth while scrolling.
      return i < 15 ? AnimatedListItem(index: i, child: tile) : tile;
    },
  );

  Widget _tile(AuditLogModel log) => _AuditLogTile(
    // Else the next entry to stand here would
    // be open in its place.
    key: ValueKey(log.id),
    log: log,
    icon: _actionIcon(log.action),
    color: _actionColor(log.action),
  );

  /// The entries whose details are shown in full.
  final Set<String> _whole = {};

  /// Who did what to which thing, day by day. What is behind an arrow on a phone
  /// has a column of its own.
  Widget _table(List<AuditLogModel> logs) => Records<AuditLogModel>(
    records: logs,
    idOf: (log) => log.id,
    groupOf: (log) => _dayOf(log.timestamp),
    top: 4,
    // Two lines of details are enough to know which one it was.
    onOpen: (log) => setState(
      () =>
          _whole.contains(log.id) ? _whole.remove(log.id) : _whole.add(log.id),
    ),
    card: (_, log) => _tile(log),
    columns: [
      RecordColumn(
        'What',
        flex: 3,
        by: (log) => log.entityName.toLowerCase(),
        cell: (context, log) => NameCell(
          log.entityName.isEmpty
              ? _done(log)
              : _nameOf(log, costs: _seesCosts(context)),
          picture: _picture(
            context,
            log,
            icon: _actionIcon(log.action),
            color: _actionColor(log.action),
            size: 36,
          ),
          line: _kindName(log.entityType),
        ),
      ),
      RecordColumn(
        'Change',
        width: 170,
        by: _done,
        cell: (_, log) => TextCell(_done(log), strong: true),
      ),
      RecordColumn(
        'Details',
        flex: 4,
        from: 700,
        cell: (context, log) {
          final details = _details(log, costs: _seesCosts(context));
          if (details.isEmpty) return const TextCell('');
          final whole = _whole.contains(log.id);
          return Text.rich(
            TextSpan(
              children: [
                for (final (i, (label, value)) in details.indexed) ...[
                  if (i > 0) TextSpan(text: whole ? '\n' : ', '),
                  TextSpan(
                    text: '$label ',
                    style: TextStyle(color: AppTheme.textTer(context)),
                  ),
                  TextSpan(text: value),
                ],
              ],
            ),
            maxLines: whole ? null : 2,
            overflow: whole ? null : TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          );
        },
      ),
      RecordColumn(
        'Who',
        width: 130,
        from: 600,
        by: (log) => log.userName.toLowerCase(),
        cell: (_, log) =>
            TextCell(log.userName.isEmpty ? 'The app' : log.userName),
      ),
      RecordColumn(
        'When',
        width: 116,
        by: (log) => log.timestamp,
        cell: (_, log) =>
            TextCell(AppDates.of('d MMM, h:mm a').format(log.timestamp)),
      ),
    ],
  );
}

/// A change to many products, written by the `ChangeBook`.
bool _isOfMany(AuditLogModel log) =>
    log.changes.containsKey('kind') && log.changes.containsKey('count');

/// What was done, in words. "Change many" says less than "3 products changed".
String _done(AuditLogModel log) => switch (log.action) {
  'delete_product' => 'Deleted',
  'edit_product' => 'Edited',
  'rename_place' => 'Given a new name',
  'close_place' => 'Closed',
  'open_place' => 'Opened again',
  'list_brought' => 'List brought in',
  'list_taken' => 'List taken out',
  'list_taken_back' => 'List taken back',
  _ when _isOfMany(log) => switch (log.changes['count']) {
    1 => '1 product changed',
    final n => '$n products changed',
  },
  final action => _plain(action),
};

bool _seesCosts(BuildContext context) =>
    context.watch<AuthProvider>().currentUser?.seesCosts ?? false;

/// What an entry is called. "Buying prices up 4%" is not for everybody.
String _nameOf(AuditLogModel log, {required bool costs}) =>
    !costs && _isOfMany(log) && log.changes['kind'] == ChangeKind.costs
    ? 'Buying prices'
    : log.entityName;

/// What was written down with an entry, leaving out what is empty. Without
/// [costs] nothing is told about what the shop pays.
List<(String, String)> _details(AuditLogModel log, {required bool costs}) => [
  if (!_isOfMany(log))
    for (final MapEntry(:key, :value) in log.changes.entries)
      if ('${value ?? ''}'.trim().isNotEmpty && (costs || key != costWords))
        (isFieldWords(key) ? key : _plain(key), '$value'),
];

Widget _picture(
  BuildContext context,
  AuditLogModel log, {
  required IconData icon,
  required Color color,
  double size = 44,
}) {
  if (log.entityType.toLowerCase() != 'product' || log.entityName.isEmpty) {
    return ToyBlock(icon: icon, color: color, size: size);
  }
  // With the product at hand its category helps to find the toy.
  final product = context.read<ProductProvider>().productById(log.entityId);
  return product == null
      ? ProductAvatar(look: ProductLook.named(log.entityName), size: size)
      : ProductAvatar.of(product, size: size);
}

class _AuditLogTile extends StatefulWidget {
  final AuditLogModel log;
  final IconData icon;
  final Color color;

  const _AuditLogTile({
    super.key,
    required this.log,
    required this.icon,
    required this.color,
  });

  @override
  State<_AuditLogTile> createState() => _AuditLogTileState();
}

class _AuditLogTileState extends State<_AuditLogTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final log = widget.log;
    final done = _done(log);
    final costs = _seesCosts(context);
    final details = _details(log, costs: costs);

    return RecordCard(
      leading: _picture(context, log, icon: widget.icon, color: widget.color),
      title: log.entityName.isEmpty ? done : _nameOf(log, costs: costs),
      subtitle: [
        if (log.entityName.isNotEmpty) done,
        'by ${log.userName.isEmpty ? 'the app' : log.userName}',
      ].join(' '),
      badges: [
        // A product shows what it is by its toy.
        if (log.entityType.isNotEmpty &&
            log.entityType.toLowerCase() != 'product')
          StatusBadge(_kindName(log.entityType), color: widget.color),
      ],
      note: AppDates.time.format(log.timestamp),
      trailing: details.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Icon(
                _expanded
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                color: AppTheme.iconMute(context),
              ),
            ),
      footer: !_expanded
          ? null
          : Column(
              children: [
                const Divider(height: 1),
                const SizedBox(height: 6),
                for (final (label, value) in details)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 4, 10, 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 13,
                              color: AppTheme.textTer(context),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: Text(
                            value,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
      onTap: details.isEmpty
          ? null
          : () => setState(() => _expanded = !_expanded),
    );
  }
}
