import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/billing_settings_model.dart';
import '../models/customer_model.dart';
import '../models/invoice_model.dart';
import '../models/product_model.dart';
import '../models/recurring_invoice_model.dart';
import '../services/bill_origin.dart' show BillNotDueException;
import '../services/database_service.dart';
import '../utils/bill_sums.dart';
import '../utils/error_helpers.dart';

/// What the shop brings to a bill that a schedule makes: how it charges, who the
/// customer is by now, and where the goods leave from.
///
/// A schedule can be years old. It keeps the goods and their prices; everything
/// else is as it is on the day of the bill, the GST rate of the goods with it.
class ScheduleShop {
  const ScheduleShop({
    required this.settings,
    this.customer,
    this.product,
    this.place = 'Main',
  });

  final BillingSettings settings;
  final CustomerModel? Function(String id)? customer;
  final ProductModel? Function(String id)? product;
  final String place;

  /// A schedule never asked for a rate. What it has is the usual one of the day
  /// it was written, also for goods with a rate of their own.
  InvoiceItem _asToday(InvoiceItem item) =>
      switch (product?.call(item.productId)) {
        null => item,
        final known => item.copyWith(
          taxRate: gstRateOf(known, settings),
          hsnCode: item.hsnCode.isEmpty ? known.hsnCode : null,
          unit: known.baseUnit,
        ),
      };
}

/// The outcome of a "generate everything due" run.
class RecurringRunResult {
  const RecurringRunResult({
    required this.generated,
    required this.skipped,
    required this.failures,
    this.short = const {},
  });

  /// Invoice ids created by this run.
  final List<String> generated;

  /// Schedules that turned out not to be due after all — someone else got
  /// there first, which is a normal outcome rather than an error.
  final int skipped;

  /// Schedule titles that could not be generated, with the reason.
  final Map<String, String> failures;

  /// Things of which the shop had fewer than it billed. The bills are made, and
  /// somebody should count.
  final Set<String> short;

  int get count => generated.length;

  bool get isClean => failures.isEmpty;
}

/// Recurring billing schedules.
class RecurringInvoiceProvider extends ChangeNotifier {
  RecurringInvoiceProvider({DatabaseService? databaseService})
    : _databaseService = databaseService ?? DatabaseService();

  final DatabaseService _databaseService;

  List<RecurringInvoiceModel> _schedules = [];
  bool _isLoading = false;
  bool _isBusy = false;
  String? _errorMessage;
  StreamSubscription? _subscription;

  List<RecurringInvoiceModel> get schedules => _schedules;
  bool get isLoading => _isLoading;
  bool get isBusy => _isBusy;
  String? get errorMessage => _errorMessage;

  /// Schedules owed an invoice right now.
  List<RecurringInvoiceModel> get due =>
      _schedules.where((s) => s.isDue()).toList(growable: false);

  /// Value of everything currently due, so the banner can say what generating
  /// would actually bill.
  double dueValue(ScheduleShop shop) =>
      due.fold(0.0, (acc, s) => acc + totalOf(s, shop));

  RecurringInvoiceModel? byId(String id) {
    final idx = _schedules.indexWhere((s) => s.id == id);
    return idx == -1 ? null : _schedules[idx];
  }

  void reset() {
    _subscription?.cancel();
    _subscription = null;
    _schedules = [];
    _isLoading = false;
    _isBusy = false;
    _errorMessage = null;
    notifyListeners();
  }

