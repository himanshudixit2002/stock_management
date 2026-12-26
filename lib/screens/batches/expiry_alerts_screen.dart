import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/theme.dart';
import '../../models/batch_model.dart';
import '../../providers/batch_provider.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/records.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/shimmer_loading.dart';
import '../inventory/widgets/panel_table.dart';
import 'batch_card.dart';

class ExpiryAlertsScreen extends StatefulWidget {
  const ExpiryAlertsScreen({super.key});

  /// Room left and right, so that a card can be read across on a big screen.
  static double _side(BuildContext context) => Desk.of(context)
      ? Responsive.horizontalPadding(context)
      : math.max(
          Responsive.horizontalPadding(context),
          (MediaQuery.sizeOf(context).width - 860) / 2,
        );

  @override
  State<ExpiryAlertsScreen> createState() => _ExpiryAlertsScreenState();
}

class _ExpiryAlertsScreenState extends State<ExpiryAlertsScreen> {
  int _days = 7;

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewExpiryAlerts,
      featureName: 'Expiring soon',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final chips = [
      for (final days in const [7, 30, 90])
        FilterChip(
          label: Text('$days days'),
          selected: _days == days,
          onSelected: (_) => setState(() => _days = days),
        ),
    ];
    return Container(
      decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
      child: PageScaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const AppBarTitleRow(
            icon: Icons.warning_amber_rounded,
            color: AppTheme.warningColor,
            title: 'Expiring soon',
          ),
        ),
        body: DeskBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (Desk.of(context))
                ListTools(chips: chips)
              else
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    ExpiryAlertsScreen._side(context),
                    8,
                    ExpiryAlertsScreen._side(context),
                    0,
                  ),
                  child: Wrap(spacing: 8, children: chips),
                ),
              Expanded(
                child: _ExpiryTab(key: ValueKey(_days), days: _days),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExpiryTab extends StatelessWidget {
  final int days;

  const _ExpiryTab({super.key, required this.days});

  static String _batches(int n) => n == 1 ? '1 batch' : '$n batches';

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<BatchProvider>();
    final expiring = provider.getExpiringBatches(days);
    final expired = provider.expiredBatches;
    final combined = [...expired, ...expiring];
    final side = ExpiryAlertsScreen._side(context);

    void load() => context.read<BatchProvider>().initialize(
      companyId: context.read<AuthProvider>().currentUser?.companyId ?? '',
    );

    if (combined.isEmpty) {
      if (provider.isLoading) {
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: side - 16),
          child: const ShimmerLoading(layout: ShimmerLayout.listTile),
        );
      }
      // Without the list nobody knows whether all is good.
      if (provider.batches.isEmpty && provider.errorMessage != null) {
        return EmptyStateWidget(
          icon: Icons.cloud_off_rounded,
          title: 'The batches did not load',
          subtitle: provider.errorMessage,
          buttonText: 'Try again',
          onButtonPressed: load,
        );
      }
      // Without a day on any pack nobody can say that all is good.
      if (provider.batches.isEmpty) {
        return const EmptyStateWidget(
          icon: Icons.event_rounded,
          title: 'No expiry dates yet',
          subtitle:
              'Write the date from the pack in Batches, and it stands here '
              'before it is too late.',
        );
      }
      return EmptyStateWidget(
        icon: Icons.verified_rounded,
        title: 'All good',
        subtitle: 'Nothing expires in the next $days days.',
      );
    }

    return RefreshIndicator(
      color: AppTheme.primary(context),
      onRefresh: () async {
        load();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      },
      child: Desk.of(context)
          ? Records<BatchModel>(
              top: 12,
              head: _summary(context, expired.length, expiring.length),
              records: combined,
              idOf: (batch) => batch.id,
              columns: batchColumns(context, combined, canGoBack: true),
              card: (_, batch) => BatchCard(batch: batch, canGoBack: true),
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(side, 12, side, 24),
              itemCount: combined.length + 1,
              itemBuilder: (context, index) => AnimatedListItem(
                index: index,
                child: Padding(
                  padding: EdgeInsets.only(bottom: index == 0 ? 12 : 8),
                  child: index == 0
                      ? _summary(context, expired.length, expiring.length)
                      : BatchCard(batch: combined[index - 1], canGoBack: true),
                ),
              ),
            ),
    );
  }

  Widget _summary(
    BuildContext context,
    int expired,
    int expiring,
  ) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          expired == 0
              ? '${_batches(expiring)} will expire in the next $days days'
              : '${_batches(expired)} ${expired == 1 ? 'is' : 'are'} expired'
                    '${expiring == 0 ? '' : ', and $expiring will be in $days days'}',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 4),
        Text(
          expired == 0
              ? 'Sell these first.'
              : expiring == 0
              ? 'Take ${expired == 1 ? 'it' : 'them'} off the shelf.'
              : 'Take what is expired off the shelf, and sell the others first.',
          style: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
      ],
    ),
  );
}
