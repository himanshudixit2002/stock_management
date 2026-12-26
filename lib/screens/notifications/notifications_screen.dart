import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/notification_engine.dart';
import '../../services/khata_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/supplier_list_ui.dart';
import '../../utils/desk.dart';
import '../../utils/notification_routing.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../providers/notification_provider.dart';
import '../../models/app_notification_model.dart';
import '../../models/batch_model.dart';
import '../../models/invoice_model.dart';
import '../../models/product_model.dart';
import '../../models/purchase_order_model.dart';
import '../../providers/batch_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart';
import '../../widgets/khata/khata_remind.dart';
import '../../widgets/khata/take_money_sheet.dart';
import '../search/panel_sliver.dart';
import '../settings/settings_page_shell.dart';
import '../buying/put_on_list.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  /// As wide as the other lists.
  static const double _width = PageWidths.list;

  String? _typeFilter;
  bool _unreadOnly = false;

  /// Id of the row whose target is being resolved. A product alert has to look
  /// the product up before it can open the detail screen, and that can reach
  /// Firestore, so the row shows a spinner instead of appearing to ignore the
  /// tap.
  String? _openingId;

  static IconData typeIcon(String type) {
    final t = type.toLowerCase();
    if (t.contains('low_stock') || t.contains('warning')) {
      return Icons.warning_amber_rounded;
    }
    if (t.contains('out_of_stock') || t.contains('alert')) {
      return Icons.error_rounded;
    }
    if (t.contains('expir')) return Icons.event_busy_rounded;
    if (t.contains('invoice')) return Icons.receipt_long_rounded;
    if (t.contains('order') || t.contains('purchase') || t.contains('po_')) {
      return Icons.shopping_cart_rounded;
    }
    if (t.contains('stock_in') || t.contains('receive')) {
      return Icons.archive_rounded;
    }
    if (t.contains('stock_out') || t.contains('dispatch')) {
      return Icons.unarchive_rounded;
    }
    if (t.contains('transfer')) return Icons.swap_horiz_rounded;
    if (t.contains('damage')) return Icons.report_problem_rounded;
    if (t.contains('user') || t.contains('auth')) return Icons.person_rounded;
    return Icons.notifications_rounded;
  }

  /// Severity drives the colour where it is known, so a critical alert reads as
  /// critical regardless of which subsystem raised it. Older rows have no
  /// severity, so type is the fallback.
  static Color typeColor(AppNotificationModel n) {
    switch (n.severity) {
      case AlertSeverity.critical:
        return AppTheme.dangerColor;
      case AlertSeverity.warning:
        return AppTheme.warningColor;
      case AlertSeverity.info:
        break;
    }
    final t = n.type.toLowerCase();
    if (t.contains('low_stock')) return AppTheme.warningColor;
    if (t.contains('out_of_stock') || t.contains('damage')) {
      return AppTheme.dangerColor;
    }
    if (t.contains('order') || t.contains('purchase')) {
      return AppTheme.indigoColor;
    }
    if (t.contains('stock_in') || t.contains('receive')) {
      return AppTheme.successColor;
    }
    if (t.contains('transfer')) return AppTheme.infoColor;
    return AppTheme.primaryColor;
  }

  static String relativeTime(DateTime dt) {
    String ago(int count, String unit) =>
        count == 1 ? '1 $unit ago' : '$count ${unit}s ago';
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return ago(diff.inMinutes, 'minute');
    if (diff.inHours < 24) return ago(diff.inHours, 'hour');
    if (diff.inDays < 7) return ago(diff.inDays, 'day');
    return AppDates.shortDay.format(dt);
  }

  /// Section header for a notification's day, so a long list stays scannable.
  static String _dayBucket(DateTime dt) {
    final now = DateTime.now();
    final day = DateTime(dt.year, dt.month, dt.day);
    final today = DateTime(now.year, now.month, now.day);
    final delta = today.difference(day).inDays;
    if (delta <= 0) return 'Today';
    if (delta == 1) return 'Yesterday';
    if (delta < 7) return 'This week';
    if (delta < 30) return 'This month';
    return 'Earlier';
  }

  Future<void> _refresh() async {
    final auth = context.read<AuthProvider>();
    final companyId = auth.currentUser?.companyId ?? '';
    if (companyId.isEmpty) return;
    final provider = context.read<NotificationProvider>();
    provider.initialize(companyId: companyId);
    await _rescan();
  }

  /// Runs an immediate scan, bypassing the resume throttle — an explicit pull
  /// means "check now".
  Future<void> _rescan() async {
    final provider = context.read<NotificationProvider>();
    final found = await provider.runScan(
      products: _products(),
      batches: _batches(),
      invoices: _invoices(),
      purchaseOrders: _orders(),
      symbol: Money.symbolOf(context, listen: false),
      force: true,
    );
    if (!mounted) return;
    if (found == 0 && provider.unreadCount == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('All clear. Nothing needs attention.')),
      );
    }
  }

  /// Reads one provider's list, tolerating a provider that is missing or has
  /// not initialised — a scan on partial data is better than no scan.
  List<T> _read<T>(List<T> Function() get) {
    try {
      return get();
    } catch (_) {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<NotificationProvider>();
    final all = provider.notifications;
    final visible = provider.filtered(
      type: _typeFilter,
      unreadOnly: _unreadOnly,
    );
    final isAdmin = context.read<AuthProvider>().currentUser?.isAdmin ?? false;

    // Surface a write failure once, then clear it so it does not stick.
    final error = provider.errorMessage;
    if (error != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error), backgroundColor: AppTheme.dangerColor),
        );
        provider.clearError();
      });
    }

    return AppScreenScaffold(
      icon: Icons.notifications_rounded,
      title: 'Alerts',
      subtitle: provider.unreadCount > 0
          ? '${provider.unreadCount} not read yet'
          : null,
      maxWidth: _width,
      constrainWidth: !Desk.of(context),
      isLoading: provider.isLoading,
      shimmerLayout: ShimmerLayout.listTile,
      isEmpty: all.isEmpty,
      emptyState: EmptyStateWidget(
        icon: Icons.notifications_rounded,
        title: 'Nothing needs your attention',
        buttonText: 'Check now',
        onButtonPressed: _rescan,
        subtitle:
            'You see alerts here when stock is low or finished, a batch is '
            'about to expire, a payment is late or an order is late. Choose '
            'the ones you want in Settings.',
      ),
      actions: [
        IconButton(
          tooltip: 'Settings for alerts',
          icon: const Icon(Icons.tune_rounded, size: 20),
          onPressed: () =>
              Navigator.pushNamed(context, AppRoutes.notificationSettings),
        ),
        if (provider.unreadCount > 0)
          if (Desk.of(context))
            TextButton.icon(
              onPressed: provider.markAllRead,
              icon: const Icon(Icons.done_all_rounded, size: 20),
              label: const Text('Mark all read'),
            )
          else
            // An icon: the words left the page's own title no room on a phone.
            IconButton(
              tooltip: 'Mark all read',
              icon: const Icon(Icons.done_all_rounded, size: 24),
              onPressed: () {
                HapticFeedback.lightImpact();
                provider.markAllRead();
              },
            ),
      ],
      body: PageWidth(
        width: _width,
        child: RefreshIndicator(
          color: AppTheme.primary(context),
          onRefresh: _refresh,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Filters(
                types: provider.presentTypes,
                selectedType: _typeFilter,
                unreadOnly: _unreadOnly,
                unreadByType: provider.unreadByType,
                onTypeChanged: (t) => setState(() => _typeFilter = t),
                onUnreadChanged: (v) => setState(() => _unreadOnly = v),
              ),
              Expanded(
                child: visible.isEmpty
                    ? _FilteredEmpty(
                        onClear: () => setState(() {
                          _typeFilter = null;
                          _unreadOnly = false;
                        }),
                      )
                    : Desk.of(context)
                    ? _buildTable(visible, provider, isAdmin)
                    : _buildList(visible, provider, isAdmin),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The product an alert is about, when that is known.
  ProductModel? Function(AppNotificationModel) _productOf() {
    final products = {for (final p in _products()) p.id: p};
    final batches = {for (final b in _batches()) b.id: b.productId};
    return (n) => switch (n.entityType) {
      'product' => products[n.entityId],
      'batch' => products[batches[n.entityId]],
      _ => null,
    };
  }

  /// One line for each alert, with what it is about beside it.
  Widget _buildTable(
    List<AppNotificationModel> visible,
    NotificationProvider provider,
    bool isAdmin,
  ) {
    final productOf = _productOf();
    context.watch<BillingProvider>();
    // Beside an open record there is room for the button but not for its words.
    final words = MediaQuery.sizeOf(context).width >= 900;
    final letters = MediaQuery.textScalerOf(context).scale(1);
    return Records<AppNotificationModel>(
      records: visible,
      idOf: (n) => n.id,
      onOpen: (n) => _openBeside(n, provider),
      groupOf: (n) => _dayBucket(n.timestamp),
      top: 4,
      rowHeight: 58,
      card: (_, n) => _buildCard(n, provider, productOf(n), isAdmin),
      columns: [
        RecordColumn(
          'What',
          flex: 5,
          cell: (_, n) => _AlertCell(
            notification: n,
            product: productOf(n),
            icon: typeIcon(n.type),
            color: typeColor(n),
            isOpening: _openingId == n.id,
          ),
        ),
        RecordColumn(
          'Kind',
          width: 164,
          from: 960,
          by: (n) => AlertType.label(n.type).toLowerCase(),
          cell: (_, n) => TextCell(AlertType.label(n.type)),
        ),
        RecordColumn(
          'When',
          width: 108,
          by: (n) => n.timestamp,
          cell: (_, n) => TextCell(relativeTime(n.timestamp)),
        ),
        RecordColumn(
          '',
          // Words grow with the letters, pictures do not.
          width: (words ? 158 : 48 / letters) + (isAdmin ? 40 / letters : 0),
          end: true,
          cell: (context, n) => Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (_actionOf(n) case final action?)
                if (words)
                  Flexible(
                    child: _ActionButton(action, onPressed: () => _act(n)),
                  )
                else
                  IconButton(
                    tooltip: action,
                    icon: Icon(
                      action == 'I have paid'
                          ? Icons.check_circle_rounded
                          : Icons.chat_rounded,
                      size: 20,
                    ),
                    onPressed: () => _act(n),
                  ),
              // On a phone one wipes the alert away.
              if (isAdmin)
                SizedBox(
                  width: 40,
                  child: PopupMenuButton<VoidCallback>(
                    tooltip: 'More',
                    icon: Icon(
                      Icons.more_vert_rounded,
                      size: 20,
                      color: AppTheme.iconMute(context),
                    ),
                    onSelected: (run) => run(),
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: () => provider.delete(n.id),
                        child: Text(
                          'Delete',
                          style: TextStyle(color: AppTheme.danger(context)),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// The record an alert is about opens beside the alerts, so that one can go
  /// through them. A list it leads to opens as a page.
  Future<void> _openBeside(
    AppNotificationModel n,
    NotificationProvider provider,
  ) async {
    final (route, argument) = switch (n.entityType) {
      _ when n.entityId.isEmpty => (null, null),
      'invoice' => (AppRoutes.invoiceDetail, n.entityId),
      'purchase_order' => (AppRoutes.purchaseOrderDetail, n.entityId),
      'sales_order' => (AppRoutes.salesOrderDetail, n.entityId),
      'product' => switch (_productOf()(n)) {
        // Not among those that are loaded. It has to be looked up.
        null => (null, null),
        final product => (AppRoutes.productDetail, product),
      },
      _ => (null, null),
    };
    if (route == null) return _handleTap(n, provider);
    if (!n.isRead) provider.markRead(n.id);
    openRecord(context, route, arguments: argument, id: n.id);
  }

  Widget _buildList(
    List<AppNotificationModel> visible,
    NotificationProvider provider,
    bool isAdmin,
  ) {
    final productOf = _productOf();
    // Newest first, so the days come out in order too.
    final days = <String, List<AppNotificationModel>>{};
    for (final n in visible) {
      (days[_dayBucket(n.timestamp)] ??= []).add(n);
    }

    final side = Responsive.horizontalPadding(context);

    return CustomScrollView(
      slivers: [
        for (final MapEntry(key: day, value: alerts) in days.entries) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 14, side, 8),
            sliver: SliverToBoxAdapter(
              child: Text(day, style: Theme.of(context).textTheme.titleLarge),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: side),
            sliver: PanelSliver(
              count: alerts.length,
              indent: 70,
              row: (i) => _buildRow(
                alerts[i],
                provider,
                product: productOf(alerts[i]),
                canDelete: isAdmin,
              ),
            ),
          ),
        ],
        const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
      ],
    );
  }

  /// An alert by itself, in a page too narrow for a table.
  Widget _buildCard(
    AppNotificationModel n,
    NotificationProvider provider,
    ProductModel? product,
    bool isAdmin,
  ) => GlassPanel(
    useContentVariant: true,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      child: Material(
        type: MaterialType.transparency,
        child: _buildRow(n, provider, product: product, canDelete: isAdmin),
      ),
    ),
  );

  Widget _buildRow(
    AppNotificationModel n,
    NotificationProvider provider, {
    required ProductModel? product,
    required bool canDelete,
  }) => _AlertRow(
    key: ValueKey(n.id),
    notification: n,
    product: product,
    icon: typeIcon(n.type),
    color: typeColor(n),
    relativeTime: relativeTime(n.timestamp),
    canDelete: canDelete,
    isOpening: _openingId == n.id,
    onTap: () =>
        Desk.of(context) ? _openBeside(n, provider) : _handleTap(n, provider),
    action: _actionOf(n),
    onAction: () => _act(n),
    onDelete: () async {
      HapticFeedback.mediumImpact();
      return provider.delete(n.id);
    },
  );

  /// The bill an alert is about, when it is here.
  InvoiceModel? _billOf(AppNotificationModel n) =>
      n.type != AlertType.invoiceOverdue || n.entityId.isEmpty
      ? null
      : _invoices().where((i) => i.id == n.entityId).firstOrNull;

  /// What can be done about an alert at once, in words. Null when there is
  /// nothing: "7 bills are late" is not one message to one person.
  String? _actionOf(AppNotificationModel n) {
    if (n.type == AlertType.lowStock || n.type == AlertType.outOfStock) {
      if (!BuyRights.of(context, listen: false).write ||
          !pageIsOpen(context, AppRoutes.purchaseOrders, listen: false)) {
        return null;
      }
      return n.entityId.isEmpty ? 'What to buy' : 'Put on the list';
    }
    final bill = _billOf(n);
    if (bill == null || bill.outstanding <= 0) return null;
    if (bill.isSales) return 'Remind on WhatsApp';
    final may =
        context.read<AuthProvider>().currentUser?.hasPermission(
          AppPermissions.recordPayments,
        ) ??
        false;
    // The shop owes this one. A reminder would ask the supplier for it.
    return bill.isPurchase && may ? 'I have paid' : null;
  }

  Future<void> _act(AppNotificationModel n) async {
    if (_billOf(n) case final bill?) {
      if (bill.isSales) return remindOfBill(context, bill);
      await showTakeMoney(context, KhataParty.ofBill(bill), first: bill.id);
      return;
    }

    final products = _products();
    if (n.entityId.isNotEmpty) {
      ProductModel? product;
      for (final p in products) {
        if (p.id == n.entityId) {
          product = p;
          break;
        }
      }
      if (product == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Product is no longer available.')),
        );
        return;
      }
      await putOnList(context, [product]);
      return;
    }

    final low = products.where((p) => p.needsReorder).toList();
    if (low.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nothing is low on stock right now.')),
      );
      return;
    }
    await Navigator.of(context).pushNamed(AppRoutes.purchaseOrders);
  }

  Future<void> _handleTap(
    AppNotificationModel n,
    NotificationProvider provider,
  ) async {
    HapticFeedback.selectionClick();
    if (!n.isRead) provider.markRead(n.id);
    if (!NotificationRouting.isActionable(n.entityType) && n.entityId.isEmpty) {
      return;
    }
    setState(() => _openingId = n.id);
    try {
      await NotificationRouting.open(
        context,
        entityType: n.entityType,
        entityId: n.entityId,
      );
    } finally {
      if (mounted) setState(() => _openingId = null);
    }
  }

  // The scan derives alerts from data other providers already hold, so it
  // costs no extra reads.
  List<ProductModel> _products() =>
      _read(() => context.read<ProductProvider>().analyticsProducts);

  List<BatchModel> _batches() =>
      _read(() => context.read<BatchProvider>().batches);

  List<InvoiceModel> _invoices() =>
      _read(() => context.read<BillingProvider>().invoices);

  List<PurchaseOrderModel> _orders() =>
      _read(() => context.read<PurchaseOrderProvider>().orders);
}

class _Filters extends StatelessWidget {
  const _Filters({
    required this.types,
    required this.selectedType,
    required this.unreadOnly,
    required this.unreadByType,
    required this.onTypeChanged,
    required this.onUnreadChanged,
  });

  final List<String> types;
  final String? selectedType;
  final bool unreadOnly;
  final Map<String, int> unreadByType;
  final ValueChanged<String?> onTypeChanged;
  final ValueChanged<bool> onUnreadChanged;

  @override
  Widget build(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    final chips = [
      FilterChip(
        label: const Text('Unread only'),
        selected: unreadOnly,
        onSelected: onUnreadChanged,
      ),
      // One type of alert is not worth more choices.
      if (types.length > 1 || selectedType != null) ...[
        ChoiceChip(
          label: const Text('All'),
          selected: selectedType == null,
          onSelected: (_) => onTypeChanged(null),
        ),
        for (final type in types)
          ChoiceChip(
            label: Text(switch (unreadByType[type] ?? 0) {
              0 => AlertType.label(type),
              final count => '${AlertType.label(type)} ($count)',
            }),
            selected: selectedType == type,
            onSelected: (_) =>
                onTypeChanged(selectedType == type ? null : type),
          ),
      ],
    ];
    if (Desk.of(context)) return ListTools(chips: chips);
    if (!Responsive.isMobile(context)) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: side),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Wrap(spacing: 8, children: chips),
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: side),
      child: Row(spacing: 8, children: chips),
    );
  }
}

class _FilteredEmpty extends StatelessWidget {
  const _FilteredEmpty({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    // Must stay scrollable so pull-to-refresh still works with no rows.
    return ListView(
      children: [
        EmptyStateWidget(
          icon: Icons.filter_alt_off_rounded,
          title: 'Nothing here',
          subtitle: 'No alert like that right now.',
          buttonText: 'Show all',
          onButtonPressed: onClear,
        ),
      ],
    );
  }
}

/// One alert: what it is about, what is wrong, and what can be done.
class _AlertRow extends StatelessWidget {
  final AppNotificationModel notification;

  /// The product it is about, when that is known.
  final ProductModel? product;
  final IconData icon;
  final Color color;
  final String relativeTime;
  final bool canDelete;
  final bool isOpening;
  final VoidCallback onTap;

  /// What can be done about it at once, in words.
  final String? action;
  final VoidCallback onAction;
  final Future<bool> Function() onDelete;

  const _AlertRow({
    super.key,
    required this.notification,
    required this.product,
    required this.icon,
    required this.color,
    required this.relativeTime,
    required this.canDelete,
    required this.isOpening,
    required this.onTap,
    required this.onDelete,
    required this.onAction,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    // Rules restrict deletes to admins. Offering the swipe to everyone made the
    // row vanish and then reappear when the write bounced, so staff get a
    // non-dismissible row instead.
    if (!canDelete) return _row(context);

    return Dismissible(
      key: Key(notification.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: AppTheme.tint(context, AppTheme.danger(context)),
        child: Icon(Icons.delete_rounded, color: AppTheme.danger(context)),
      ),
      // confirmDismiss, not onDismissed: the row only leaves the tree once
      // the server has actually accepted the delete.
      confirmDismiss: (_) => onDelete(),
      // Not see-through, or the red ground shines up between the words.
      child: Material(
        color: AppTheme.glassContent(context),
        child: _row(context),
      ),
    );
  }

  Widget _row(BuildContext context) {
    final isUnread = !notification.isRead;
    final accent = AppTheme.adaptiveAccent(context, color);
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.35,
      color: AppTheme.textSec(context),
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 12, 14, action == null ? 12 : 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _AlertPicture(
              notification: notification,
              product: product,
              icon: icon,
              color: color,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Never cut short. What is wrong comes after the name, and a
                  // long name would leave only the colour of the dot to say it.
                  Text(
                    notification.title,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.3,
                      fontWeight: isUnread ? FontWeight.w600 : FontWeight.w400,
                      color: isUnread
                          ? AppTheme.textPri(context)
                          : AppTheme.textSec(context),
                    ),
                  ),
                  if (notification.message.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(notification.message, style: quiet),
                  ],
                  if (action case final action?)
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(relativeTime, style: quiet),
                        _ActionButton(action, onPressed: onAction),
                      ],
                    )
                  else ...[
                    const SizedBox(height: 2),
                    Text(relativeTime, style: quiet),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            _AlertMark(unread: isUnread, isOpening: isOpening, color: accent),
          ],
        ),
      ),
    );
  }
}