  void initialize({required String companyId}) {
    _databaseService.setCompanyId(companyId);
    _subscription?.cancel();
    _isLoading = true;
    notifyListeners();

    _subscription = _databaseService.getRecurringInvoices().listen(
      (schedules) {
        _schedules = schedules;
        _isLoading = false;
        notifyListeners();
      },
      onError: (error) {
        _errorMessage = friendlyError(
          error,
          fallback: 'Could not load billing schedules.',
        );
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  Future<String?> add(RecurringInvoiceModel schedule) async {
    if (_isBusy) return null;
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      return await _databaseService.addRecurringInvoice(schedule);
    } catch (e) {
      _errorMessage = friendlyError(
        e,
        fallback: 'Could not save the schedule.',
      );
      return null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> update(RecurringInvoiceModel schedule) => _guard(
    () => _databaseService.updateRecurringInvoice(schedule),
    'Could not update the schedule.',
  );

  Future<bool> remove(String id) => _guard(
    () => _databaseService.deleteRecurringInvoice(id),
    'Could not delete the schedule.',
  );

  Future<bool> setStatus(
    RecurringInvoiceModel schedule,
    RecurringInvoiceStatus status,
  ) => update(schedule.copyWith(status: status, updatedAt: DateTime.now()));

  /// Makes every bill that is due now.
  ///
  /// One after the other on purpose: the numbers come from one row, and two at
  /// once would only wait for each other.
  Future<RecurringRunResult> generateAllDue({
    required ScheduleShop shop,
    required String userId,
    required String userName,
  }) async {
    if (_isBusy) {
      return const RecurringRunResult(generated: [], skipped: 0, failures: {});
    }
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();

    final generated = <String>[];
    final failures = <String, String>{};
    final short = <String>{};
    var skipped = 0;

    try {
      for (final schedule in due) {
        try {
          final made = await _make(
            schedule: schedule,
            shop: shop,
            userId: userId,
            userName: userName,
          );
          generated.add(made.id);
          short.addAll(made.short);
        } on BillNotDueException {
          skipped++;
        } catch (e) {
          failures[_labelOf(schedule)] = friendlyError(
            e,
            fallback: 'Could not make the bill.',
          );
        }
      }
    } finally {
      _isBusy = false;
      notifyListeners();
    }

    return RecurringRunResult(
      generated: generated,
      skipped: skipped,
      failures: failures,
      short: short,
    );
  }

  /// The bill, its goods and the next day of the schedule, in one step.
  ///
  /// The goods go out as with any bill. They used to stay in the stock for ever.
  /// The customer gets them every week whether they were counted right or not, so
  /// a bill is made also when the shop has too few on paper. What was missing is
  /// told, to be counted.
  Future<({String id, List<String> short})> _make({
    required RecurringInvoiceModel schedule,
    required ScheduleShop shop,
    required String userId,
    required String userName,
  }) async {
    final bills = _databaseService.bills;
    final id = bills.newId();
    final bill = buildInvoice(
      schedule,
      schedule.nextRunAt,
      shop: shop,
      userId: userId,
      userName: userName,
    ).copyWith(id: id);
    final origin = _databaseService.scheduleOrigin(schedule);
    if (bill.isDraft) {
      await _databaseService.enforceBillLimit();
      await bills.putDown(bill, origin: origin);
      return (id: id, short: const <String>[]);
    }
    final made = await bills.post(
      invoice: bill,
      saleId: id,
      invoicePrefix: shop.settings.invoicePrefix,
      defaultLocation: shop.place,
      actingUserId: userId,
      actingUserName: userName,
      allowShortStock: true,
      origin: origin,
      action: 'recurring_invoice_generated',
    );
    return (id: id, short: made.corrected);
  }

  /// The bill [schedule] makes on [issueDate]. It has no number until it is
  /// saved.
  ///
  /// Public so the editor can show the very bill, rather than something like it.
  static InvoiceModel buildInvoice(
    RecurringInvoiceModel schedule,
    DateTime issueDate, {
    required ScheduleShop shop,
    String userId = '',
    String userName = '',
  }) {
    final now = DateTime.now();
    final customer = shop.customer?.call(schedule.customerId);
    return withSums(
      InvoiceModel(
        id: '',
        invoiceNumber: '',
        customerId: schedule.customerId,
        customerName: customer?.name ?? schedule.customerName,
        customerPhone: customer?.phone ?? schedule.customerPhone,
        customerAddress: customer?.address ?? schedule.customerAddress,
        customerGstin: customer?.gstin ?? '',
        status: schedule.issueStatus,
        items: schedule.items.map(shop._asToday).toList(),
        discountPercent: schedule.discountPercent,
        discountAmount: schedule.discountAmount,
        invoiceDate: issueDate,
        dueDate: issueDate.add(Duration(days: schedule.paymentTermDays)),
        notes: schedule.notes,
        termsText: schedule.termsText,
        createdBy: userId,
        createdByName: userName,
        createdAt: now,
        updatedAt: now,
      ),
      shop: shop.settings,
      partyState: customer?.state ?? '',
    );
  }

  /// What one run of [schedule] would bill.
  static double totalOf(RecurringInvoiceModel schedule, ScheduleShop shop) =>
      buildInvoice(schedule, schedule.nextRunAt, shop: shop).grandTotal;

  static String _labelOf(RecurringInvoiceModel schedule) =>
      schedule.title.isNotEmpty
      ? schedule.title
      : (schedule.customerName.isNotEmpty
            ? schedule.customerName
            : 'Schedule ${schedule.id}');

  Future<bool> _guard(Future<void> Function() action, String fallback) async {
    if (_isBusy) return false;
    _isBusy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await action();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: fallback);
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
