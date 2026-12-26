import '../models/batch_model.dart';
import '../models/invoice_model.dart';
import '../models/product_model.dart';
import '../models/purchase_order_model.dart';
import '../utils/currency.dart';
import '../utils/date_formats.dart';
import '../utils/goods_count.dart';

/// How loud an alert is. Drives icon, colour, and whether it is allowed to
/// raise a system-tray notification.
enum AlertSeverity { info, warning, critical }

/// Stable identifiers for the alert kinds this engine can raise. Stored on the
/// notification document as `type`, so renaming one orphans existing rows —
/// add a new value instead.
class AlertType {
  static const String outOfStock = 'out_of_stock';
  static const String lowStock = 'low_stock';
  static const String batchExpired = 'batch_expired';
  static const String batchExpiring = 'batch_expiring';
  static const String invoiceOverdue = 'invoice_overdue';
  static const String purchaseOrderOverdue = 'po_overdue';

  /// Somebody came into the shop with a code. Written by `PeopleService`, not by
  /// the engine, and only for whoever may add and remove people.
  static const String personJoined = 'user_joined';

  /// Every type the engine emits, in the order the settings screen lists them.
  static const List<String> all = [
    outOfStock,
    lowStock,
    batchExpiring,
    batchExpired,
    invoiceOverdue,
    purchaseOrderOverdue,
  ];

  /// The types someone can act on, given whether they can see products,
  /// batch expiry, invoices (billing on and the permission) and purchase
  /// orders.
  static Set<String> relevantFor({
    required bool products,
    required bool batches,
    required bool invoices,
    required bool purchaseOrders,
    bool people = false,
  }) => {
    if (products) ...[outOfStock, lowStock],
    if (batches) ...[batchExpiring, batchExpired],
    if (invoices) invoiceOverdue,
    if (purchaseOrders) purchaseOrderOverdue,
    if (people) personJoined,
  };

  /// The name of [type] on a switch and on a filter. It has to read well after
  /// "Tell me:" and in "Should I tell you about ...?" too: the setup asks so.
  static String label(String type) => switch (type) {
    outOfStock => 'Out of stock',
    lowStock => 'Low stock',
    batchExpired => 'Expired stock',
    batchExpiring => 'Stock that expires soon',
    invoiceOverdue => 'Late invoices',
    purchaseOrderOverdue => 'Goods that are late',
    personJoined => 'New people',
    _ => 'Other',
  };

  static String description(String type) => switch (type) {
    outOfStock => 'A product has no stock left to sell.',
    lowStock => 'A product is at or below its low stock limit.',
    batchExpired => 'It is past its date and must come off the shelf.',
    batchExpiring => 'There is still time to sell it first.',
    invoiceOverdue => 'An invoice was not paid in time.',
    purchaseOrderOverdue =>
      'What you asked a supplier for did not come in time.',
    _ => '',
  };
}

/// An alert the engine believes should exist right now.
///
/// [id] doubles as the Firestore document id and the dedupe key, so writing the
/// same candidate twice is a no-op rather than a duplicate row. It embeds a
/// time bucket (see [NotificationEngine._bucket]) so a condition that stays
/// true re-raises at most once per cooldown window instead of every scan.
class NotificationCandidate {
  const NotificationCandidate({
    required this.id,
    required this.type,
    required this.title,
    required this.severity,
    this.message = '',
    this.entityType = '',
    this.entityId = '',
  });

  final String id;
  final String type;
  final String title;
  final String message;
  final AlertSeverity severity;
  final String entityType;
  final String entityId;

  @override
  String toString() => 'NotificationCandidate($id)';
}

/// Tunables for a scan. Mirrors what the notification settings screen exposes.
class AlertScanConfig {
  const AlertScanConfig({
    this.enabledTypes = const {
      AlertType.outOfStock,
      AlertType.lowStock,
      AlertType.batchExpiring,
      AlertType.batchExpired,
      AlertType.invoiceOverdue,
      AlertType.purchaseOrderOverdue,
    },
    this.expiryWarningDays = 30,
    this.summaryThreshold = 5,
    this.maxPerType = 5,
    this.symbol = Money.fallbackSymbol,
  });