/// A dot while nobody has read it, a circle while what it is about is looked up.
class _AlertMark extends StatelessWidget {
  const _AlertMark({
    required this.unread,
    required this.isOpening,
    required this.color,
  });

  final bool unread;
  final bool isOpening;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 14,
    height: 20,
    child: Center(
      child: isOpening
          ? SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          : unread
          ? Semantics(
              label: 'Not read yet',
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            )
          : null,
    ),
  );
}

/// The product an alert is about, or the kind of alert.
class _AlertPicture extends StatelessWidget {
  const _AlertPicture({
    required this.notification,
    required this.product,
    required this.icon,
    required this.color,
    this.size = 44,
  });

  final AppNotificationModel notification;
  final ProductModel? product;
  final IconData icon;
  final Color color;
  final double size;

  /// "Salted Peanuts 200g (SP-2406) has expired" is about Salted Peanuts 200g.
  static final _verdict = RegExp(
    r'( \([^)]*\))? (is out of stock|is running low|has expired|expires soon)$',
  );

  @override
  Widget build(BuildContext context) {
    if (product case final product?) {
      return ProductAvatar.of(product, size: size);
    }
    final n = notification;
    final aboutOne = n.entityType == 'product' || n.entityType == 'batch';
    if (aboutOne && n.entityId.isNotEmpty) {
      return ProductAvatar(
        look: ProductLook.named(n.title.replaceFirst(_verdict, '')),
        size: size,
      );
    }
    return ToyBlock(icon: icon, color: color, size: size);
  }
}

