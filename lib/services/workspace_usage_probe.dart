import 'package:cloud_firestore/cloud_firestore.dart';

import '../config/business_needs.dart';

/// Works out what a workspace already does from the records it has.
///
/// A company that has been running for a year should not have to describe
/// itself, and must never lose sight of something it uses. Each need that
/// leaves records behind is checked with a one-document read.
class WorkspaceUsageProbe {
  WorkspaceUsageProbe({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  /// The collections whose records prove a need.
  static const Map<String, List<String>> evidence = {
    'billing': ['invoices', 'customers'],
    'quotes': ['quotations'],
    'price_lists': ['priceLists'],
    'recurring': ['recurringInvoices'],
    'till_shifts': ['registerSessions'],
    'suppliers': ['purchaseOrders', 'vendors'],
    'expiry': ['batches'],
    'serials': ['serials'],
    'locations': ['transferOrders'],
    'counting': ['stockTakes'],
    'reserve': ['stockHolds'],
    'approvals': ['requisitions'],
    'repairs': ['serviceJobs'],
    'manufacturing': ['boms'],
    'job_work': ['jobWorkOrders'],
    'expenses': ['expenses'],
    'planning': ['budgets'],
    'commission': ['commissionPlans'],
  };

  static final Set<String> _provable = {
    ...evidence.keys,
    'orders',
    'wastage',
    'variants',
  };

  /// The needs [companyId] has records for, plus any now on ([current]) that
  /// records cannot settle: a need that leaves none behind, such as charging
  /// GST, or a check that failed. Not knowing is no reason to hide something.
  Future<Set<String>> needsInUse(
    String companyId, {
    required Set<String> current,
  }) async {
    final company = _firestore.collection('companies').doc(companyId);
    final found = {
      for (final id in current)
        if (!_provable.contains(id)) id,
    };

    Future<void> check(String need, Query<Map<String, dynamic>> query) async {
      try {
        final snapshot = await query
            .limit(1)
            .get()
            .timeout(const Duration(seconds: 8));
        if (snapshot.docs.isNotEmpty) found.add(need);
      } catch (_) {
        if (current.contains(need)) found.add(need);
      }
    }

    final transactions = company.collection('transactions');
    await Future.wait([
      for (final MapEntry(key: need, value: names) in evidence.entries)
        for (final name in names) check(need, company.collection(name)),
      // Saving an invoice files a dispatched sales order by itself, so only an
      // order still waiting to go out shows that someone takes orders.
      check(
        'orders',
        company
            .collection('salesOrders')
            .where('status', whereIn: ['draft', 'confirmed']),
      ),
      check('wastage', transactions.where('type', isEqualTo: 'damage')),
      // Every size or colour of an item carries the id of its group.
      check(
        'variants',
        company.collection('products').where('itemGroupId', isGreaterThan: ''),
      ),
      check('locations', transactions.where('type', isEqualTo: 'transfer')),
    ]);
    return BusinessNeeds.withRequirements(found);
  }
}
