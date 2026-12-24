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
import '../../utils/date_formats.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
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

  List<AuditLogModel> _filteredLogs(List<AuditLogModel> all) {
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
          _plain(l.action),
          _kindName(l.entityType),
          l.userName,
        ].any((words) => words.toLowerCase().contains(q)),
      );
    }

    return result.take(_visibleCount).toList();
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
      featureName: 'Audit Log',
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
    final logs = _filteredLogs(provider.logs);
    // Only kinds that are in the log. The fixed choices there were never found
    // anything, four out of six: nothing is stored under those names.
    final kinds = <String, String>{};
    for (final AuditLogModel(entityType: kind) in provider.logs) {
      if (kind.isEmpty) continue;
      kinds.putIfAbsent(kind.toLowerCase(), () => _kindName(kind));
    }
    final side = Responsive.horizontalPadding(context);

    return AppScreenScaffold(
      icon: Icons.history_edu_rounded,
      iconColor: AppTheme.indigoColor,
      title: 'Audit Log',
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
                child: TextField(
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
                ),
              ),
              // One kind is nothing to choose from.
              if (kinds.length > 1 || _selectedEntity != 'All')
                SizedBox(
                  width: double.infinity,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: Row(
                      spacing: 8,
                      children: [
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
                      ],
                    ),
                  ),
                ),
              Expanded(
                child:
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
                        title: provider.logs.isEmpty
                            ? 'Nothing yet'
                            : 'Nothing found',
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
                          context.read<AuditLogProvider>().initialize(
                            companyId: companyId,
                          );
                        },
                        child: ListView.builder(
                          controller: _scrollController,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(side, 4, side, 32),
                          itemCount: logs.length,
                          itemBuilder: (context, i) {
                            final day = _dayOf(logs[i].timestamp);
                            final tile = Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (i == 0 ||
                                    day != _dayOf(logs[i - 1].timestamp))
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    child: Text(
                                      day,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleLarge,
                                    ),
                                  ),
                                _AuditLogTile(
                                  // Else the next entry to stand here would
                                  // be open in its place.
                                  key: ValueKey(logs[i].id),
                                  log: logs[i],
                                  icon: _actionIcon(logs[i].action),
                                  color: _actionColor(logs[i].action),
                                ),
                                const SizedBox(height: 8),
                              ],
                            );
                            // Animate only the first items so long logs stay
                            // smooth while scrolling.
                            return i < 15
                                ? AnimatedListItem(index: i, child: tile)
                                : tile;
                          },
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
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

  Widget _picture(AuditLogModel log) {
    if (log.entityType.toLowerCase() != 'product' || log.entityName.isEmpty) {
      return ToyBlock(icon: widget.icon, color: widget.color, size: 44);
    }
    // With the product at hand its category helps to find the toy.
    final product = context.read<ProductProvider>().productById(log.entityId);
    return product == null
        ? ProductAvatar(look: ProductLook.named(log.entityName))
        : ProductAvatar.of(product);
  }

  @override
  Widget build(BuildContext context) {
    final log = widget.log;
    final done = _plain(log.action);
    final details = [
      for (final MapEntry(:key, :value) in log.changes.entries)
        if ('${value ?? ''}'.trim().isNotEmpty) (_plain(key), '$value'),
    ];

    return RecordCard(
      leading: _picture(log),
      title: log.entityName.isEmpty ? done : log.entityName,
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
