import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../models/recurring_invoice_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/recurring_invoice_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/goods_count.dart';
import '../../utils/responsive.dart';
import '../../utils/stock_rights.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import 'widgets/desk_tools.dart';
import 'widgets/schedule_shop.dart';

/// Recurring billing schedules, and the button that issues what they owe.
class RecurringInvoiceListScreen extends StatefulWidget {
  const RecurringInvoiceListScreen({super.key});

  @override
  State<RecurringInvoiceListScreen> createState() =>
      _RecurringInvoiceListScreenState();
}

class _RecurringInvoiceListScreenState
    extends State<RecurringInvoiceListScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<RecurringInvoiceProvider>().initialize(
          companyId: companyId,
        );
      }
    });
  }

  Future<void> _generateAll() async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final provider = context.read<RecurringInvoiceProvider>();
    final due = provider.due;
    final symbol = Money.symbolOf(context, listen: false);
    final shop = scheduleShopOf(context, listen: false);
    // Its goods leave the stock, and the database asks for the right to do that.
    if (!mayMoveStock(user) &&
        due.any((s) => s.issueStatus != InvoiceStatus.draft)) {
      showInfoSnackBar(
        context,
        'These bills take goods out of the stock, and you may not do that. Ask '
        'the owner to make them.',
      );
      return;
    }

    final confirmed = await showConfirmDialog(
      context,
      title: 'Make ${due.length} bill${due.length == 1 ? '' : 's'}?',
      message:
          'Total ${Money.withSymbol(symbol, provider.dueValue(shop))}. Each one then moves to its next date, so nobody is '
          'billed twice if you press again.',
      confirmLabel: 'Make',
      icon: Icons.autorenew_rounded,
      iconColor: AppTheme.primaryColor,
      confirmColor: AppTheme.peacock,
    );
    if (!confirmed || !mounted) return;

    final products = context.read<ProductProvider>();
    final result = await provider.generateAllDue(
      shop: shop,
      userId: user.uid,
      userName: user.name,
    );
    // Their goods are gone from every page that shows them.
    unawaited(
      products.refreshProductsByIds({
        for (final schedule in due)
          for (final item in schedule.items) item.productId,
      }),
    );
    if (!mounted) return;

    if (result.count == 0 && result.isClean) {
      showInfoSnackBar(context, 'Nothing was due after all.');
      return;
    }
    if (result.isClean && result.short.isNotEmpty) {
      showInfoSnackBar(
        context,
        '${result.count == 1 ? '1 bill' : '${result.count} bills'} made. Your '
        'stock had too few of ${result.short.take(3).join(', ')}. Count '
        '${result.short.length == 1 ? 'it' : 'them'} when you can.',
        duration: const Duration(seconds: 9),
      );
    } else if (result.isClean) {
      showSuccessSnackBar(
        context,
        result.count == 1 ? '1 bill made.' : '${result.count} bills made.',
      );
    } else {
      // Named, not counted: the operator has to know which customer was not
      // billed this cycle.
      showErrorSnackBar(
        context,
        '${result.count} made. Not made: ${result.failures.keys.take(3).join(', ')}.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewRecurringInvoices,
      featureName: 'Bills that repeat',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<RecurringInvoiceProvider>();
    final schedules = _inOrder(provider.schedules);
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(
            AppPermissions.manageRecurringInvoices,
          ) ??
          false,
    );
    final symbol = Money.symbolOf(context);
    final due = provider.due;
    final shop = scheduleShopOf(context);

    return AppScreenScaffold(
      icon: Icons.event_repeat_rounded,
      title: 'Bills that repeat',
      subtitle: provider.schedules.length == 1
          ? '1 repeating bill'
          : '${provider.schedules.length} repeating bills',
      isLoading: provider.isLoading && provider.schedules.isEmpty,
      floatingActionButton: canManage && provider.schedules.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () =>
                  context.pushAppRoute(AppRoutes.recurringInvoiceEditor),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New repeating bill'),
            )
          : null,
      isEmpty: provider.schedules.isEmpty && !provider.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.event_repeat_rounded,
        title: 'No repeating bills yet',
        subtitle:
            'Choose a customer, the items and how often. Then make the bill '
            'each time with one tap.',
        buttonText: canManage ? 'New repeating bill' : null,
        onButtonPressed: canManage
            ? () => context.pushAppRoute(AppRoutes.recurringInvoiceEditor)
            : null,
      ),
      body: Desk.of(context)
          ? _table(provider, symbol, shop, canManage)
          : ResponsiveCenter(
              maxWidth: Responsive.formMaxWidth(context),
              child: Column(
                children: [
                  if (provider.errorMessage != null)
                    ProviderErrorBanner(
                      message: provider.errorMessage!,
                      onDismiss: provider.clearError,
                    ),
                  if (due.isNotEmpty && canManage)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        Responsive.horizontalPadding(context),
                        8,
                        Responsive.horizontalPadding(context),
                        4,
                      ),
                      child: GlassPanel(
                        useContentVariant: true,
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            const ToyBlock(
                              icon: Icons.notifications_active_rounded,
                              color: AppTheme.warningColor,
                              size: 40,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    due.length == 1
                                        ? '1 bill to make now'
                                        : '${due.length} bills to make now',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.textSec(context),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      Money.withSymbol(
                                        symbol,
                                        provider.dueValue(shop),
                                      ),
                                      style: AppTheme.display(
                                        20,
                                        color: AppTheme.textPri(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            FilledButton(
                              onPressed: provider.isBusy ? null : _generateAll,
                              child: const Text('Make'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: ListView.builder(
                      padding: EdgeInsets.fromLTRB(
                        Responsive.horizontalPadding(context),
                        8,
                        Responsive.horizontalPadding(context),
                        96,
                      ),
                      itemCount: schedules.length,
                      itemBuilder: (context, i) {
                        final schedule = schedules[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: AnimatedListItem(
                            index: i,
                            child: _ScheduleCard(
                              schedule: schedule,
                              symbol: symbol,
                              shop: shop,
                              onTap: canManage ? () => _open(schedule) : null,
                              onTogglePause: canManage
                                  ? () => _togglePause(schedule)
                                  : null,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  /// What is to be made now first, and of that the latest one. Then what comes
  /// next, then what stands still, and what has ended last.
  static List<RecurringInvoiceModel> _inOrder(
    List<RecurringInvoiceModel> schedules,
  ) => [...schedules]
    ..sort((a, b) {
      final by = a.status.index.compareTo(b.status.index);
      return by != 0 ? by : a.nextRunAt.compareTo(b.nextRunAt);
    });

  // It has lines of goods to type, so it opens on the whole page.
  void _open(RecurringInvoiceModel schedule) =>
      context.pushAppRoute(AppRoutes.recurringInvoiceEditor, extra: schedule);

  void _togglePause(RecurringInvoiceModel schedule) =>
      context.read<RecurringInvoiceProvider>().setStatus(
        schedule,
        schedule.status == RecurringInvoiceStatus.paused
            ? RecurringInvoiceStatus.active
            : RecurringInvoiceStatus.paused,
      );

  Widget _table(
    RecurringInvoiceProvider provider,
    String symbol,
    ScheduleShop shop,
    bool canManage,
  ) {
    final due = provider.due;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (provider.errorMessage case final error?)
          ProviderErrorBanner(message: error, onDismiss: provider.clearError),
        Expanded(
          child: Records<RecurringInvoiceModel>(
            records: _inOrder(provider.schedules),
            idOf: (s) => s.id,
            onOpen: canManage ? _open : null,
            head: due.isEmpty || !canManage
                ? null
                : DeskSums(
                    [
                      DeskSum(
                        'To make now',
                        due.length == 1 ? '1 bill' : '${due.length} bills',
                      ),
                      DeskSum(
                        'Together',
                        Money.withSymbol(symbol, provider.dueValue(shop)),
                      ),
                    ],
                    end: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(96, 44),
                      ),
                      onPressed: provider.isBusy ? null : _generateAll,
                      child: const Text('Make'),
                    ),
                  ),
            card: (context, s) => _ScheduleCard(
              schedule: s,
              symbol: symbol,
              shop: shop,
              onTap: canManage ? () => _open(s) : null,
              onTogglePause: canManage ? () => _togglePause(s) : null,
            ),
            columns: _columns(symbol, shop, canManage),
          ),
        ),
      ],
    );
  }

  List<RecordColumn<RecurringInvoiceModel>> _columns(
    String symbol,
    ScheduleShop shop,
    bool canManage,
  ) => [
    RecordColumn(
      'Bill',
      flex: 3,
      by: (s) => (s.title.isEmpty ? s.customerName : s.title).toLowerCase(),
      cell: (context, s) => NameCell(
        s.title.isEmpty ? s.customerName : s.title,
        picture: LetterBlock(
          s.customerName.isEmpty ? s.title : s.customerName,
          size: 40,
        ),
        line: Records.roomFor(context, 900)
            ? [
                for (final item in s.items)
                  '${item.quantity} ${item.productName}',
              ].join(', ')
            : [
                s.cadenceLabel,
                if (s.title.isNotEmpty) s.customerName,
              ].join(', '),
      ),
    ),
    RecordColumn(
      'Customer',
      from: 900,
      by: (s) => s.customerName.toLowerCase(),
      cell: (_, s) => TextCell(s.customerName),
    ),
    RecordColumn(
      'How often',
      width: 104,
      from: 900,
      by: (s) => s.cadence.index,
      cell: (_, s) => TextCell(s.cadenceLabel),
    ),
    RecordColumn(
      'Bills made',
      width: 76,
      end: true,
      from: 1060,
      by: (s) => s.generatedCount,
      cell: (_, s) => FigureCell('${s.generatedCount}', strong: false),
    ),
    RecordColumn(
      'Next bill',
      width: 100,
      by: (s) => s.status == RecurringInvoiceStatus.ended ? null : s.nextRunAt,
      cell: (context, s) => TextCell(
        s.status == RecurringInvoiceStatus.ended
            ? ''
            : AppDates.day.format(s.nextRunAt),
        color: s.isDue() ? AppTheme.warning(context) : null,
        strong: s.isDue(),
      ),
    ),
    RecordColumn(
      'State',
      width: 128,
      by: (s) => s.isDue() ? -1 : s.status.index,
      cell: (context, s) {
        final late = -s.daysUntilDue();
        return _ScheduleCard.badge(
          context,
          s,
          words: !s.isDue() || late <= 0
              ? null
              : late == 1
              ? '1 day late'
              : '$late days late',
        );
      },
    ),
    RecordColumn(
      'Each time',
      width: 116,
      end: true,
      by: (s) => RecurringInvoiceProvider.totalOf(s, shop),
      cell: (_, s) => FigureCell(
        Money.withSymbol(symbol, RecurringInvoiceProvider.totalOf(s, shop)),
      ),
    ),
    if (canManage)
      RecordColumn(
        '',
        width: 40,
        cell: (_, s) => s.status == RecurringInvoiceStatus.ended
            ? const SizedBox.shrink()
            : _ScheduleCard.pauseButton(s, () => _togglePause(s)),
      ),
  ];
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.schedule,
    required this.symbol,
    required this.shop,
    this.onTap,
    this.onTogglePause,
  });

  final RecurringInvoiceModel schedule;
  final String symbol;
  final ScheduleShop shop;
  final VoidCallback? onTap;
  final VoidCallback? onTogglePause;

  static Widget badge(
    BuildContext context,
    RecurringInvoiceModel schedule, {
    String? words,
  }) {
    final due = schedule.isDue();
    return StatusBadge(
      words ?? (due ? 'Due now' : schedule.statusLabel),
      color: switch (schedule.status) {
        RecurringInvoiceStatus.active =>
          due ? AppTheme.warning(context) : AppTheme.success(context),
        _ => AppTheme.textMute(context),
      },
    );
  }

  static Widget pauseButton(
    RecurringInvoiceModel schedule,
    VoidCallback onPressed,
  ) {
    final paused = schedule.status == RecurringInvoiceStatus.paused;
    return IconButton(
      onPressed: onPressed,
      icon: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
      tooltip: paused ? 'Resume' : 'Pause',
    );
  }

  @override
  Widget build(BuildContext context) {
    final late = -schedule.daysUntilDue();
    final ended = schedule.status == RecurringInvoiceStatus.ended;
    final items = schedule.items.length;
    final made = schedule.generatedCount;
    final next = AppDates.day.format(schedule.nextRunAt);

    return RecordCard(
      leading: LetterBlock(
        schedule.customerName.isEmpty ? schedule.title : schedule.customerName,
      ),
      title: schedule.title.isEmpty ? schedule.customerName : schedule.title,
      // The name last: it can be long, and then only its end is cut off.
      subtitle: [
        schedule.cadenceLabel,
        thingsOf(items),
        if (made > 0) made == 1 ? '1 bill made' : '$made bills made',
        if (schedule.title.isNotEmpty && schedule.customerName.isNotEmpty)
          schedule.customerName,
      ].join(', '),
      badges: [badge(context, schedule)],
      amount: Money.withSymbol(
        symbol,
        RecurringInvoiceProvider.totalOf(schedule, shop),
      ),
      onTap: onTap,
      footer: ended
          ? null
          : Row(
              children: [
                Expanded(
                  child: Text(
                    late <= 0
                        ? 'Next bill on $next'
                        : late == 1
                        ? 'Was due on $next, 1 day late'
                        : 'Was due on $next, $late days late',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
                if (onTogglePause != null)
                  pauseButton(schedule, onTogglePause!),
              ],
            ),
    );
  }
}
