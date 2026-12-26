import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/theme.dart';
import '../../models/batch_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/batch_provider.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/records.dart';
import '../../config/routes.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../config/app_navigation.dart';
import '../inventory/widgets/panel_table.dart';
import 'batch_card.dart';

enum _BatchFilter { all, active, expiringSoon, expired, recalled }

class BatchListScreen extends StatefulWidget {
  const BatchListScreen({super.key});

  @override
  State<BatchListScreen> createState() => _BatchListScreenState();
}

class _BatchListScreenState extends State<BatchListScreen> {
  _BatchFilter _filter = _BatchFilter.all;

  /// Goes by the same words as the cards: what a card calls expired is found
  /// under "Expired", also when it was marked so and not only by its date.
  bool _shows(BatchModel b) => switch (_filter) {
    _BatchFilter.all => true,
    _BatchFilter.recalled => b.status == BatchStatus.recalled,
    // What was called back is not for sale, whatever its date says.
    _ when b.status == BatchStatus.recalled => false,
    _BatchFilter.active => !b.isOver,
    _BatchFilter.expiringSoon => b.endsSoon,
    _BatchFilter.expired => b.isOver,
  };

  void _load() => context.read<BatchProvider>().initialize(
    companyId: context.read<AuthProvider>().currentUser?.companyId ?? '',
  );

  static String _label(_BatchFilter filter) => switch (filter) {
    _BatchFilter.all => 'All',
    _BatchFilter.active => 'Still good',
    _BatchFilter.expiringSoon => 'Expires soon',
    _BatchFilter.expired => 'Expired',
    _BatchFilter.recalled => 'Recalled',
  };

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageBatches,
      featureName: 'Batches and expiry',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<BatchProvider>();
    // What expires first stands first: that is what to sell today. What is over
    // cannot be sold, so it stands behind, the last one first.
    final batches = provider.batches.where(_shows).toList()
      ..sort((a, b) {
        if (a.isOver != b.isOver) return a.isOver ? 1 : -1;
        final by = a.expiryDate.compareTo(b.expiryDate);
        return a.isOver ? -by : by;
      });
    final desk = Desk.of(context);
    final side = desk
        ? Responsive.horizontalPadding(context)
        : math.max(
            Responsive.horizontalPadding(context),
            (MediaQuery.sizeOf(context).width - 860) / 2,
          );
    final chips = [
      for (final f in _BatchFilter.values)
        FilterChip(
          label: Text(_label(f)),
          selected: _filter == f,
          onSelected: (_) => setState(() => _filter = f),
        ),
    ];
    void add() => context.pushAppRoute(AppRoutes.addBatch);
    final noneYet = provider.batches.isEmpty && !provider.isLoading;
    final error = noneYet ? provider.errorMessage : null;

    return Container(
      decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
      child: PageScaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const AppBarTitleRow(
            icon: Icons.layers_rounded,
            color: AppTheme.primaryColor,
            title: 'Batches and expiry',
          ),
        ),
        floatingActionButton: noneYet
            ? null
            : FloatingActionButton.extended(
                onPressed: add,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add batch'),
              ),
        body: error != null
            ? EmptyStateWidget(
                icon: Icons.cloud_off_rounded,
                title: 'The batches did not load',
                subtitle: error,
                buttonText: 'Try again',
                onButtonPressed: _load,
              )
            : noneYet
            ? EmptyStateWidget(
                icon: Icons.layers_rounded,
                title: 'No batches yet',
                subtitle:
                    'Save the batch number and the expiry date from the pack. '
                    'Then you see here what to sell first.',
                buttonText: 'Add batch',
                onButtonPressed: add,
              )
            : DeskBody(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (desk)
                      ListTools(chips: chips)
                    else
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(
                          horizontal: side,
                          vertical: 8,
                        ),
                        child: Row(spacing: 8, children: chips),
                      ),
                    Expanded(
                      child: provider.isLoading
                          ? Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: side - 16,
                              ),
                              child: const ShimmerLoading(
                                layout: ShimmerLayout.listTile,
                              ),
                            )
                          : batches.isEmpty
                          ? const EmptyStateWidget(
                              icon: Icons.layers_rounded,
                              title: 'Nothing here',
                              subtitle: 'Tap "All" to see every batch.',
                            )
                          : RefreshIndicator(
                              color: AppTheme.primary(context),
                              onRefresh: () async => _load(),
                              child: desk
                                  ? Records<BatchModel>(
                                      top: 4,
                                      records: batches,
                                      idOf: (batch) => batch.id,
                                      columns: batchColumns(context, batches),
                                      card: (_, batch) =>
                                          BatchCard(batch: batch),
                                    )
                                  : ListView.builder(
                                      padding: EdgeInsets.fromLTRB(
                                        side,
                                        4,
                                        side,
                                        88,
                                      ),
                                      itemCount: batches.length,
                                      itemBuilder: (context, index) =>
                                          AnimatedListItem(
                                            index: index,
                                            child: Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 8,
                                              ),
                                              child: BatchCard(
                                                batch: batches[index],
                                              ),
                                            ),
                                          ),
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