  /// Alert types the user still wants. Anything outside this set is skipped
  /// before any work is done for it.
  final Set<String> enabledTypes;

  /// A batch expiring within this many days is worth warning about.
  final int expiryWarningDays;

  /// Above this many findings of one type, the engine emits a single summary
  /// row instead of one row per item — the difference between a useful inbox
  /// and 300 unread notifications after the first Excel import.
  final int summaryThreshold;

  /// Hard cap on individual rows per type, applied when under
  /// [summaryThreshold] is not what happened but a summary is undesirable.
  final int maxPerType;

  /// The shop's money, for alerts that say how much.
  final String symbol;

  AlertScanConfig copyWith({
    Set<String>? enabledTypes,
    int? expiryWarningDays,
    int? summaryThreshold,
    int? maxPerType,
    String? symbol,
  }) {
    return AlertScanConfig(
      enabledTypes: enabledTypes ?? this.enabledTypes,
      expiryWarningDays: expiryWarningDays ?? this.expiryWarningDays,
      summaryThreshold: summaryThreshold ?? this.summaryThreshold,
      maxPerType: maxPerType ?? this.maxPerType,
      symbol: symbol ?? this.symbol,
    );
  }
}

/// Derives in-app alerts from data the app has already loaded.
///
/// Deliberately pure: it takes plain model lists and returns candidates, with
/// no Firestore, no clock of its own (callers pass [now]), and no side effects.
/// That keeps the interesting part — what counts as an alert and how often it
/// may repeat — unit-testable without the network.
class NotificationEngine {
  const NotificationEngine();

  /// Cooldown per type. A condition that stays true re-raises once per window
  /// rather than on every scan.
  static const Map<String, int> _cooldownDays = {
    AlertType.outOfStock: 3,
    AlertType.lowStock: 3,
    AlertType.batchExpiring: 7,
    AlertType.batchExpired: 7,
    AlertType.invoiceOverdue: 7,
    AlertType.purchaseOrderOverdue: 7,
  };

