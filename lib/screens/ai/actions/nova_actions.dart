import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../../config/permissions.dart';
import '../../../models/audit_log_model.dart';
import '../../../models/category_model.dart';
import '../../../models/customer_model.dart';
import '../../../models/expense_model.dart';
import '../../../models/invoice_model.dart';
import '../../../models/price_history_model.dart';
import '../../../models/product_model.dart';
import '../../../models/vendor_model.dart';
import '../../../services/database_service.dart';
import '../../../services/rag_api_service.dart';
import '../../../utils/currency.dart';
import '../../../utils/error_helpers.dart';

/// What came of carrying out a card.
class NovaOutcome {
  const NovaOutcome(
    this.message, {
    this.ok = true,
    this.wroteSome = false,
    this.undo,
    this.productIds = const [],
    this.next,
  });

  const NovaOutcome.failed(this.message, {this.wroteSome = false})
    : ok = false,
      undo = null,
      next = null,
      productIds = const [];

  /// Said in the chat afterwards.
  final String message;
  final bool ok;

  /// A failure part-way through: the card must not be offered again as it was.
  final bool wroteSome;

  /// Puts things back, and says so. Null where that cannot be done cleanly.
  final Future<NovaOutcome> Function()? undo;

  /// Products whose on-screen copies are now out of date.
  final List<String> productIds;

  /// What Nova says next, when more was asked for in the same breath.
  final RagResponse? next;

  /// Nothing was written: the card can stay up, to be tried again.
  bool get changedNothing => !ok && !wroteSome;

  NovaOutcome followedBy(RagResponse? next) => NovaOutcome(
    message,
    ok: ok,
    wroteSome: wroteSome,
    undo: undo,
    productIds: productIds,
    next: next,
  );
}

/// Carries out the cards Nova proposes (`rag_backend/actions.py`).
///
/// Nova works out what is meant; this does it, through the same
/// [DatabaseService] calls the app's own screens make. The rules about
/// overpayment, reserved stock or phone numbers therefore live in one place,
/// and Firestore's rules see the person themselves, not a server.
///
/// To add an action: a method here, a line in [_runs] and one in [permissions].
/// `nova_actions_test.dart` holds the two sides to the same list.
class NovaActionRunner {
  NovaActionRunner(
    this._db, {
    required this.userId,
    required this.userName,
    this.symbol = Money.fallbackSymbol,
  });

  final DatabaseService _db;
  final String userId;
  final String userName;
  final String symbol;

  /// Every action, with the permission the app's own screen for it requires.
  static const Map<String, String> permissions = {
    'record_payment': AppPermissions.recordPayments,
    'add_expense': AppPermissions.manageExpenses,
    'add_customer': AppPermissions.addCustomers,
    'add_supplier': AppPermissions.addVendors,
    'add_category': AppPermissions.manageCategories,
    'change_price': AppPermissions.editProducts,
    'set_credit': AppPermissions.manageCreditLimits,
    'set_supplier': AppPermissions.editProducts,
    'set_category': AppPermissions.editProducts,
    'report_damage': AppPermissions.damage,
    'remind_customer': AppPermissions.viewInvoices,
    'start_bill': AppPermissions.createInvoices,
  };

  /// Actions that end on a screen rather than a write. `NovaActionLauncher`
  /// handles these, because they need somewhere to navigate from.
  static const Set<String> opensSomething = {'remind_customer', 'start_bill'};

  late final Map<String, Future<NovaOutcome> Function(Map<String, dynamic>)>
  _runs = {
    'record_payment': _recordPayment,
    'add_expense': _addExpense,
    'add_customer': _addCustomer,
    'add_supplier': _addSupplier,
    'add_category': _addCategory,
    'change_price': _changePrice,
    'set_credit': _setCredit,
    'set_supplier': _setSupplier,
    'set_category': _setCategory,
    'report_damage': _reportDamage,
  };

  bool canRun(String tool) => _runs.containsKey(tool);

