import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/recurring_invoice_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/recurring_invoice_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';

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

    final confirmed = await showConfirmDialog(
      context,
      title: 'Make ${due.length} invoice${due.length == 1 ? '' : 's'}?',
      message:
          'Total ${Money.withSymbol(symbol, provider.dueValue)}. Each one then moves to its next date, so nobody is '
          'billed twice if you press again.',
      confirmLabel: 'Make',
      icon: Icons.autorenew_rounded,
      iconColor: AppTheme.primaryColor,
      confirmColor: AppTheme.peacock,
    );
    if (!confirmed || !mounted) return;

    final prefix = context
        .read<BillingSettingsProvider>()
        .settings
        .invoicePrefix;
    final result = await provider.generateAllDue(
      invoicePrefix: prefix,
      userId: user.uid,
      userName: user.name,
    );
    if (!mounted) return;

    if (result.count == 0 && result.isClean) {
      showInfoSnackBar(context, 'Nothing was due after all.');
      return;
    }
    if (result.isClean) {
      showSuccessSnackBar(
        context,
        '${result.count} invoice${result.count == 1 ? '' : 's'} made.',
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
      featureName: 'Billing Schedules',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<RecurringInvoiceProvider>();
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(
            AppPermissions.manageRecurringInvoices,
          ) ??
          false,
    );
    final symbol = Money.symbolOf(context);
    final due = provider.due;

    return AppScreenScaffold(
      icon: Icons.event_repeat_rounded,
      title: 'Billing Schedules',
      subtitle: provider.schedules.length == 1
          ? '1 schedule'
          : '${provider.schedules.length} schedules',
      isLoading: provider.isLoading && provider.schedules.isEmpty,
      floatingActionButton: canManage && provider.schedules.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () =>
                  context.pushAppRoute(AppRoutes.recurringInvoiceEditor),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New schedule'),
            )
          : null,
      isEmpty: provider.schedules.isEmpty && !provider.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.event_repeat_rounded,
        title: 'No billing schedules yet',
        subtitle:
            'Choose a customer, the items and how often. Then make the invoice '
            'each time with one tap.',
        buttonText: canManage ? 'Create a schedule' : null,
        onButtonPressed: canManage
            ? () => context.pushAppRoute(AppRoutes.recurringInvoiceEditor)
            : null,
      ),
      body: ResponsiveCenter(
        maxWidth: 720,
        child: Column(
          children: [
            if (provider.errorMessage != null)
              ProviderErrorBanner(
                message: provider.errorMessage!,
                onDismiss: provider.clearError,
              ),
            if (due.isNotEmpty && canManage)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: GlassPanel(
                  useContentVariant: true,
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const ToyBlock(
                        icon: Icons.notifications_active_rounded,
                        color: AppTheme.warningColor,
                        size: 44,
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
                                Money.withSymbol(symbol, provider.dueValue),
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
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                itemCount: provider.schedules.length,
                itemBuilder: (context, i) {
                  final schedule = provider.schedules[i];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AnimatedListItem(
                      index: i,
                      child: _ScheduleCard(
                        schedule: schedule,
                        symbol: symbol,
                        onTap: canManage
                            ? () => context.pushAppRoute(
                                AppRoutes.recurringInvoiceEditor,
                                extra: schedule,
                              )
                            : null,
                        onTogglePause: canManage
                            ? () => provider.setStatus(
                                schedule,
                                schedule.status == RecurringInvoiceStatus.paused
                                    ? RecurringInvoiceStatus.active
                                    : RecurringInvoiceStatus.paused,
                              )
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
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.schedule,
    required this.symbol,
    this.onTap,
    this.onTogglePause,
  });

  final RecurringInvoiceModel schedule;
  final String symbol;
  final VoidCallback? onTap;
  final VoidCallback? onTogglePause;

  @override
  Widget build(BuildContext context) {
    final due = schedule.isDue();
    final late = -schedule.daysUntilDue();
    final paused = schedule.status == RecurringInvoiceStatus.paused;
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
        items == 1 ? '1 item' : '$items items',
        if (made > 0) made == 1 ? '1 bill made' : '$made bills made',
        if (schedule.title.isNotEmpty && schedule.customerName.isNotEmpty)
          schedule.customerName,
      ].join(', '),
      badges: [
        StatusBadge(
          due ? 'Due now' : schedule.statusLabel,
          color: switch (schedule.status) {
            RecurringInvoiceStatus.active =>
              due ? AppTheme.warning(context) : AppTheme.success(context),
            _ => AppTheme.textMute(context),
          },
        ),
      ],
      amount: Money.withSymbol(
        symbol,
        RecurringInvoiceProvider.totalOf(schedule),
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
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
                if (onTogglePause != null)
                  IconButton(
                    onPressed: onTogglePause,
                    icon: Icon(
                      paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                    ),
                    tooltip: paused ? 'Resume' : 'Pause',
                  ),
              ],
            ),
    );
  }
}
