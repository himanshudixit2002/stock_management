import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/theme.dart';
import '../../models/stock_take_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/stock_take_provider.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/animated_list_item.dart';
import '../../config/routes.dart';
import '../../config/app_navigation.dart';
import '../../utils/date_formats.dart';
import 'widgets/panel_table.dart';

class StockTakeListScreen extends StatelessWidget {
  const StockTakeListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageStockTakes,
      featureName: 'Count stock',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<StockTakeProvider>();
    final stockTakes = provider.stockTakes;
    final desk = Desk.of(context);
    final side = desk
        ? Responsive.horizontalPadding(context)
        : math.max(
            Responsive.horizontalPadding(context),
            (MediaQuery.sizeOf(context).width - 860) / 2,
          );
    void add() => context.pushAppRoute(AppRoutes.createStockTake);
    void load() => context.read<StockTakeProvider>().initialize(
      companyId: context.read<AuthProvider>().currentUser?.companyId ?? '',
    );

    return Container(
      decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
      child: PageScaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const AppBarTitleRow(
            icon: Icons.assignment_rounded,
            color: AppTheme.indigoColor,
            title: 'Count stock',
          ),
        ),
        floatingActionButton: stockTakes.isEmpty && !provider.isLoading
            ? null
            : FloatingActionButton(
                onPressed: add,
                tooltip: 'Start a count',
                child: const Icon(Icons.add_rounded),
              ),
        body: provider.isLoading
            ? Padding(
                padding: EdgeInsets.symmetric(horizontal: side - 16),
                child: const ShimmerLoading(layout: ShimmerLayout.listTile),
              )
            : stockTakes.isEmpty && provider.loadError != null
            ? EmptyStateWidget(
                icon: Icons.cloud_off_rounded,
                title: 'The counts did not load',
                subtitle: provider.loadError,
                buttonText: 'Try again',
                onButtonPressed: load,
              )
            : stockTakes.isEmpty
            ? EmptyStateWidget(
                icon: Icons.fact_check_rounded,
                title: 'Count your stock',
                subtitle:
                    'Count what is on the shelf. Where the number is '
                    'different, it is put right for you.',
                buttonText: 'Start a count',
                onButtonPressed: add,
              )
            : RefreshIndicator(
                color: AppTheme.primary(context),
                onRefresh: () async => load(),
                child: desk
                    ? DeskBody(
                        child: Records<StockTakeModel>(
                          top: 4,
                          records: stockTakes,
                          idOf: (count) => count.id,
                          // The page of a count is a table itself, and too wide
                          // to stand beside this one. A finished one opens too:
                          // it shows what was missing.
                          onOpen: (count) => context.pushAppRoute(
                            AppRoutes.stockTakeCount,
                            extra: count,
                          ),
                          columns: _columns(stockTakes),
                          card: (_, count) => _StockTakeCard(stockTake: count),
                        ),
                      )
                    : ListView.builder(
                        padding: EdgeInsets.fromLTRB(side, 8, side, 88),
                        itemCount: stockTakes.length,
                        itemBuilder: (context, index) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: AnimatedListItem(
                            index: index,
                            child: _StockTakeCard(stockTake: stockTakes[index]),
                          ),
                        ),
                      ),
              ),
      ),
    );
  }
}

(IconData, String, Color) _stateOf(BuildContext context, StockTakeModel st) =>
    switch (st.status) {
      StockTakeStatus.draft => (
        Icons.edit_note_rounded,
        'Draft',
        AppTheme.primary(context),
      ),
      StockTakeStatus.inProgress => (
        Icons.hourglass_top_rounded,
        'Still counting',
        AppTheme.warning(context),
      ),
      StockTakeStatus.completed => (
        Icons.check_rounded,
        'Done',
        AppTheme.success(context),
      ),
    };

/// Until the count is done a 0 mostly means "not counted yet". It is saved like
/// that, and eight items still to count were "8 do not match".
int _wrongIn(StockTakeModel st) => st.items
    .where(
      (i) =>
          i.variance != 0 &&
          (st.status == StockTakeStatus.completed || i.countedQty > 0),
    )
    .length;