  Future<NovaOutcome> run(Map<String, dynamic> action) async {
    final tool = action['tool']?.toString() ?? '';
    final run = _runs[tool];
    if (run == null) {
      return const NovaOutcome.failed(
        'This version of the app cannot do that yet. Update the app and '
        'try again.',
      );
    }
    final args = Map<String, dynamic>.from(action['args'] as Map? ?? const {});
    final NovaOutcome outcome;
    try {
      outcome = await run(args);
    } catch (e) {
      return NovaOutcome.failed(
        friendlyError(e, fallback: "That didn't go through. Nothing changed."),
      );
    }
    if (outcome.ok || outcome.wroteSome) {
      await _log(tool, action['title']?.toString() ?? tool, args);
    }
    return outcome;
  }

  Future<void> _log(
    String tool,
    String title,
    Map<String, dynamic> args,
  ) async {
    try {
      await _db.addAuditLog(
        AuditLogModel(
          id: '',
          action: 'nova_$tool',
          entityType: 'assistant',
          entityName: title,
          userId: userId,
          userName: userName,
          changes: args,
          timestamp: DateTime.now(),
        ),
      );
    } catch (e) {
      // The change itself went through; a missing log line must not say it
      // did not.
      debugPrint('Nova: could not log $tool: $e');
    }
  }

  String _money(num value) => Money.withSymbol(symbol, value);

  static double _double(Object? v) => v is num ? v.toDouble() : 0;
  static String _text(Object? v) => v?.toString() ?? '';
  static List<Map<String, dynamic>> _rows(Object? v) => [
    for (final row in (v as List? ?? const []))
      if (row is Map) Map<String, dynamic>.from(row),
  ];

  // ---------------------------------------------------------------------------
  // Money
  // ---------------------------------------------------------------------------

  Future<NovaOutcome> _recordPayment(Map<String, dynamic> args) async {
    final customer = _text(args['customer']);
    final parts = _rows(args['allocations']);
    var recorded = 0.0;
    for (final part in parts) {
      final amount = _double(part['amount']);
      try {
        await _db.recordPaymentOnInvoice(
          _text(part['invoice_id']),
          PaymentRecord(
            id: const Uuid().v4(),
            amount: amount,
            date: DateTime.now(),
            method: _text(args['method']),
            notes: 'Recorded with Nova',
          ),
        );
        recorded += amount;
      } catch (e) {
        final why = friendlyError(e, fallback: 'it was not allowed.');
        if (recorded == 0) {
          return NovaOutcome.failed('Nothing was recorded: $why');
        }
        return NovaOutcome.failed(
          'I recorded **${_money(recorded)}**, then stopped at '
          '**${_text(part['invoice_number'])}**: $why',
          wroteSome: true,
        );
      }
    }
    final left = _double(args['owed_after']);
    return NovaOutcome(
      'Recorded **${_money(recorded)}** from **$customer**. '
      '${left > 0 ? 'They still owe **${_money(left)}**.' : 'They owe nothing now.'}',
    );
  }

  Future<NovaOutcome> _addExpense(Map<String, dynamic> args) async {
    final now = DateTime.now();
    final amount = _double(args['amount']);
    final label = _text(args['label']);
    final category = ExpenseModel.categoryFromString(_text(args['category']));
    final paid = args['paid'] != false;
    final id = await _db.addExpense(
      ExpenseModel(
        id: '',
        category: category,
        customCategory: category == ExpenseCategory.other ? label : '',
        amount: amount,
        status: paid ? ExpenseStatus.paid : ExpenseStatus.unpaid,
        paymentMethod: _text(args['method']),
        expenseDate: now,
        paidAt: paid ? now : null,
        notes: category == ExpenseCategory.other ? '' : label,
        createdBy: userId,
        createdByName: userName,
        createdAt: now,
        updatedAt: now,
      ),
    );
    return NovaOutcome(
      'Added **${_money(amount)}** for **$label** to expenses.',
      undo: () async {
        await _db.deleteExpense(id);
        return NovaOutcome('Removed the ${_money(amount)} expense.');
      },
    );
  }