  /// Which bucket [now] falls in for [type]. Two scans in the same bucket
  /// produce identical candidate ids, so the second one writes nothing.
  static int _bucket(String type, DateTime now) {
    final cooldown = _cooldownDays[type] ?? 1;
    final days = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(1970)).inDays;
    return days ~/ cooldown;
  }

  /// Firestore document ids may not contain '/' and may not be '.' or '..'.
  /// Model ids are Firestore ids already, but user-supplied fallbacks (an
  /// invoice number, say) are not, so everything gets scrubbed.
  static String _safeSegment(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return cleaned.isEmpty ? 'unknown' : cleaned;
  }

  static String _id(String type, String key, DateTime now) =>
      '${type}__${_safeSegment(key)}__${_bucket(type, now)}';

  /// Everything that should be alerted on, given this snapshot of the data.
  ///
  /// Pass whatever is loaded; empty lists simply contribute nothing. [now] is
  /// injected so tests can pin the clock.
  List<NotificationCandidate> scan({
    required DateTime now,
    List<ProductModel> products = const [],
    List<BatchModel> batches = const [],
    List<InvoiceModel> invoices = const [],
    List<PurchaseOrderModel> purchaseOrders = const [],
    AlertScanConfig config = const AlertScanConfig(),
  }) {
    return [
      ..._stockAlerts(now: now, products: products, config: config),
      ..._batchAlerts(
        now: now,
        batches: batches,
        products: products,
        config: config,
      ),
      ..._invoiceAlerts(now: now, invoices: invoices, config: config),
      ..._orderAlerts(now: now, orders: purchaseOrders, config: config),
    ];
  }

  /// Collapses [items] into either one row each or a single summary row,
  /// depending on how many there are. [summaryBuilder] is only called when the
  /// count is over the threshold, so callers can build the summary lazily.
  List<NotificationCandidate> _collapse<T>({
    required String type,
    required List<T> items,
    required DateTime now,
    required AlertScanConfig config,
    required NotificationCandidate Function(T item) itemBuilder,
    required NotificationCandidate Function(int count) summaryBuilder,
  }) {
    if (items.isEmpty) return const [];
    if (items.length > config.summaryThreshold) {
      return [summaryBuilder(items.length)];
    }
    return items.take(config.maxPerType).map(itemBuilder).toList();
  }

  String _summaryId(String type, DateTime now) => _id(type, 'summary', now);

  List<NotificationCandidate> _stockAlerts({
    required DateTime now,
    required List<ProductModel> products,
    required AlertScanConfig config,
  }) {
    final out = <NotificationCandidate>[];

    if (config.enabledTypes.contains(AlertType.outOfStock)) {
      // isOutOfStock is availability-based (on-hand minus held), which is what
      // a picker actually cares about.
      final empty = products.where((p) => p.isOutOfStock).toList();
      out.addAll(
        _collapse(
          type: AlertType.outOfStock,
          items: empty,
          now: now,
          config: config,
          itemBuilder: (p) => NotificationCandidate(
            id: _id(AlertType.outOfStock, p.id, now),
            type: AlertType.outOfStock,
            title: '${p.name} is out of stock',
            message: 'No stock to sell or send.',
            severity: AlertSeverity.critical,
            entityType: 'product',
            entityId: p.id,
          ),
          summaryBuilder: (count) => NotificationCandidate(
            id: _summaryId(AlertType.outOfStock, now),
            type: AlertType.outOfStock,
            title: '$count products are out of stock',
            message: 'Tap to see them and buy again.',
            severity: AlertSeverity.critical,
            entityType: 'low_stock_list',
          ),
        ),
      );
    }

    if (config.enabledTypes.contains(AlertType.lowStock)) {
      // isLowStock excludes the zero case so a product never raises both a
      // low-stock and an out-of-stock alert for the same scan.
      final low = products.where((p) => p.isLowStock).toList();
      out.addAll(
        _collapse(
          type: AlertType.lowStock,
          items: low,
          now: now,
          config: config,
          itemBuilder: (p) => NotificationCandidate(
            id: _id(AlertType.lowStock, p.id, now),
            type: AlertType.lowStock,
            title: '${p.name} is running low',
            message:
                '${p.formatQuantity(p.availableQuantity)} left · limit '
                '${p.lowStockThreshold}',
            severity: AlertSeverity.warning,
            entityType: 'product',
            entityId: p.id,
          ),
          summaryBuilder: (count) => NotificationCandidate(
            id: _summaryId(AlertType.lowStock, now),
            type: AlertType.lowStock,
            title: '$count products are running low',
            message: 'Tap to see what to buy again.',
            severity: AlertSeverity.warning,
            entityType: 'low_stock_list',
          ),
        ),
      );
    }

    return out;
  }

  List<NotificationCandidate> _batchAlerts({
    required DateTime now,
    required List<BatchModel> batches,
    required List<ProductModel> products,
    required AlertScanConfig config,
  }) {
    final out = <NotificationCandidate>[];
    // A recalled or already-written-off batch is not news.
    final active = batches
        .where((b) => b.status == BatchStatus.active && b.quantity > 0)
        .toList();
    // A batch does not say what it is counted in, its product does. The same
    // words as on its card.
    String howMany(BatchModel b) =>
        products
            .where((p) => p.id == b.productId)
            .firstOrNull
            ?.formatQuantity(b.quantity) ??
        piecesSaid(b.quantity);

    if (config.enabledTypes.contains(AlertType.batchExpired)) {
      final expired = active.where((b) => b.expiryDate.isBefore(now)).toList()
        ..sort((a, b) => a.expiryDate.compareTo(b.expiryDate));
      out.addAll(
        _collapse(
          type: AlertType.batchExpired,
          items: expired,
          now: now,
          config: config,
          itemBuilder: (b) => NotificationCandidate(
            id: _id(AlertType.batchExpired, b.id, now),
            type: AlertType.batchExpired,
            title: '${_batchLabel(b)} has expired',
            message:
                '${howMany(b)} ${b.quantity == 1 ? 'is' : 'are'} still on the '
                'shelf list.',
            severity: AlertSeverity.critical,
            entityType: 'batch',
            entityId: b.id,
          ),
          summaryBuilder: (count) => NotificationCandidate(
            id: _summaryId(AlertType.batchExpired, now),
            type: AlertType.batchExpired,
            title: '$count batches have expired',
            message: 'Tap to see them, and take them off the shelf.',
            severity: AlertSeverity.critical,
            entityType: 'expiry_list',
          ),
        ),
      );
    }

    if (config.enabledTypes.contains(AlertType.batchExpiring)) {
      final cutoff = now.add(Duration(days: config.expiryWarningDays));
      final soon =
          active
              .where(
                (b) =>
                    !b.expiryDate.isBefore(now) &&
                    b.expiryDate.isBefore(cutoff),
              )
              .toList()
            ..sort((a, b) => a.expiryDate.compareTo(b.expiryDate));
      out.addAll(
        _collapse(
          type: AlertType.batchExpiring,
          items: soon,
          now: now,
          config: config,
          itemBuilder: (b) {
            // An alert is written once and read for a week. "In 3 days" is old
            // the next morning, the date is not.
            final on = AppDates.shortDay.format(b.expiryDate);
            final when = switch (AppDates.daysUntil(b.expiryDate, now: now)) {
              <= 0 => 'today',
              1 => 'tomorrow',
              final days => 'in $days days',
            };
            return NotificationCandidate(
              id: _id(AlertType.batchExpiring, b.id, now),
              type: AlertType.batchExpiring,
              title: '${_batchLabel(b)} expires soon',
              message: 'Expires $when, on $on · ${howMany(b)}',
              severity: AlertSeverity.warning,
              entityType: 'batch',
              entityId: b.id,
            );
          },
          summaryBuilder: (count) => NotificationCandidate(
            id: _summaryId(AlertType.batchExpiring, now),
            type: AlertType.batchExpiring,
            title:
                '$count batches expire in the next '
                '${config.expiryWarningDays} days',
            message: 'Tap to see them, and sell them first.',
            severity: AlertSeverity.warning,
            entityType: 'expiry_list',
          ),
        ),
      );
    }

    return out;
  }

  static String _batchLabel(BatchModel b) {
    if (b.productName.isNotEmpty && b.batchNumber.isNotEmpty) {
      return '${b.productName} (${b.batchNumber})';
    }
    if (b.productName.isNotEmpty) return b.productName;
    if (b.batchNumber.isNotEmpty) return 'Batch ${b.batchNumber}';
    return 'A batch';
  }

  List<NotificationCandidate> _invoiceAlerts({
    required DateTime now,
    required List<InvoiceModel> invoices,
    required AlertScanConfig config,
  }) {
    if (!config.enabledTypes.contains(AlertType.invoiceOverdue)) {
      return const [];
    }
    // Something is left to pay, a day was agreed, and it is here or went by.
    // Without the day every bill on credit was an alert the minute it was made.
    List<InvoiceModel> late(bool Function(InvoiceModel) kind) => [
      for (final i in invoices)
        if (kind(i) &&
            !i.isPaid &&
            i.outstanding > 0 &&
            i.hasPayDay &&
            AppDates.daysUntil(i.dueDate, now: now) <= 0)
          i,
    ]..sort((a, b) => a.dueDate.compareTo(b.dueDate));

    String money(num amount) => Money.short(config.symbol, amount);
    String since(InvoiceModel i) => [
      // Nobody is late on the day itself.
      if (i.daysLate(now: now) == 0)
        'Today is the day'
      else
        i.ageWords(now: now),
      i.invoiceNumber,
    ].join(' · ');
    double sum(List<InvoiceModel> bills) =>
        bills.fold(0.0, (sum, i) => sum + i.outstanding);

    // Money to get and money to give are two different things to do. One alert
    // for both offered to remind a supplier of what the shop owes them.
    final collect = late((i) => i.isSales);
    final pay = late((i) => i.isPurchase);
    return [
      ..._collapse(
        type: AlertType.invoiceOverdue,
        items: collect,
        now: now,
        config: config,
        itemBuilder: (i) => NotificationCandidate(
          id: _id(AlertType.invoiceOverdue, i.id, now),
          type: AlertType.invoiceOverdue,
          title:
              '${i.customerName.trim().isEmpty ? 'A customer' : i.customerName.trim()} '
              'has ${money(i.outstanding)} left to pay',
          message: since(i),
          severity: AlertSeverity.warning,
          entityType: 'invoice',
          entityId: i.id,
        ),
        summaryBuilder: (count) => NotificationCandidate(
          id: _summaryId(AlertType.invoiceOverdue, now),
          type: AlertType.invoiceOverdue,
          title: '$count bills are late, ${money(sum(collect))} in all',
          message: 'Tap to see who has to pay.',
          severity: AlertSeverity.warning,
          entityType: 'invoice_list',
        ),
      ),
      ..._collapse(
        type: AlertType.invoiceOverdue,
        items: pay,
        now: now,
        config: config,
        itemBuilder: (i) => NotificationCandidate(
          id: _id(AlertType.invoiceOverdue, i.id, now),
          type: AlertType.invoiceOverdue,
          title:
              'Pay ${i.vendorName.trim().isEmpty ? 'a supplier' : i.vendorName.trim()} '
              '${money(i.outstanding)}',
          message: since(i),
          severity: AlertSeverity.warning,
          entityType: 'invoice',
          entityId: i.id,
        ),
        summaryBuilder: (count) => NotificationCandidate(
          id: _id(AlertType.invoiceOverdue, 'summary_to_pay', now),
          type: AlertType.invoiceOverdue,
          title: 'Pay $count supplier bills, ${money(sum(pay))} in all',
          message: 'Tap to see whom.',
          severity: AlertSeverity.warning,
          entityType: 'invoice_list',
        ),
      ),
    ];
  }

  List<NotificationCandidate> _orderAlerts({
    required DateTime now,
    required List<PurchaseOrderModel> orders,
    required AlertScanConfig config,
  }) {
    if (!config.enabledTypes.contains(AlertType.purchaseOrderOverdue)) {
      return const [];
    }
    // Only orders actually placed with a vendor can be late; drafts and
    // fully-received ones cannot.
    final late =
        orders
            .where(
              (o) =>
                  (o.status == POStatus.sent || o.status == POStatus.partial) &&
                  o.expectedDate.isBefore(now),
            )
            .toList()
          ..sort((a, b) => a.expectedDate.compareTo(b.expectedDate));

    return _collapse(
      type: AlertType.purchaseOrderOverdue,
      items: late,
      now: now,
      config: config,
      itemBuilder: (o) {
        final late = -AppDates.daysUntil(o.expectedDate, now: now);
        final from = o.vendorName.isEmpty ? 'a supplier' : o.vendorName;
        return NotificationCandidate(
          id: _id(AlertType.purchaseOrderOverdue, o.id, now),
          type: AlertType.purchaseOrderOverdue,
          title: late <= 0
              ? 'Order from $from should come today'
              : 'Order from $from is late',
          message: switch (late) {
            <= 0 => '',
            1 => 'It should have come yesterday',
            _ => 'It should have come $late days ago',
          },
          severity: AlertSeverity.info,
          entityType: 'purchase_order',
          entityId: o.id,
        );
      },
      summaryBuilder: (count) => NotificationCandidate(
        id: _summaryId(AlertType.purchaseOrderOverdue, now),
        type: AlertType.purchaseOrderOverdue,
        title: '$count orders from suppliers are late',
        message: 'Tap to see which ones, and call the suppliers.',
        severity: AlertSeverity.info,
        entityType: 'purchase_order_list',
      ),
    );
  }
}