List<RecordColumn<StockTakeModel>> _columns(List<StockTakeModel> counts) => [
  RecordColumn(
    'Count',
    flex: 3,
    by: (st) => st.name.trim().toLowerCase(),
    cell: (context, st) {
      final (icon, _, color) = _stateOf(context, st);
      return NameCell(
        st.name.trim().isEmpty ? 'No name' : st.name,
        picture: ToyBlock(icon: icon, color: color, size: 36),
        line: [
          if (!Records.roomFor(context, 860)) st.locationFilter,
          if (!Records.roomFor(context, 1040)) st.categoryFilter,
        ].where((w) => w.isNotEmpty).join(', '),
      );
    },
  ),
  RecordColumn(
    'State',
    width: 116,
    by: (st) => st.status.index,
    cell: (context, st) {
      final (_, label, color) = _stateOf(context, st);
      return StatusBadge(label, color: color);
    },
  ),
  RecordColumn(
    'Begun on',
    width: 100,
    from: 600,
    by: (st) => st.startedAt,
    cell: (_, st) => TextCell(AppDates.day.format(st.startedAt)),
  ),
  if (counts.any((st) => st.createdByName.isNotEmpty))
    RecordColumn(
      'Begun by',
      from: 1200,
      by: (st) => st.createdByName.isEmpty ? null : st.createdByName,
      cell: (_, st) => TextCell(st.createdByName),
    ),
  RecordColumn(
    'Place',
    from: 860,
    by: (st) => st.locationFilter.isEmpty ? null : st.locationFilter,
    cell: (_, st) => TextCell(
      st.locationFilter.isEmpty ? 'All locations' : st.locationFilter,
    ),
  ),
  if (counts.any((st) => st.categoryFilter.isNotEmpty))
    RecordColumn(
      'Category',
      from: 1040,
      by: (st) => st.categoryFilter.isEmpty ? null : st.categoryFilter,
      cell: (_, st) => TextCell(
        st.categoryFilter.isEmpty ? 'All categories' : st.categoryFilter,
      ),
    ),
  RecordColumn(
    'Items',
    width: 60,
    end: true,
    by: (st) => st.items.length,
    cell: (_, st) => FigureCell('${st.items.length}', strong: false),
  ),
  RecordColumn(
    'Do not match',
    width: 100,
    end: true,
    by: _wrongIn,
    cell: (context, st) {
      final wrong = _wrongIn(st);
      final done = st.status == StockTakeStatus.completed;
      // Before the count is done, none only means not counted yet.
      return wrong == 0 && done && st.items.isNotEmpty
          ? TextCell('All matched', color: AppTheme.success(context))
          : FigureCell(
              wrong == 0 ? null : '$wrong',
              color: AppTheme.danger(context),
            );
    },
  ),
];

class _StockTakeCard extends StatelessWidget {
  const _StockTakeCard({required this.stockTake});

  final StockTakeModel stockTake;

  @override
  Widget build(BuildContext context) {
    final st = stockTake;
    final done = st.status == StockTakeStatus.completed;
    final (icon, label, color) = _stateOf(context, st);
    final wrong = _wrongIn(st);
    // Before the count is done, no difference only means not counted yet.
    final note = wrong > 0
        ? done
              ? 'did not match'
              : wrong == 1
              ? 'does not match'
              : 'do not match'
        : done && st.items.isNotEmpty
        ? 'All matched'
        : null;
    final tone = wrong > 0
        ? AppTheme.danger(context)
        : AppTheme.success(context);
    // On a small phone, or with big letters, the words need the whole line.
    final under =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        330;

    return RecordCard(
      leading: ToyBlock(icon: icon, color: color, size: 44),
      title: st.name,
      // The place last: it can be long, and is the first to be cut off.
      subtitle: [
        st.items.length == 1 ? '1 item' : '${st.items.length} items',
        AppDates.day.format(st.startedAt),
        if (st.categoryFilter.isNotEmpty) st.categoryFilter,
        if (st.locationFilter.isNotEmpty) st.locationFilter,
      ].join(', '),
      badges: [
        StatusBadge(label, color: color),
        if (under && note != null)
          Text(
            wrong > 0 ? '$wrong $note' : note,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: tone,
            ),
          ),
      ],
      amount: under || wrong == 0 ? null : '$wrong',
      amountColor: tone,
      note: under ? null : note,
      noteColor: wrong > 0 ? null : tone,
      onTap: done
          ? null
          : () => context.pushAppRoute(AppRoutes.stockTakeCount, extra: st),
    );
  }
}
