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
import '../../widgets/record_card.dart';
import '../../utils/responsive.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/animated_list_item.dart';
import '../../config/routes.dart';
import '../../config/app_navigation.dart';
import '../../utils/date_formats.dart';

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
    final side = math.max(
      Responsive.horizontalPadding(context),
      (MediaQuery.sizeOf(context).width - 860) / 2,
    );
    void add() => context.pushAppRoute(AppRoutes.createStockTake);
    void load() => context.read<StockTakeProvider>().initialize(
      companyId: context.read<AuthProvider>().currentUser?.companyId ?? '',
    );

    return Container(
      decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
      child: Scaffold(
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
                child: ListView.builder(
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

class _StockTakeCard extends StatelessWidget {
  const _StockTakeCard({required this.stockTake});

  final StockTakeModel stockTake;

  @override
  Widget build(BuildContext context) {
    final st = stockTake;
    final done = st.status == StockTakeStatus.completed;
    final (icon, label, color) = switch (st.status) {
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
    // Until the count is done a 0 mostly means "not counted yet". It is saved
    // like that, and eight items still to count were "8 do not match".
    final wrong = st.items
        .where((i) => i.variance != 0 && (done || i.countedQty > 0))
        .length;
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