  Future<NovaOutcome> _setCredit(Map<String, dynamic> args) async {
    final id = _text(args['customer_id']);
    final name = _text(args['customer']);
    final before = (await _db.getCustomersOnce())
        .where((c) => c.id == id)
        .firstOrNull;
    if (before == null) {
      return NovaOutcome.failed("I couldn't find **$name** in your customers.");
    }
    final hold = args['credit_hold'] as bool?;
    final limit = args['credit_limit'] == null
        ? null
        : _double(args['credit_limit']);
    await _db.updateCustomerCredit(id, creditLimit: limit, creditHold: hold);
    return NovaOutcome(
      hold == null
          ? (limit! > 0
                ? "**$name**'s credit limit is now **${_money(limit)}**."
                : '**$name** now has no credit limit.')
          : (hold
                ? 'Credit is stopped for **$name**.'
                : '**$name** can buy on credit again.'),
      undo: () async {
        await _db.updateCustomerCredit(
          id,
          creditLimit: limit == null ? null : before.creditLimit,
          creditHold: hold == null ? null : before.creditHold,
        );
        return NovaOutcome("Put **$name**'s credit back as it was.");
      },
    );
  }

  // ---------------------------------------------------------------------------
  // People and groups
  // ---------------------------------------------------------------------------

  Future<NovaOutcome> _addCustomer(Map<String, dynamic> args) async {
    final now = DateTime.now();
    final name = _text(args['name']);
    await _db.addCustomer(
      CustomerModel(
        id: '',
        name: name,
        phone: _text(args['phone']),
        createdAt: now,
        updatedAt: now,
        createdBy: userId,
        createdByName: userName,
      ),
    );
    return NovaOutcome('Added **$name** to your customers.');
  }

  Future<NovaOutcome> _addSupplier(Map<String, dynamic> args) async {
    final now = DateTime.now();
    final name = _text(args['name']);
    await _db.addVendor(
      VendorModel(
        id: '',
        name: name,
        phone: _text(args['phone']),
        createdAt: now,
        updatedAt: now,
        createdBy: userId,
        createdByName: userName,
      ),
    );
    return NovaOutcome('Added **$name** to your suppliers.');
  }

  Future<NovaOutcome> _addCategory(Map<String, dynamic> args) async {
    final now = DateTime.now();
    final name = _text(args['name']);
    await _db.addCategory(
      CategoryModel(
        id: '',
        name: name,
        createdAt: now,
        updatedAt: now,
        createdBy: userId,
        createdByName: userName,
        updatedBy: userId,
        updatedByName: userName,
      ),
    );
    return NovaOutcome('Added the category **$name**.');
  }

  // ---------------------------------------------------------------------------
  // Products
  // ---------------------------------------------------------------------------

  Map<String, Object?> _stamp(Map<String, Object?> fields) => {
    ...fields,
    'updatedAt': Timestamp.now(),
    'updatedBy': userId,
    'updatedByName': userName,
  };

  Future<Map<String, ProductModel>> _read(
    List<Map<String, dynamic>> rows,
  ) async {
    final found = await Future.wait([
      for (final row in rows) _db.getProduct(_text(row['product_id'])),
    ]);
    return {for (final p in found.nonNulls) p.id: p};
  }

  Future<NovaOutcome> _changePrice(Map<String, dynamic> args) async {
    final field = _text(args['field']) == 'costPrice'
        ? 'costPrice'
        : 'sellingPrice';
    double priceOf(ProductModel p) =>
        field == 'costPrice' ? p.costPrice : p.sellingPrice;

    final rows = _rows(args['changes']);
    final now = await _read(rows);
    // The card promised "28 → 30". If someone has changed it to 29 since, that
    // promise no longer holds, so that one is left for a person to look at.
    final good = [
      for (final row in rows)
        if (now[row['product_id']] case final p?
            when (priceOf(p) - _double(row['from'])).abs() < 0.005)
          row,
    ];
    final moved = rows.length - good.length;
    if (good.isEmpty) {
      return NovaOutcome.failed(
        rows.length == 1
            ? 'The price of **${_text(rows.first['name'])}** changed after I showed you this, so I did '
                  'not touch it. Ask me again.'
            : 'Those prices changed after I showed you this, so I did not touch '
                  'them. Ask me again.',
      );
    }
    await _write(good, field, 'from', 'to');
    final one = good.first;
    return NovaOutcome(
      (good.length == 1
              ? '**${_text(one['name'])}** is now '
                    '**${_money(_double(one['to']))}**.'
              : 'Changed **${good.length} prices**.') +
          (moved == 0
              ? ''
              : ' I left $moved alone because ${moved == 1 ? 'its' : 'their'} '
                    'price had changed since.'),
      productIds: [for (final r in good) _text(r['product_id'])],
      undo: () async {
        await _write(good, field, 'to', 'from');
        return NovaOutcome(
          good.length == 1
              ? '**${_text(one['name'])}** is back to '
                    '**${_money(_double(one['from']))}**.'
              : 'Put all ${good.length} prices back.',
          productIds: [for (final r in good) _text(r['product_id'])],
        );
      },
    );
  }