/// What can be done about an alert at once.
class _ActionButton extends StatelessWidget {
  const _ActionButton(this.words, {required this.onPressed});

  final String words;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      textStyle: const TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    ),
    child: Text(words),
  );
}

/// An alert in the table. Its words have two lines: what is wrong comes after
/// the name, and a long name would leave no room for it in one.
class _AlertCell extends StatelessWidget {
  const _AlertCell({
    required this.notification,
    required this.product,
    required this.icon,
    required this.color,
    required this.isOpening,
  });

  final AppNotificationModel notification;
  final ProductModel? product;
  final IconData icon;
  final Color color;
  final bool isOpening;

  @override
  Widget build(BuildContext context) {
    final unread = !notification.isRead;
    return Row(
      children: [
        _AlertMark(
          unread: unread,
          isOpening: isOpening,
          color: AppTheme.adaptiveAccent(context, color),
        ),
        const SizedBox(width: 8),
        _AlertPicture(
          notification: notification,
          product: product,
          icon: icon,
          color: color,
          size: 36,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                notification.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.3,
                  fontWeight: unread ? FontWeight.w600 : FontWeight.w400,
                  color: unread
                      ? AppTheme.textPri(context)
                      : AppTheme.textSec(context),
                ),
              ),
              if (notification.message.isNotEmpty)
                Text(
                  notification.message,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: AppTheme.textTer(context),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
