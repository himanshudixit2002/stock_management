import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../../config/permissions.dart';
import '../../../models/audit_log_model.dart';
import '../../../models/category_model.dart';
import '../../../models/customer_model.dart';
import '../../../models/expense_model.dart';
import '../../../models/khata_model.dart';
import '../../../models/vendor_model.dart';
import '../../../services/change_book.dart';
import '../../../services/database_service.dart';
import '../../../services/khata_service.dart';
import '../../../services/nova_voice_service.dart';
import '../../../services/nova_voices.dart';
import '../../../services/rag_api_service.dart';
import '../../../services/shop_money.dart' show payWayOf;
import '../../../utils/currency.dart';
import '../../../utils/error_helpers.dart';
import '../../../utils/parse_helpers.dart';

/// What came of carrying out a card.
class NovaOutcome {
  const NovaOutcome(
    this.message, {
    this.hinglish,
    this.ok = true,
    this.wroteSome = false,
    this.undo,
    this.productIds = const [],
    this.next,
  });

  const NovaOutcome.failed(
    this.message, {
    this.hinglish,
    this.wroteSome = false,
  }) : ok = false,
       undo = null,
       next = null,
       productIds = const [];

  /// Said in the chat afterwards.
  final String message;

  /// The same for somebody who asked in Hindi: Nova stays in the language of
  /// the talk, also where the app itself did the job. Every word of it has to be
  /// in the server's `hindi_words.txt`, or it is no Hindi when she says it.
  final String? hinglish;
  final bool ok;

  String text({required bool hindi}) => hindi ? hinglish ?? message : message;