  Future<void> _write(
    List<Map<String, dynamic>> rows,
    String field,
    String from,
    String to,
  ) async {
    await _db.patchProducts({
      for (final r in rows)
        _text(r['product_id']): _stamp({field: _double(r[to])}),
    });
    for (final r in rows) {
      try {
        await _db.addPriceHistory(
          PriceHistoryModel(
            id: '',
            productId: _text(r['product_id']),
            productName: _text(r['name']),
            field: field,
            oldValue: _double(r[from]),
            newValue: _double(r[to]),
            changedBy: userId,
            changedByName: userName,
            timestamp: DateTime.now(),
          ),
        );
      } catch (e) {
        debugPrint('Nova: price history not written: $e');
      }
    }
  }

  Future<NovaOutcome> _setSupplier(Map<String, dynamic> args) async {
    final wanted = _text(args['supplier']);
    final vendor = (await _db.getVendorsOnce())
        .where((v) => v.name.trim().toLowerCase() == wanted.toLowerCase())
        .firstOrNull;
    if (vendor == null) {
      return NovaOutcome.failed(
        '**$wanted** is not saved as a supplier yet. First say *add supplier '
        '$wanted* with their phone number.',
      );
    }
    return _repoint(
      _rows(args['products']),
      to: {'preferredVendorId': vendor.id, 'preferredVendorName': vendor.name},
      back: (p) => {
        'preferredVendorId': p.preferredVendorId,
        'preferredVendorName': p.preferredVendorName,
      },
      done: (what) => '**${vendor.name}** now supplies $what.',
    );
  }

  Future<NovaOutcome> _setCategory(Map<String, dynamic> args) async {
    final wanted = _text(args['category']);
    final category = (await _db.getCategoriesOnce())
        .where((c) => c.name.trim().toLowerCase() == wanted.toLowerCase())
        .firstOrNull;
    if (category == null) {
      return NovaOutcome.failed("I couldn't find the category **$wanted**.");
    }
    return _repoint(
      _rows(args['products']),
      to: {'categoryId': category.id, 'categoryName': category.name},
      back: (p) => {'categoryId': p.categoryId, 'categoryName': p.categoryName},
      done: (what) => 'Moved $what to **${category.name}**.',
    );
  }

  /// Points products at a different supplier or category, remembering where
  /// each one was.
  Future<NovaOutcome> _repoint(
    List<Map<String, dynamic>> rows, {
    required Map<String, Object?> to,
    required Map<String, Object?> Function(ProductModel) back,
    required String Function(String what) done,
  }) async {
    final before = await _read(rows);
    if (before.isEmpty) {
      return const NovaOutcome.failed('Those products are no longer there.');
    }
    final what = before.length == 1
        ? '**${before.values.first.name}**'
        : '**${before.length} products**';
    await _db.patchProducts({for (final id in before.keys) id: _stamp(to)});
    return NovaOutcome(
      done(what),
      productIds: before.keys.toList(),
      undo: () async {
        await _db.patchProducts({
          for (final p in before.values) p.id: _stamp(back(p)),
        });
        return NovaOutcome(
          'Put $what back as before.',
          productIds: before.keys.toList(),
        );
      },
    );
  }

  Future<NovaOutcome> _reportDamage(Map<String, dynamic> args) async {
    final id = _text(args['product_id']);
    final name = _text(args['product']);
    final quantity = (args['quantity'] as num).toInt();
    final location = _text(args['location']);
    await _db.recordDamage(
      productId: id,
      productName: name,
      quantity: quantity,
      location: location,
      userId: userId,
      userName: userName,
      reason: _text(args['reason']),
    );
    return NovaOutcome(
      'Wrote off **$quantity $name** at **$location** as damaged.',
      productIds: [id],
    );
  }
}