  /// As it is said aloud.
  NovaSpeech speech({required bool hindi}) => NovaSpeech(
    NovaVoiceService.spokenSummary(text(hindi: hindi)),
    hindi && hinglish != null ? 'hi-IN' : 'en-IN',
  );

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
    hinglish: hinglish,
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
    KhataService? khata,
    ChangeBook? changes,
  }) : _khata = khata,
       _givenChanges = changes;

  final DatabaseService _db;
  final KhataService? _khata;
  final ChangeBook? _givenChanges;

  /// The book of the pages Change prices and Change together: what Nova changed
  /// stands in What was changed too, and can be put back any day.
  late final ChangeBook _changes =
      _givenChanges ??
      ChangeBook(companyId: _db.companyId, firestore: _db.firestore);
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

  /// The feature each one is a part of. While that is switched off in super admin,
  /// Nova does not do it either.
  static const Map<String, String> features = {
    'record_payment': 'paymentsLedger',
    'add_expense': 'expenses',
    'add_customer': 'customers',
    'add_supplier': 'suppliers',
    'add_category': 'categories',
    'set_credit': 'creditControl',
    'set_supplier': 'suppliers',
    'report_damage': 'damage',
    'remind_customer': 'invoices',
    'start_bill': 'invoices',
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

  /// The same slip as "Take money" makes: in the khata, in the day's money, and
  /// it can be taken back.
  Future<NovaOutcome> _recordPayment(Map<String, dynamic> args) async {
    final parts = _rows(args['allocations']);
    final ids = [for (final part in parts) _text(part['invoice_id'])];
    final bill = ids.isEmpty ? null : await _db.getInvoiceById(ids.first);
    if (bill == null) {
      return const NovaOutcome.failed(
        'Nothing was recorded: the bill is not there any more.',
        hinglish: 'Kuch nahi likha: woh bill ab nahi hai.',
      );
    }
    final khata = _khata ?? KhataService(companyId: _db.companyId);
    final actor = KhataActor(userId: userId, userName: userName);
    final ReceiptModel slip;
    try {
      slip = await khata.takeMoney(
        TakeMoney(
          receiptId: const Uuid().v4(),
          party: KhataParty.ofBill(bill),
          ways: [
            MoneyWay(
              _text(args['method']),
              parts.fold(0, (sum, part) => sum + _double(part['amount'])),
            ),
          ],
          openBillIds: ids,
          // The bill the card names is the one that is meant.
          first: ids.first,
          takenBy: actor,
          at: DateTime.now(),
          note: 'Recorded with Nova',
        ),
        actor: actor,
      );
    } catch (e) {
      final why = friendlyError(e, fallback: 'it was not allowed.');
      return NovaOutcome.failed('Nothing was recorded: $why');
    }
    final left = slip.owedAfter;
    return NovaOutcome(
      'Recorded **${_money(slip.amount)}** from **${slip.partyName}**. '
      '${left > 0
          ? 'They still owe **${_money(left)}**.'
          : left < 0
          ? 'All clear, and **${_money(-left)}** is kept for them.'
          : 'They owe nothing now.'}',
      hinglish:
          '**${slip.partyName}** se **${_money(slip.amount)}** mile, likh diya. '
          '${left > 0
              ? 'Abhi **${_money(left)}** baaki hain.'
              : left < 0
              ? 'Hisaab saaf, aur **${_money(-left)}** unke naam jama hain.'
              : 'Ab kuch baaki nahi.'}',
      undo: () async {
        await khata.takeBack(receiptId: slip.id, actor: actor);
        return const NovaOutcome(
          'Taken back. It does not count any more.',
          hinglish: 'Wapas le liya. Ab yeh nahi gina jayega.',
        );
      },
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
        // Cash paid in a shop comes out of the drawer. In Expenses it can be said
        // that it did not.
        fromDrawer: paid && payWayOf(_text(args['method'])) == 'cash'
            ? true
            : null,
        createdBy: userId,
        createdByName: userName,
        createdAt: now,
        updatedAt: now,
      ),
    );
    return NovaOutcome(
      'Added **${_money(amount)}** for **$label** to expenses.',
      hinglish: '**$label** ke **${_money(amount)}** kharche mein likh diye.',
      undo: () async {
        await _db.deleteExpense(id);
        return NovaOutcome(
          'Removed the ${_money(amount)} expense.',
          hinglish: '${_money(amount)} ka kharcha hata diya.',
        );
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
      return NovaOutcome.failed(
        "I couldn't find **$name** in your customers.",
        hinglish: '**$name** aapke customers mein nahi mile.',
      );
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
      hinglish: hold == null
          ? (limit! > 0
                ? '**$name** ki udhaar limit ab **${_money(limit)}** hai.'
                : '**$name** par ab koi udhaar limit nahi hai.')
          : (hold
                ? '**$name** ka udhaar band kar diya.'
                : '**$name** ab phir se udhaar le sakte hain.'),
      undo: () async {
        await _db.updateCustomerCredit(
          id,
          creditLimit: limit == null ? null : before.creditLimit,
          creditHold: hold == null ? null : before.creditHold,
        );
        return NovaOutcome(
          "Put **$name**'s credit back as it was.",
          hinglish: '**$name** ka udhaar pehle jaisa kar diya.',
        );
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
    return NovaOutcome(
      'Added **$name** to your customers.',
      hinglish: '**$name** ko customers mein jod diya.',
    );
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
    return NovaOutcome(
      'Added **$name** to your suppliers.',
      hinglish: '**$name** ko suppliers mein jod diya.',
    );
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
    return NovaOutcome(
      'Added the category **$name**.',
      hinglish: 'Category **$name** bana di.',
    );
  }

  // ---------------------------------------------------------------------------
  // Products
  // ---------------------------------------------------------------------------

  Future<NovaOutcome> _changePrice(Map<String, dynamic> args) async {
    final field = _text(args['field']) == 'costPrice'
        ? 'costPrice'
        : 'sellingPrice';
    final rows = {
      for (final row in _rows(args['changes'])) _text(row['product_id']): row,
    };
    final done = await _changes.change(
      kind: field == 'costPrice' ? ChangeKind.costs : ChangeKind.prices,
      title: rows.length == 1
          ? '${_text(rows.values.first['name'])}, by Nova'
          : 'New prices, by Nova',
      productIds: rows.keys,
      next: (id, now) {
        // The card promised "28 → 30". If someone has changed it to 29 since,
        // that promise no longer holds, so that one is left for a person to
        // look at.
        final row = rows[id]!;
        return (safeDouble(now[field]) - _double(row['from'])).abs() < 0.005
            ? {field: _double(row['to'])}
            : null;
      },
      userId: userId,
      userName: userName,
    );
    final good = [for (final id in done.changed.keys) rows[id]!];
    final moved = rows.length - good.length;
    if (good.isEmpty) {
      return NovaOutcome.failed(
        rows.length == 1
            ? 'The price of **${_text(rows.values.first['name'])}** changed after I showed you this, so I did '
                  'not touch it. Ask me again.'
            : 'Those prices changed after I showed you this, so I did not touch '
                  'them. Ask me again.',
        hinglish:
            'Daam is beech badal gaya tha, isliye maine kuch nahi kiya. '
            'Phir se boliye.',
      );
    }
    if (done.interrupted != null) {
      return NovaOutcome.failed(
        'Only **${good.length} of ${rows.length} prices** were changed, then '
        'the connection broke. You can put them back in *What was changed*, or '
        'ask me again for the rest.',
        wroteSome: true,
      );
    }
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
      hinglish:
          (good.length == 1
              ? '**${_text(one['name'])}** ab **${_money(_double(one['to']))}** '
                    'ka hai.'
              : '**${good.length}** daam badal diye.') +
          (moved == 0
              ? ''
              : ' $moved chhod diye, kyunki unka daam is beech badal gaya '
                    'tha.'),
      productIds: done.changed.keys.toList(),
      undo: () async {
        final back = await _putBack(done);
        return NovaOutcome(
          back.changedSince > 0
              ? 'Put ${back.changed.length} back. ${back.changedSince} got '
                    'another price since, so I left '
                    '${back.changedSince == 1 ? 'it' : 'them'}.'
              : good.length == 1
              ? '**${_text(one['name'])}** is back to '
                    '**${_money(_double(one['from']))}**.'
              : 'Put all ${good.length} prices back.',
          hinglish: back.changedSince > 0
              ? null
              : good.length == 1
              ? '**${_text(one['name'])}** phir se '
                    '**${_money(_double(one['from']))}** ka hai.'
              : 'Sab ${good.length} daam pehle jaise kar diye.',
          productIds: done.changed.keys.toList(),
        );
      },
    );
  }

  Future<ChangeOutcome> _putBack(ChangeOutcome done) =>
      _changes.putBack(done.id!, userId: userId, userName: userName);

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
      title: (what) => '$what from ${vendor.name}',
      done: (what) => '**${vendor.name}** now supplies $what.',
      inHinglish: (what) => '$what ab **${vendor.name}** se aayega.',
    );
  }

  Future<NovaOutcome> _setCategory(Map<String, dynamic> args) async {
    final wanted = _text(args['category']);
    final category = (await _db.getCategoriesOnce())
        .where((c) => c.name.trim().toLowerCase() == wanted.toLowerCase())
        .firstOrNull;
    if (category == null) {
      return NovaOutcome.failed(
        "I couldn't find the category **$wanted**.",
        hinglish: 'Category **$wanted** nahi mili.',
      );
    }
    return _repoint(
      _rows(args['products']),
      to: {'categoryId': category.id, 'categoryName': category.name},
      title: (what) => '$what to ${category.name}',
      done: (what) => 'Moved $what to **${category.name}**.',
      inHinglish: (what) => '$what ko **${category.name}** mein daal diya.',
    );
  }

  /// Points products at a different supplier or category, remembering where
  /// each one was.
  Future<NovaOutcome> _repoint(
    List<Map<String, dynamic>> rows, {
    required Map<String, Object?> to,
    required String Function(String what) title,
    required String Function(String what) done,
    required String Function(String what) inHinglish,
  }) async {
    final names = {
      for (final row in rows) _text(row['product_id']): _text(row['name']),
    };
    final changed = await _changes.change(
      kind: ChangeKind.together,
      title: title(
        names.length == 1 ? names.values.first : '${names.length} products',
      ),
      productIds: names.keys,
      next: (_, _) => to,
      userId: userId,
      userName: userName,
    );
    final there = names.length - changed.gone;
    if (there <= 0) {
      return const NovaOutcome.failed(
        'Those products are no longer there.',
        hinglish: 'Woh saamaan ab list mein nahi hai.',
      );
    }
    final what = there == 1
        ? '**${names[changed.changed.keys.firstOrNull] ?? names.values.first}**'
        : '**$there products**';
    final these = there == 1 ? what : '**$there** cheezein';
    return NovaOutcome(
      done(what),
      hinglish: inHinglish(these),
      productIds: changed.changed.keys.toList(),
      undo: changed.changed.isEmpty
          ? null
          : () async {
              await _putBack(changed);
              return NovaOutcome(
                'Put $what back as before.',
                hinglish: '$these phir pehle jaisa kar diya.',
                productIds: changed.changed.keys.toList(),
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
      hinglish:
          '**$quantity $name** kharab mein likh diya, **$location** se kam ho '
          'gaya.',
      productIds: [id],
    );
  }
}
