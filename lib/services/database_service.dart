import 'package:cloud_firestore/cloud_firestore.dart';
import '../config/constants.dart';
import '../utils/parse_helpers.dart';
import '../config/plan_limits.dart';
import '../models/billing_settings_model.dart';
import '../models/company_plan_model.dart';
import '../models/product_model.dart';
import '../models/category_model.dart';
import '../models/stock_transaction_model.dart';
import '../models/vendor_model.dart';
import '../models/purchase_order_model.dart';
import '../models/sales_order_model.dart';
import '../models/return_model.dart';
import '../models/customer_model.dart';
import '../models/batch_model.dart';
import '../models/stock_take_model.dart';
import '../models/audit_log_model.dart';
import '../models/app_notification_model.dart';
import '../models/price_history_model.dart';
import '../models/warehouse_zone_model.dart';
import '../models/invoice_model.dart';
import '../models/stock_hold_model.dart';
import '../models/bom_model.dart';
import '../models/serial_model.dart';
import '../models/transfer_order_model.dart';
import '../models/requisition_model.dart';
import '../models/recurring_invoice_model.dart';
import '../models/price_list_model.dart';
import '../models/landed_cost_model.dart';
import '../models/quotation_model.dart';
import '../models/shipment_model.dart';
import '../models/expense_model.dart';
import '../models/register_session_model.dart';
import '../models/commission_plan_model.dart';
import '../models/budget_model.dart';
import '../models/service_job_model.dart';
import '../models/job_work_model.dart';
import 'cost_at_sale.dart';
import 'landed_cost_allocator.dart';
import 'notification_engine.dart';
import 'unit_conversion_service.dart' show UnitConversionException;
import '../utils/unit_conversion.dart' show sameLabel;

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  // Firestore settings are applied by [FirestoreConfig.apply] at startup, not
  // here. This constructor runs whenever some provider first needs the service,
  // which is well after the Firestore client has already been started, and the
  // web plugin ignores settings assigned that late.
  DatabaseService._internal();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final RegExp _nonDigitRegex = RegExp(r'\D');
  String _companyId = '';

  String get companyId => _companyId;

  void setCompanyId(String companyId) {
    _companyId = companyId;
  }

  /// The plan the active workspace is on, used to enforce its caps.
  ///
  /// Defaults to the fallback tier, which carries no limits, so nothing is
  /// refused before SettingsProvider has read the company document.
  CompanyPlan _plan = const CompanyPlan();

  CompanyPlan get plan => _plan;

  void setPlan(CompanyPlan plan) {
    _plan = plan;
  }

  /// Refuses a create that would take the workspace past its plan's cap.
  ///
  /// This is the message the user sees. firestore.rules enforces the same cap
  /// from `companies/{cid}.counts` when that map is present, and the backend
  /// write path enforces it for Nova. A missing `counts` map is a legacy
  /// workspace: the create initialises it from the live collection count.
  ///
  /// Skips the count query entirely when the tier caps nothing, so the common
  /// case — every existing workspace, which reads as the uncapped fallback
  /// tier — costs nothing.
  Future<void> _enforcePlanLimit(
    String key,
    String collection, {
    int adding = 1,
  }) async {
    if (_plan.limitFor(key) == null) return;
    final snap = await _firestore
        .collection('companies')
        .doc(_companyId)
        .collection(collection)
        .count()
        .get();
    PlanLimits.enforce(_plan, key, (snap.count ?? 0) + adding - 1);
  }

  int? _storedUsageCount(Map<String, dynamic>? company, String key) {
    final counts = company?['counts'];
    if (counts is! Map) return null;
    final value = counts[key];
    return value is num ? value.toInt() : null;
  }

  /// Records usage on the company doc so the security rules can read it.
  ///
  /// A missing `counts` map is initialised from the live collection count
  /// rather than from zero, which would under-count every workspace created
  /// before counters existed. Failure here does not roll back the create: the
  /// client still measures with a collection count, and the backend does too.
  Future<void> _syncUsageCount(
    String key,
    String collection, {
    int delta = 1,
  }) async {
    try {
      final raw = (await _companyDoc.get()).data();
      final company = raw is Map<String, dynamic>
          ? raw
          : (raw is Map ? Map<String, dynamic>.from(raw) : null);
      final stored = _storedUsageCount(company, key);
      if (stored == null) {
        final snap = await _firestore
            .collection('companies')
            .doc(_companyId)
            .collection(collection)
            .count()
            .get();
        await _companyDoc.set({
          'counts': {key: snap.count ?? 0},
        }, SetOptions(merge: true));
        return;
      }
      final next = stored + delta;
      await _companyDoc.update({'counts.$key': next < 0 ? 0 : next});
    } catch (_) {
      // Best-effort: the document write already succeeded.
    }
  }

  Future<Map<String, dynamic>?> _companyUsageData() async {
    final raw = (await _companyDoc.get()).data();
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return null;
  }

  /// Next counter value to write with a create of [delta] documents.
  ///
  /// A missing counter is initialised from the live collection count so a
  /// legacy workspace is not recorded as having only the documents created
  /// after counters landed.
  Future<int> _nextUsageCount(
    String key,
    String collection, {
    int delta = 1,
  }) async {
    final stored = _storedUsageCount(await _companyUsageData(), key);
    if (stored != null) return stored + delta;
    final snap = await _firestore
        .collection('companies')
        .doc(_companyId)
        .collection(collection)
        .count()
        .get();
    return (snap.count ?? 0) + delta;
  }

  void _writeUsageOnBatch(WriteBatch batch, String key, int next) {
    batch.set(_companyDoc, {
      'counts': {key: next < 0 ? 0 : next},
    }, SetOptions(merge: true));
  }

  void _writeUsageOnTxn(Transaction txn, String key, int next) {
    txn.set(_companyDoc, {
      'counts': {key: next < 0 ? 0 : next},
    }, SetOptions(merge: true));
  }

  void _ensureCompanyId() {
    if (_companyId.isEmpty) {
      throw StateError(
        'companyId must be set before accessing database. Call setCompanyId first.',
      );
    }
  }

  void _validateRequiredPhoneOrThrow(String phone, {required String entity}) {
    final trimmed = phone.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('$entity phone is required.');
    }
    _validateOptionalPhoneOrThrow(trimmed, entity: entity);
  }

  /// Import path: competitor party lists often omit a phone number.
  void _validateOptionalPhoneOrThrow(String phone, {required String entity}) {
    final trimmed = phone.trim();
    if (trimmed.isEmpty) return;
    final digits = trimmed.replaceAll(_nonDigitRegex, '');
    if (digits.length < 7 || digits.length > 15) {
      throw ArgumentError('Please enter a valid $entity phone number.');
    }
  }

  CollectionReference<Map<String, dynamic>> get _products {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('products');
  }

  CollectionReference<Map<String, dynamic>> get _categories {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('categories');
  }

  CollectionReference<Map<String, dynamic>> get _transactions {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('transactions');
  }

  CollectionReference<Map<String, dynamic>> get _stockHolds {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('stockHolds');
  }

  CollectionReference<Map<String, dynamic>> get _vendors {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('vendors');
  }

  // ==================== CATEGORIES ====================

  Stream<List<CategoryModel>> getCategories() {
    return _categories
        .orderBy('name')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => CategoryModel.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  Future<List<CategoryModel>> getCategoriesOnce() async {
    final snapshot = await _categories.orderBy('name').get();
    return snapshot.docs
        .map((doc) => CategoryModel.fromMap(doc.data(), doc.id))
        .toList();
  }

  Future<String> addCategory(CategoryModel category) async {
    final docRef = await _categories.add(category.toMap());
    return docRef.id;
  }

  Future<void> updateCategory(CategoryModel category) async {
    await _categories.doc(category.id).update(category.toMap());

    final products = await _products
        .where('categoryId', isEqualTo: category.id)
        .get();

    var batch = _firestore.batch();
    int opCount = 0;

    for (var doc in products.docs) {
      batch.update(doc.reference, {'categoryName': category.name});
      opCount++;
      if (opCount >= kFirestoreBatchLimit) {
        await batch.commit();
        batch = _firestore.batch();
        opCount = 0;
      }
    }

    if (opCount > 0) {
      await batch.commit();
    }
  }

  Future<void> deleteCategory(String categoryId) async {
    final products = await _products
        .where('categoryId', isEqualTo: categoryId)
        .limit(1)
        .get();

    if (products.docs.isNotEmpty) {
      throw Exception(
        'Cannot delete category. It is being used by existing products.',
      );
    }

    await _categories.doc(categoryId).delete();
  }

  // ==================== PRODUCTS ====================

  static const int productsPageSize = 200;

  Stream<List<ProductModel>> getProducts() {
    return _products
        .orderBy('name')
        .snapshots(includeMetadataChanges: false)
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => ProductModel.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  /// Prefix search on product name. Used when client-side search returns no results.
  /// Case-insensitive: runs query for original and title-case variants, merges results.
  /// Cost: up to 2x [limit] reads when variants differ.
  Future<List<ProductModel>> searchProductsByName(
    String query, {
    int limit = 100,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return [];

    final lowerCase = trimmed.toLowerCase();
    final upperCase = trimmed.toUpperCase();
    final titleCase = trimmed.length > 1
        ? '${trimmed[0].toUpperCase()}${trimmed.substring(1).toLowerCase()}'
        : upperCase;

    final variants = <String>{trimmed, lowerCase, upperCase, titleCase};

    final seenIds = <String>{};
    final results = <ProductModel>[];

    Future<void> runQuery(String start) async {
      if (results.length >= limit) return;
      final end = '$start\uf8ff';
      final snapshot = await _products
          .orderBy('name')
          .where('name', isGreaterThanOrEqualTo: start)
          .where('name', isLessThanOrEqualTo: end)
          .limit(limit)
          .get();
      for (final doc in snapshot.docs) {
        if (seenIds.add(doc.id)) {
          results.add(ProductModel.fromMap(doc.data(), doc.id));
        }
        if (results.length >= limit) return;
      }
    }

    for (final variant in variants) {
      await runQuery(variant);
      if (results.length >= limit) break;
    }

    results.sort((a, b) => a.name.compareTo(b.name));
    return results.length > limit ? results.sublist(0, limit) : results;
  }

  /// Fetches a page of products for pagination. Use [startAfter] for the next page.
  Future<
    ({List<ProductModel> products, DocumentSnapshot? lastDoc, bool hasMore})
  >
  getProductsPage({required int limit, DocumentSnapshot? startAfter}) async {
    Query<Map<String, dynamic>> query = _products
        .orderBy('name')
        .limit(limit + 1);
    if (startAfter != null) {
      query = query.startAfterDocument(startAfter);
    }
    final snapshot = await query.get();
    final docs = snapshot.docs;
    final hasMore = docs.length > limit;
    final resultDocs = hasMore ? docs.sublist(0, limit) : docs;
    final lastDoc = resultDocs.isNotEmpty ? resultDocs.last : null;
    final products = resultDocs
        .map((doc) => ProductModel.fromMap(doc.data(), doc.id))
        .toList();
    return (products: products, lastDoc: lastDoc, hasMore: hasMore);
  }

  Stream<List<ProductModel>> getProductsByCategory(String categoryId) {
    return _products
        .where('categoryId', isEqualTo: categoryId)
        .orderBy('name')
        .snapshots(includeMetadataChanges: false)
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => ProductModel.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  Future<ProductModel?> getProduct(String productId) async {
    final doc = await _products.doc(productId).get();
    if (doc.exists) {
      return ProductModel.fromMap(doc.data()!, doc.id);
    }
    return null;
  }

  Future<Map<String, ProductModel>> _productsByIds(Iterable<String> ids) async {
    final map = <String, ProductModel>{};
    for (final id in ids.toSet()) {
      if (id.isEmpty) continue;
      final product = await getProduct(id);
      if (product != null) map[id] = product;
    }
    return map;
  }

  /// Freeze live cost onto new sales-order lines that do not already carry one.
  Future<SalesOrderModel> withSalesOrderCostsSnapshotted(
    SalesOrderModel order,
  ) async {
    final products = await _productsByIds(order.items.map((i) => i.productId));
    return order.copyWith(
      items: CostAtSale.snapshotSOItems(order.items, products),
    );
  }

  /// Freeze live cost onto new invoice lines that do not already carry one.
  Future<InvoiceModel> withInvoiceCostsSnapshotted(InvoiceModel invoice) async {
    if (!invoice.isSales) return invoice;
    final products = await _productsByIds(
      invoice.items.map((i) => i.productId),
    );
    return invoice.copyWith(
      items: CostAtSale.snapshotInvoiceItems(invoice.items, products),
    );
  }

  Future<SalesOrderModel> _salesOrderForWrite(
    SalesOrderModel order, {
    required bool isCreate,
  }) async {
    if (isCreate || order.id.isEmpty) {
      return withSalesOrderCostsSnapshotted(order);
    }
    final existing = await getSalesOrderById(order.id);
    if (existing == null) return withSalesOrderCostsSnapshotted(order);
    final products = await _productsByIds(order.items.map((i) => i.productId));
    return order.copyWith(
      items: CostAtSale.preserveSOItems(
        incoming: order.items,
        existing: existing.items,
        products: products,
      ),
    );
  }

  Future<InvoiceModel> _invoiceForWrite(
    InvoiceModel invoice, {
    required bool isCreate,
  }) async {
    if (!invoice.isSales && !invoice.isCreditNote) return invoice;
    if (isCreate || invoice.id.isEmpty) {
      var next = invoice;
      if (invoice.linkedSalesOrderId.isNotEmpty) {
        final order = await getSalesOrderById(invoice.linkedSalesOrderId);
        if (order != null) {
          next = invoice.copyWith(
            items: CostAtSale.carrySOCostsOntoInvoice(
              invoiceItems: invoice.items,
              orderItems: order.items,
            ),
          );
        }
      }
      return withInvoiceCostsSnapshotted(next);
    }
    final existing = await getInvoiceById(invoice.id);
    if (existing == null) return withInvoiceCostsSnapshotted(invoice);
    final products = await _productsByIds(
      invoice.items.map((i) => i.productId),
    );
    return invoice.copyWith(
      items: CostAtSale.preserveInvoiceItems(
        incoming: invoice.items,
        existing: existing.items,
        products: products,
        allowSnapshot: invoice.isSales,
      ),
    );
  }

  double? _liveCostFromProductData(Map<String, dynamic>? data) {
    if (data == null) return null;
    return CostAtSale.snapshotFromCostPrice(safeDouble(data['costPrice']));
  }

  Future<String> addProduct(ProductModel product) async {
    await _enforcePlanLimit(PlanLimitKeys.products, 'products');
    final next = await _nextUsageCount(PlanLimitKeys.products, 'products');
    final docRef = _products.doc();
    final batch = _firestore.batch();
    batch.set(docRef, product.toMap());
    _writeUsageOnBatch(batch, PlanLimitKeys.products, next);
    await batch.commit();
    return docRef.id;
  }

  /// Updates a product's *editable* fields.
  ///
  /// Deliberately not `product.toMap()`: that includes `quantity`,
  /// `locationQuantities`, `heldQuantity` and `heldLocationQuantities`, which
  /// belong to the transactional stock and reservation paths. Writing them from
  /// a screen's in-memory model both clobbered concurrent stock movement and —
  /// because the edit form never populated the held fields — silently set
  /// `heldQuantity` to 0 while the hold documents stayed active, releasing
  /// reserved stock for anyone to sell twice.
  ///
  /// Use [addProduct] to create, where those fields are legitimately being set.
  ///
  /// Pass [original] — the copy an edit form opened with — and only the fields
  /// that differ from it are written. The form's copy can be minutes old, and
  /// rewriting every field put back whatever another device had changed since;
  /// after a stock conversion it would put back the old unit and per-pack
  /// prices over stock now counted in pieces. That case is refused outright.
  /// A plain read rather than a transaction, so an edit still saves offline.
  Future<void> updateProduct(
    ProductModel product, {
    ProductModel? original,
  }) async {
    final ref = _products.doc(product.id);
    if (original == null) {
      await ref.update(product.toEditableMap());
      return;
    }
    final stored = (await ref.get()).data();
    final convertedAt = stored?['unitsConvertedAt'];
    final storedMillis = convertedAt is Timestamp
        ? convertedAt.millisecondsSinceEpoch
        : null;
    if (storedMillis != original.unitsConvertedAt?.millisecondsSinceEpoch) {
      throw const UnitConversionException(
        'This product\'s stock was converted to new units while you were '
        'editing. Reopen it to see the new units and prices.',
      );
    }
    final before = original.toEditableMap();
    final changed = <String, Object?>{
      for (final entry in product.toEditableMap().entries)
        if (!_sameFieldValue(entry.value, before[entry.key]))
          entry.key: entry.value,
    };
    if (changed.isNotEmpty) await ref.update(changed);
  }

  static bool _sameFieldValue(Object? a, Object? b) {
    if (a is Map && b is Map) {
      return a.length == b.length &&
          a.entries.every(
            (e) => b.containsKey(e.key) && _sameFieldValue(e.value, b[e.key]),
          );
    }
    return a == b;
  }

  /// Writes each map in [patches] to the product with that id, and nothing
  /// else, [kFirestoreBatchLimit] at a time.
  ///
  /// For bulk edits, which know exactly which fields they change. Writing a
  /// whole model ([bulkUpdateProducts]) from a cache that can be minutes old
  /// put back every other field as the cache had it.
  Future<int> patchProducts(Map<String, Map<String, Object?>> patches) async {
    _ensureCompanyId();
    var batch = _firestore.batch();
    int count = 0;
    int committed = 0;

    for (final entry in patches.entries) {
      if (entry.key.isEmpty || entry.value.isEmpty) continue;
      batch.update(_products.doc(entry.key), entry.value);
      count++;

      if (count % kFirestoreBatchLimit == 0) {
        await _commitBulkBatch(batch, committed, patches.length);
        committed = count;
        batch = _firestore.batch();
      }
    }

    if (count % kFirestoreBatchLimit != 0) {
      await _commitBulkBatch(batch, committed, patches.length);
      committed = count;
    }
    return committed;
  }

  Future<void> deleteProduct(String productId) async {
    final transactions = await _transactions
        .where('productId', isEqualTo: productId)
        .get();

    var batch = _firestore.batch();
    int opCount = 0;

    for (var doc in transactions.docs) {
      batch.delete(doc.reference);
      opCount++;
      if (opCount >= kFirestoreBatchLimit) {
        await batch.commit();
        batch = _firestore.batch();
        opCount = 0;
      }
    }

    batch.delete(_products.doc(productId));
    await batch.commit();
    await _syncUsageCount(PlanLimitKeys.products, 'products', delta: -1);
  }

  /// Commits a chunk of a bulk write, converting any failure into a
  /// [BulkWriteException] that carries how many rows were already committed.
  /// This stops bulk imports from failing silently mid-way: callers can tell
  /// the user exactly how many rows landed (and that a retry may duplicate
  /// them) instead of leaving an unreported partial commit.
  Future<void> _commitBulkBatch(
    WriteBatch batch,
    int committedSoFar,
    int total,
  ) async {
    try {
      await batch.commit();
    } catch (e) {
      throw BulkWriteException(
        committed: committedSoFar,
        total: total,
        cause: e,
      );
    }
  }

  Future<int> bulkAddProducts(List<ProductModel> products) async {
    _ensureCompanyId();
    if (products.isEmpty) return 0;
    await _enforcePlanLimit(
      PlanLimitKeys.products,
      'products',
      adding: products.length,
    );
    var batch = _firestore.batch();
    int count = 0;
    int committed = 0;
    var nextCount = await _nextUsageCount(
      PlanLimitKeys.products,
      'products',
      delta: 0,
    );

    for (var product in products) {
      final docRef = _products.doc();
      batch.set(docRef, product.toMap());
      count++;

      if (count % (kFirestoreBatchLimit - 1) == 0) {
        nextCount += count - committed;
        _writeUsageOnBatch(batch, PlanLimitKeys.products, nextCount);
        await _commitBulkBatch(batch, committed, products.length);
        committed = count;
        batch = _firestore.batch();
      }
    }

    if (count % (kFirestoreBatchLimit - 1) != 0) {
      nextCount += count - committed;
      _writeUsageOnBatch(batch, PlanLimitKeys.products, nextCount);
      await _commitBulkBatch(batch, committed, products.length);
      committed = count;
    }
    return committed;
  }

  /// Applies edits to many products at once.
  ///
  /// [includeStock] must stay false for anything driven by a form or a
  /// spreadsheet: those models are snapshots that can be minutes old (the
  /// analytics cache holds them for two), so writing their `quantity` and
  /// `locationQuantities` back reverted every stock movement made since, across
  /// every row in the batch, and zeroed any reservation created since.
  ///
  /// The Excel import passes true, because there the merged quantity *is* the
  /// intended new value — see the de-duplication in
  /// `ExcelService.matchExistingProducts`, without which two sheet rows for one
  /// product would each be computed from the same base and the last write would
  /// win.
  Future<int> bulkUpdateProducts(
    List<ProductModel> products, {
    bool includeStock = false,
  }) async {
    _ensureCompanyId();
    var batch = _firestore.batch();
    int count = 0;
    int committed = 0;

    for (var product in products) {
      if (product.id.isEmpty) continue;
      final docRef = _products.doc(product.id);
      batch.update(
        docRef,
        // Never the conversion date, even with stock: a sheet merged from a
        // copy made before a conversion would otherwise erase it, and with it
        // the guards on reversing older documents.
        includeStock
            ? (product.toMap()..remove('unitsConvertedAt'))
            : product.toEditableMap(),
      );
      count++;

      if (count % kFirestoreBatchLimit == 0) {
        await _commitBulkBatch(batch, committed, products.length);
        committed = count;
        batch = _firestore.batch();
      }
    }

    if (count % kFirestoreBatchLimit != 0) {
      await _commitBulkBatch(batch, committed, products.length);
      committed = count;
    }
    return committed;
  }

  // ==================== STOCK TRANSACTIONS ====================

  /// Refuses a stock write whose quantity was worked out in a unit the product
  /// no longer counts in.
  ///
  /// [expectedBaseUnit] is the unit a screen showed when the quantity was
  /// typed: if the product was converted from "box" to "pcs" in between, "5"
  /// meant five boxes and would be recorded as five pieces. [documentDate]
  /// dates a document whose stored quantities are being put back, which are
  /// in the old unit if the product was converted after it.
  static void _assertUnitsUnchanged(
    Map<String, dynamic>? data, {
    String? expectedBaseUnit,
    DateTime? documentDate,
  }) {
    if (data == null) return;
    final countedIn = safeString(
      data['baseUnit'],
      safeString(data['unit'], 'pcs'),
    );
    if (expectedBaseUnit != null && !sameLabel(countedIn, expectedBaseUnit)) {
      throw UnitConversionException(
        '${safeString(data['name'], 'This product')} is now counted in '
        '$countedIn, not $expectedBaseUnit. Check the quantity and try again.',
      );
    }
    final convertedAt = data['unitsConvertedAt'];
    if (documentDate != null &&
        convertedAt is Timestamp &&
        documentDate.isBefore(convertedAt.toDate())) {
      throw UnitConversionException.convertedSince([
        safeString(data['name'], 'This product'),
      ]);
    }
  }

  /// Names of the products in [productIds] whose stock was re-counted in a new
  /// unit after [documentDate], so that document holds their quantities in a
  /// unit they no longer use. Checked before a document's stock is put back.
  Future<List<String>> productsConvertedSince(
    Iterable<String> productIds,
    DateTime documentDate,
  ) async {
    final names = <String>[];
    for (final id in productIds.where((id) => id.isNotEmpty).toSet()) {
      final data = (await _products.doc(id).get()).data();
      final convertedAt = data?['unitsConvertedAt'];
      if (convertedAt is Timestamp &&
          documentDate.isBefore(convertedAt.toDate())) {
        names.add(safeString(data!['name'], id));
      }
    }
    return names;
  }

  Future<void> addStock({
    required String productId,
    required String productName,
    required int quantity,
    required String location,
    required String userId,
    required String userName,
    String reason = '',
    String vendorId = '',
    String vendorName = '',
    String? expectedBaseUnit,
    DateTime? documentDate,
    double? unitCostAtSale,
  }) async {
    if (quantity <= 0) throw ArgumentError('quantity must be > 0');
    location = location.trim();
    final stockTransaction = StockTransactionModel(
      id: '',
      productId: productId,
      productName: productName,
      type: TransactionType.stockIn,
      quantity: quantity,
      location: location,
      reason: reason,
      userId: userId,
      userName: userName,
      date: DateTime.now(),
      vendorId: vendorId,
      vendorName: vendorName,
      unitCostAtSale: unitCostAtSale,
    );

    await _firestore.runTransaction((txn) async {
      final productRef = _products.doc(productId);
      final snapshot = await txn.get(productRef);
      if (!snapshot.exists) throw Exception('Product not found');
      _assertUnitsUnchanged(
        snapshot.data(),
        expectedBaseUnit: expectedBaseUnit,
        documentDate: documentDate,
      );

      final txnRef = _transactions.doc();
      txn.set(txnRef, stockTransaction.toMap());

      final auditRef = _auditLogs.doc();
      final auditLog = AuditLogModel(
        id: auditRef.id,
        action: 'stock_in',
        entityType: 'Product',
        entityId: productId,
        entityName: productName,
        userId: userId,
        userName: userName,
        changes: {
          'quantityChange': quantity,
          'location': location,
          'reason': reason,
          'vendorName': vendorName,
        },
        timestamp: DateTime.now(),
      );
      txn.set(auditRef, auditLog.toMap());

      // Merge the whole map rather than writing 'locationQuantities.$location'.
      // A dotted key is a Firestore *field path*, so a location containing a
      // dot ("Rack 1.2") would create a nested map that _toIntMap reads back
      // as 0 — silently destroying the stock. This also keeps addStock
      // consistent with removeStock, which already writes the map whole.
      final locMap = _toIntMap(
        (snapshot.data()?['locationQuantities'] as Map<dynamic, dynamic>?),
      );
      final bucket = _normalizeLocation(location);
      locMap[bucket] = (locMap[bucket] ?? 0) + quantity;

      final updates = <String, dynamic>{
        'quantity': _sumMapValues(locMap),
        'locationQuantities': locMap,
        'updatedAt': Timestamp.now(),
      };
      if (vendorId.isNotEmpty) {
        updates['lastVendorId'] = vendorId;
        updates['lastVendorName'] = vendorName;
      }
      txn.update(productRef, updates);
    });
  }

  Future<void> removeStock({
    required String productId,
    required String productName,
    required int quantity,
    required String location,
    required String userId,
    required String userName,
    String reason = '',
    String vendorId = '',
    String vendorName = '',
    String? expectedBaseUnit,
    DateTime? documentDate,
    double? unitCostAtSale,
    bool snapshotLiveCost = true,
  }) async {
    // Matches addStock. Without it a negative quantity sailed through: the
    // availability check below reads `availableLocQty < quantity`, which is
    // false for anything negative, and the write then *increased* stock while
    // recording a stock-out row. StockProvider guards its own callers, but
    // billing, returns, sales orders and purchase orders all call this
    // directly, so the invariant was resting on convention at four call sites.
    if (quantity <= 0) throw ArgumentError('quantity must be > 0');
    location = location.trim();
    await _firestore.runTransaction((txn) async {
      final docRef = _products.doc(productId);
      final snapshot = await txn.get(docRef);

      if (!snapshot.exists) throw Exception('Product not found');
      _assertUnitsUnchanged(
        snapshot.data(),
        expectedBaseUnit: expectedBaseUnit,
        documentDate: documentDate,
      );

      final data = snapshot.data()!;
      final allLocQty = _toIntMap(
        (data['locationQuantities'] as Map<dynamic, dynamic>?),
      );
      final allHeldQty = _toIntMap(
        (data['heldLocationQuantities'] as Map<dynamic, dynamic>?),
      );
      final locQty = allLocQty[location] ?? 0;
      final heldLocQty = allHeldQty[location] ?? 0;
      final availableLocQty = locQty - heldLocQty;
      final unit = data['unit'] ?? 'pcs';
      if (availableLocQty < quantity) {
        throw Exception(
          'Not enough available stock at $location. Available: $availableLocQty $unit',
        );
      }
      // Global guard: location-less (product-level) reservations are not tied
      // to a location, so removing from here must not drop total on-hand below
      // the total held across the product.
      final totalOnHand = _sumMapValues(allLocQty);
      final totalHeld = _sumMapValues(allHeldQty);
      if (totalOnHand - quantity < totalHeld) {
        final globalAvailable = totalOnHand - totalHeld;
        throw Exception(
          'Some units are on hold. Available to remove: '
          '${globalAvailable < 0 ? 0 : globalAvailable} $unit',
        );
      }

      final frozenCost =
          unitCostAtSale ??
          (snapshotLiveCost ? _liveCostFromProductData(data) : null);
      final stockTransaction = StockTransactionModel(
        id: '',
        productId: productId,
        productName: productName,
        type: TransactionType.stockOut,
        quantity: quantity,
        location: location,
        reason: reason,
        userId: userId,
        userName: userName,
        date: DateTime.now(),
        vendorId: vendorId,
        vendorName: vendorName,
        unitCostAtSale: frozenCost,
      );

      final txnRef = _transactions.doc();
      txn.set(txnRef, stockTransaction.toMap());

      final auditRef = _auditLogs.doc();
      final auditLog = AuditLogModel(
        id: auditRef.id,
        action: 'stock_out',
        entityType: 'Product',
        entityId: productId,
        entityName: productName,
        userId: userId,
        userName: userName,
        changes: {
          'quantityChange': -quantity,
          'location': location,
          'reason': reason,
          'vendorName': vendorName,
        },
        timestamp: DateTime.now(),
      );
      txn.set(auditRef, auditLog.toMap());

      final newLocQty = locQty - quantity;
      final locMap = Map<String, dynamic>.from(
        data['locationQuantities'] ?? {},
      );

      if (newLocQty <= 0) {
        locMap.remove(location);
      } else {
        locMap[location] = newLocQty;
      }

      final totalQty = locMap.values.fold<int>(
        0,
        (acc, v) => acc + ((v as num?)?.toInt() ?? 0),
      );

      final updates = <String, dynamic>{
        'quantity': totalQty,
        'locationQuantities': locMap,
        'updatedAt': Timestamp.now(),
      };

      txn.update(docRef, updates);
    });
  }

  Map<String, int> _toIntMap(Map<dynamic, dynamic>? raw) {
    if (raw == null) return {};
    final map = <String, int>{};
    raw.forEach((key, value) {
      final k = key.toString();
      final v = (value as num?)?.toInt() ?? 0;
      if (v > 0) map[k] = v;
    });
    return map;
  }

  int _sumMapValues(Map<String, int> map) {
    return map.values.fold<int>(0, (total, value) => total + value);
  }

  /// Throws unless [quantity] units can leave [location] without eating into
  /// stock that is on hold.
  ///
  /// [removeStock] has always enforced this; damage, transfer and adjustment
  /// did not, so reserved units could be written off or moved away and leave
  /// heldQuantity > quantity (availableQuantity then clamps to 0 and a
  /// confirmed order silently loses its reservation).
  ///
  /// Two checks, because reservations are tracked two ways: per-location, and
  /// product-level (the kUnassignedHoldLocation bucket) which is not tied to
  /// any one location.
  void _assertAvailableAtLocation(
    Map<String, dynamic> productData,
    String location,
    int quantity,
  ) {
    final allLocQty = _toIntMap(
      (productData['locationQuantities'] as Map<dynamic, dynamic>?),
    );
    final allHeldQty = _toIntMap(
      (productData['heldLocationQuantities'] as Map<dynamic, dynamic>?),
    );
    final unit = productData['unit'] ?? 'pcs';

    final availableHere =
        (allLocQty[location] ?? 0) - (allHeldQty[location] ?? 0);
    if (availableHere < quantity) {
      throw Exception(
        'Not enough available stock at $location. '
        'Available: ${availableHere < 0 ? 0 : availableHere} $unit',
      );
    }

    final totalOnHand = _sumMapValues(allLocQty);
    final totalHeld = _sumMapValues(allHeldQty);
    if (totalOnHand - quantity < totalHeld) {
      final globalAvailable = totalOnHand - totalHeld;
      throw Exception(
        'Some units are on hold. Available: '
        '${globalAvailable < 0 ? 0 : globalAvailable} $unit',
      );
    }
  }

  String _normalizeLocation(String location) {
    final trimmed = location.trim();
    return trimmed.isEmpty ? 'Main' : trimmed;
  }

  Future<String> createStockHold({
    required String productId,
    required String productName,
    required int quantity,
    required String location,
    required String userId,
    required String userName,
    StockHoldSourceType sourceType = StockHoldSourceType.manual,
    String sourceId = '',
    String challanNumber = '',
    String reason = '',
    String notes = '',
    DateTime? expiresAt,
  }) async {
    if (quantity <= 0) throw ArgumentError('quantity must be > 0');
    location = location.trim();

    final holdRef = _stockHolds.doc();
    final now = DateTime.now();
    final hold = StockHoldModel(
      id: holdRef.id,
      productId: productId,
      productName: productName,
      location: location,
      quantity: quantity,
      status: StockHoldStatus.active,
      sourceType: sourceType,
      sourceId: sourceId,
      challanNumber: challanNumber.trim(),
      reason: reason,
      notes: notes,
      createdBy: userId,
      createdByName: userName,
      createdAt: now,
      updatedAt: now,
      expiresAt: expiresAt,
    );

    await _firestore.runTransaction((txn) async {
      final productRef = _products.doc(productId);
      final productSnap = await txn.get(productRef);
      if (!productSnap.exists) throw Exception('Product not found');
      final data = productSnap.data()!;

      final locationQuantities = _toIntMap(
        (data['locationQuantities'] as Map<dynamic, dynamic>?),
      );
      final heldLocationQuantities = _toIntMap(
        (data['heldLocationQuantities'] as Map<dynamic, dynamic>?),
      );
      final unit = data['unit'] ?? 'pcs';

      // Bucket the reservation under the chosen location, or under the
      // unassigned sentinel for location-less (product-level) holds.
      final bucket = location.isEmpty ? kUnassignedHoldLocation : location;

      if (location.isEmpty) {
        // Product-level reservation: validate against total available.
        final onHandTotal = _sumMapValues(locationQuantities);
        final heldTotalBefore = _sumMapValues(heldLocationQuantities);
        final available = onHandTotal - heldTotalBefore;
        if (available < quantity) {
          throw Exception(
            'Not enough available stock. Available: $available $unit',
          );
        }
      } else {
        final onHand = locationQuantities[location] ?? 0;
        final held = heldLocationQuantities[location] ?? 0;
        final available = onHand - held;
        if (available < quantity) {
          throw Exception(
            'Not enough available stock at $location. Available: $available $unit',
          );
        }
      }

      heldLocationQuantities[bucket] =
          (heldLocationQuantities[bucket] ?? 0) + quantity;
      final heldTotal = _sumMapValues(heldLocationQuantities);

      txn.set(holdRef, hold.toMap());
      txn.update(productRef, {
        'heldQuantity': heldTotal,
        'heldLocationQuantities': heldLocationQuantities,
        'updatedAt': Timestamp.now(),
      });
      txn.set(
        _transactions.doc(),
        StockTransactionModel(
          id: '',
          productId: productId,
          productName: productName,
          type: TransactionType.hold,
          quantity: quantity,
          location: location,
          reason: reason.isNotEmpty ? reason : 'Stock hold created',
          userId: userId,
          userName: userName,
          date: now,
        ).toMap(),
      );
    });

    return holdRef.id;
  }

  /// Creates multiple location-less manual holds under a single challan in one
  /// transaction. Each entry reserves stock at the product level; if any item
  /// lacks available stock the whole batch is rolled back.
  Future<List<String>> createStockHoldsBatch({
    required List<StockHoldBatchItem> items,
    required String userId,
    required String userName,
    String challanNumber = '',
    String reason = '',
    String notes = '',
    DateTime? expiresAt,
  }) async {
    final filtered = items.where((e) => e.quantity > 0).toList();
    if (filtered.isEmpty) {
      throw ArgumentError('At least one item with quantity > 0 is required');
    }

    // Aggregate quantities per product so the same product picked twice is
    // validated against its combined reservation.
    final totalByProduct = <String, int>{};
    for (final item in filtered) {
      totalByProduct[item.productId] =
          (totalByProduct[item.productId] ?? 0) + item.quantity;
    }

    final now = DateTime.now();
    final trimmedChallan = challanNumber.trim();
    final holdIds = <String>[];

    await _firestore.runTransaction((txn) async {
      // Read all products first (Firestore requires reads before writes).
      final productRefs = <String, DocumentReference<Map<String, dynamic>>>{};
      final productData = <String, Map<String, dynamic>>{};
      for (final productId in totalByProduct.keys) {
        final ref = _products.doc(productId);
        final snap = await txn.get(ref);
        if (!snap.exists) {
          throw Exception('Product not found for one of the held items.');
        }
        productRefs[productId] = ref;
        productData[productId] = snap.data()!;
      }
      for (final item in filtered) {
        _assertUnitsUnchanged(
          productData[item.productId],
          expectedBaseUnit: item.expectedBaseUnit,
        );
      }

      // Validate availability per product against total reservation.
      for (final entry in totalByProduct.entries) {
        final data = productData[entry.key]!;
        final locationQuantities = _toIntMap(
          (data['locationQuantities'] as Map<dynamic, dynamic>?),
        );
        final heldLocationQuantities = _toIntMap(
          (data['heldLocationQuantities'] as Map<dynamic, dynamic>?),
        );
        final onHandTotal = _sumMapValues(locationQuantities);
        final heldTotalBefore = _sumMapValues(heldLocationQuantities);
        final available = onHandTotal - heldTotalBefore;
        final unit = data['unit'] ?? 'pcs';
        if (available < entry.value) {
          final name = data['name'] ?? 'product';
          throw Exception(
            'Not enough available stock for $name. '
            'Available: $available $unit, requested: ${entry.value}.',
          );
        }
      }

      // Apply reservations + create hold docs + transactions.
      final heldMaps = <String, Map<String, int>>{};
      for (final entry in totalByProduct.entries) {
        heldMaps[entry.key] = _toIntMap(
          (productData[entry.key]!['heldLocationQuantities']
              as Map<dynamic, dynamic>?),
        );
      }

      for (final item in filtered) {
        final holdRef = _stockHolds.doc();
        holdIds.add(holdRef.id);
        final hold = StockHoldModel(
          id: holdRef.id,
          productId: item.productId,
          productName: item.productName,
          location: '',
          quantity: item.quantity,
          status: StockHoldStatus.active,
          sourceType: StockHoldSourceType.manual,
          challanNumber: trimmedChallan,
          reason: reason,
          notes: notes,
          createdBy: userId,
          createdByName: userName,
          createdAt: now,
          updatedAt: now,
          expiresAt: expiresAt,
        );
        final heldMap = heldMaps[item.productId]!;
        heldMap[kUnassignedHoldLocation] =
            (heldMap[kUnassignedHoldLocation] ?? 0) + item.quantity;

        txn.set(holdRef, hold.toMap());
        txn.set(
          _transactions.doc(),
          StockTransactionModel(
            id: '',
            productId: item.productId,
            productName: item.productName,
            type: TransactionType.hold,
            quantity: item.quantity,
            location: '',
            reason: reason.isNotEmpty
                ? reason
                : 'Stock hold created'
                      '${trimmedChallan.isNotEmpty ? ' (Challan $trimmedChallan)' : ''}',
            userId: userId,
            userName: userName,
            date: now,
          ).toMap(),
        );
      }

      for (final entry in totalByProduct.entries) {
        final heldMap = heldMaps[entry.key]!;
        txn.update(productRefs[entry.key]!, {
          'heldQuantity': _sumMapValues(heldMap),
          'heldLocationQuantities': heldMap,
          'updatedAt': Timestamp.now(),
        });
      }
    });

    return holdIds;
  }

  Future<void> releaseStockHold({
    required String holdId,
    required String userId,
    required String userName,
    String reason = '',
  }) async {
    await _firestore.runTransaction((txn) async {
      final holdRef = _stockHolds.doc(holdId);
      final holdSnap = await txn.get(holdRef);
      if (!holdSnap.exists) throw Exception('Hold not found');
      final hold = StockHoldModel.fromMap(holdSnap.data()!, holdSnap.id);
      final releasableQty = hold.remainingQuantity;
      if (releasableQty <= 0) return;

      final productRef = _products.doc(hold.productId);
      final productSnap = await txn.get(productRef);
      if (!productSnap.exists) throw Exception('Product not found');
      final data = productSnap.data()!;
      final heldLocationQuantities = _toIntMap(
        (data['heldLocationQuantities'] as Map<dynamic, dynamic>?),
      );
      final bucket = hold.hasLocation ? hold.location : kUnassignedHoldLocation;
      final currentHeld = heldLocationQuantities[bucket] ?? 0;
      final nextHeld = currentHeld - releasableQty;
      if (nextHeld <= 0) {
        heldLocationQuantities.remove(bucket);
      } else {
        heldLocationQuantities[bucket] = nextHeld;
      }
      final heldTotal = _sumMapValues(heldLocationQuantities);
      final now = DateTime.now();

      txn.update(holdRef, {
        'releasedQuantity': hold.releasedQuantity + releasableQty,
        'status': 'released',
        'updatedAt': Timestamp.fromDate(now),
      });
      txn.update(productRef, {
        'heldQuantity': heldTotal,
        'heldLocationQuantities': heldLocationQuantities,
        'updatedAt': Timestamp.now(),
      });
      txn.set(
        _transactions.doc(),
        StockTransactionModel(
          id: '',
          productId: hold.productId,
          productName: hold.productName,
          type: TransactionType.holdRelease,
          quantity: releasableQty,
          location: hold.location,
          reason: reason.isNotEmpty ? reason : 'Hold released',
          userId: userId,
          userName: userName,
          date: now,
        ).toMap(),
      );
    });
  }

  /// Partially (or fully) unholds [quantity] units from a single hold without
  /// shipping them: reduces the held reservation, returns stock to available.
  Future<void> releaseStockHoldQuantity({
    required String holdId,
    required int quantity,
    required String userId,
    required String userName,
    String reason = '',
  }) async {
    if (quantity <= 0) throw ArgumentError('quantity must be > 0');
    await _firestore.runTransaction((txn) async {
      final holdRef = _stockHolds.doc(holdId);
      final holdSnap = await txn.get(holdRef);
      if (!holdSnap.exists) throw Exception('Hold not found');
      final hold = StockHoldModel.fromMap(holdSnap.data()!, holdSnap.id);
      final releasable = hold.remainingQuantity;
      if (releasable <= 0) return;
      final releaseQty = quantity > releasable ? releasable : quantity;

      final productRef = _products.doc(hold.productId);
      final productSnap = await txn.get(productRef);
      if (!productSnap.exists) throw Exception('Product not found');
      final data = productSnap.data()!;
      final heldLocationQuantities = _toIntMap(
        (data['heldLocationQuantities'] as Map<dynamic, dynamic>?),
      );
      final bucket = hold.hasLocation ? hold.location : kUnassignedHoldLocation;
      final currentHeld = heldLocationQuantities[bucket] ?? 0;
      final nextHeld = currentHeld - releaseQty;
      if (nextHeld <= 0) {
        heldLocationQuantities.remove(bucket);
      } else {
        heldLocationQuantities[bucket] = nextHeld;
      }
      final heldTotal = _sumMapValues(heldLocationQuantities);
      final now = DateTime.now();
      final newReleased = hold.releasedQuantity + releaseQty;
      final remainingAfter =
          hold.quantity - hold.consumedQuantity - newReleased;
      final nextStatus = remainingAfter <= 0
          ? 'released'
          : (hold.status == StockHoldStatus.partiallyConsumed
                ? 'partially_consumed'
                : 'active');

      txn.update(holdRef, {
        'releasedQuantity': newReleased,
        'status': nextStatus,
        'updatedAt': Timestamp.fromDate(now),
      });
      txn.update(productRef, {
        'heldQuantity': heldTotal,
        'heldLocationQuantities': heldLocationQuantities,
        'updatedAt': Timestamp.now(),
      });
      txn.set(
        _transactions.doc(),
        StockTransactionModel(
          id: '',
          productId: hold.productId,
          productName: hold.productName,
          type: TransactionType.holdRelease,
          quantity: releaseQty,
          location: hold.location,
          reason: reason.isNotEmpty ? reason : 'Hold partially released',
          userId: userId,
          userName: userName,
          date: now,
        ).toMap(),
      );
    });
  }

  /// Despatches [quantity] units from a specific hold: marks the hold consumed
  /// and physically removes the units from on-hand stock (a real stock out).
  Future<void> dispatchHoldQuantity({
    required String holdId,
    required int quantity,
    required String userId,
    required String userName,
    String location = '',
    String reason = '',
    double? unitCostAtSale,
  }) async {
    if (quantity <= 0) throw ArgumentError('quantity must be > 0');
    location = location.trim();
    await _firestore.runTransaction((txn) async {
      final holdRef = _stockHolds.doc(holdId);
      final holdSnap = await txn.get(holdRef);
      if (!holdSnap.exists) throw Exception('Hold not found');
      final hold = StockHoldModel.fromMap(holdSnap.data()!, holdSnap.id);
      final dispatchable = hold.remainingQuantity;
      if (dispatchable <= 0) throw Exception('Nothing left to despatch.');
      final dispatchQty = quantity > dispatchable ? dispatchable : quantity;

      // The physical location stock leaves from. For location-bound holds it is
      // the hold's reserved location; location-less holds require an explicit
      // despatch location chosen by the caller.
      final dispatchLocation = hold.hasLocation ? hold.location : location;
      if (dispatchLocation.isEmpty) {
        throw Exception('Select a location to despatch from.');
      }
      // The bucket where this hold's reservation is tracked.
      final reservedBucket = hold.hasLocation
          ? hold.location
          : kUnassignedHoldLocation;

      final productRef = _products.doc(hold.productId);
      final productSnap = await txn.get(productRef);
      if (!productSnap.exists) throw Exception('Product not found');
      final data = productSnap.data()!;
      final heldLocationQuantities = _toIntMap(
        (data['heldLocationQuantities'] as Map<dynamic, dynamic>?),
      );
      final locationQuantities = _toIntMap(
        (data['locationQuantities'] as Map<dynamic, dynamic>?),
      );

      final unit = data['unit'] ?? 'pcs';
      final onHand = locationQuantities[dispatchLocation] ?? 0;
      if (onHand < dispatchQty) {
        throw Exception(
          'Not enough stock at $dispatchLocation. On hand: $onHand $unit',
        );
      }

      final currentHeld = heldLocationQuantities[reservedBucket] ?? 0;
      final nextHeld = currentHeld - dispatchQty;
      if (nextHeld <= 0) {
        heldLocationQuantities.remove(reservedBucket);
      } else {
        heldLocationQuantities[reservedBucket] = nextHeld;
      }
      final nextOnHand = onHand - dispatchQty;
      if (nextOnHand <= 0) {
        locationQuantities.remove(dispatchLocation);
      } else {
        locationQuantities[dispatchLocation] = nextOnHand;
      }
      final heldTotal = _sumMapValues(heldLocationQuantities);
      final onHandTotal = _sumMapValues(locationQuantities);
      final now = DateTime.now();
      final newConsumed = hold.consumedQuantity + dispatchQty;
      final remainingAfter =
          hold.quantity - newConsumed - hold.releasedQuantity;
      final nextStatus = remainingAfter <= 0
          ? 'consumed'
          : 'partially_consumed';

      txn.update(holdRef, {
        'consumedQuantity': newConsumed,
        'status': nextStatus,
        'updatedAt': Timestamp.fromDate(now),
        'lastConsumedBy': userId,
        'lastConsumedByName': userName,
      });
      txn.update(productRef, {
        'quantity': onHandTotal,
        'locationQuantities': locationQuantities,
        'heldQuantity': heldTotal,
        'heldLocationQuantities': heldLocationQuantities,
        'updatedAt': Timestamp.now(),
      });
      txn.set(
        _transactions.doc(),
        StockTransactionModel(
          id: '',
          productId: hold.productId,
          productName: hold.productName,
          type: TransactionType.stockOut,
          quantity: dispatchQty,
          location: dispatchLocation,
          reason: reason.isNotEmpty
              ? reason
              : 'Despatched from held stock'
                    '${hold.challanNumber.isNotEmpty ? ' (Challan ${hold.challanNumber})' : ''}',
          userId: userId,
          userName: userName,
          date: now,
          unitCostAtSale: unitCostAtSale ?? _liveCostFromProductData(data),
        ).toMap(),
      );
    });
  }

  Future<int> consumeHeldStockForOutbound({
    required String productId,
    required String productName,
    required int quantity,
    required String location,
    required String userId,
    required String userName,
    String sourceType = 'sales_order',
    String sourceId = '',
    String reason = '',
    double? unitCostAtSale,
    bool snapshotLiveCost = true,
  }) async {
    if (quantity <= 0) return 0;
    location = _normalizeLocation(location);

    // Pick the candidate holds BEFORE opening the transaction. A query issued
    // inside runTransaction is not a transactional read: it takes part in no
    // conflict detection, so the quantities it returns can be stale and the
    // writes derived from them are blind. Two concurrent despatches could
    // therefore consume the same hold twice. Only the ordering is decided here
    // (createdAt / sourceType / sourceId are immutable); every quantity is
    // re-read transactionally below.
    final candidateQuery = await _stockHolds
        .where('productId', isEqualTo: productId)
        .where('location', isEqualTo: location)
        .where('status', whereIn: ['active', 'partially_consumed'])
        .get();

    bool matchesSource(Map<String, dynamic> d) =>
        sourceId.isNotEmpty &&
        (d['sourceType']?.toString() ?? '') == sourceType &&
        (d['sourceId']?.toString() ?? '') == sourceId;
    bool isManualHold(Map<String, dynamic> d) =>
        (d['sourceType']?.toString() ?? 'manual') == 'manual';

    final sortedDocs = candidateQuery.docs.toList()
      ..sort((a, b) {
        final aTime =
            (a.data()['createdAt'] as Timestamp?)?.toDate() ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final bTime =
            (b.data()['createdAt'] as Timestamp?)?.toDate() ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return aTime.compareTo(bTime);
      });

    // Consume this source's own holds first, then fall back to manual holds.
    // Never consume holds reserved by a *different* order/invoice, so one
    // document can't silently eat another order's reservation.
    final orderedRefs = <DocumentReference<Map<String, dynamic>>>[
      ...sortedDocs
          .where((d) => matchesSource(d.data()))
          .map((d) => d.reference),
      ...sortedDocs
          .where((d) => !matchesSource(d.data()) && isManualHold(d.data()))
          .map((d) => d.reference),
    ];
    if (orderedRefs.isEmpty) return 0;

    return _firestore.runTransaction((txn) async {
      final productRef = _products.doc(productId);
      final productSnap = await txn.get(productRef);
      if (!productSnap.exists) throw Exception('Product not found');

      // All reads must precede all writes inside a transaction, so re-read
      // every candidate hold up front.
      final holdSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final ref in orderedRefs) {
        holdSnaps.add(await txn.get(ref));
      }

      final data = productSnap.data()!;
      final heldLocationQuantities = _toIntMap(
        (data['heldLocationQuantities'] as Map<dynamic, dynamic>?),
      );
      final locationQuantities = _toIntMap(
        (data['locationQuantities'] as Map<dynamic, dynamic>?),
      );
      final heldAtLocation = heldLocationQuantities[location] ?? 0;
      final consumeQty = heldAtLocation < quantity ? heldAtLocation : quantity;
      if (consumeQty <= 0) return 0;

      var remainingToConsume = consumeQty;
      var actualConsumed = 0;
      final now = DateTime.now();

      for (final snap in holdSnaps) {
        if (remainingToConsume <= 0) break;
        if (!snap.exists) continue;
        final hold = StockHoldModel.fromMap(snap.data()!, snap.id);
        // Re-check status from the transactional read: another despatch may
        // have consumed this hold between the query above and here.
        if (hold.status != StockHoldStatus.active &&
            hold.status != StockHoldStatus.partiallyConsumed) {
          continue;
        }
        final available = hold.remainingQuantity;
        if (available <= 0) continue;
        final take = available < remainingToConsume
            ? available
            : remainingToConsume;
        final newConsumed = hold.consumedQuantity + take;
        final remainingAfter =
            hold.quantity - newConsumed - hold.releasedQuantity;
        final status = remainingAfter <= 0 ? 'consumed' : 'partially_consumed';
        txn.update(snap.reference, {
          'consumedQuantity': newConsumed,
          'status': status,
          'updatedAt': Timestamp.fromDate(now),
          'lastConsumedBy': userId,
          'lastConsumedByName': userName,
          'lastConsumedSourceType': sourceType,
          'lastConsumedSourceId': sourceId,
        });
        actualConsumed += take;
        remainingToConsume -= take;
      }

      if (actualConsumed <= 0) return 0;
      final newHeldAtLocation = heldAtLocation - actualConsumed;
      if (newHeldAtLocation <= 0) {
        heldLocationQuantities.remove(location);
      } else {
        heldLocationQuantities[location] = newHeldAtLocation;
      }
      final heldTotal = _sumMapValues(heldLocationQuantities);

      // Despatching held units physically removes them from stock: reduce the
      // on-hand count at the location alongside releasing the reservation.
      final onHandAtLocation = locationQuantities[location] ?? 0;
      // Consumption is capped by the *held* figure above but was never checked
      // against on-hand, and the clamp below turns a negative result into a
      // clean 0. So once the held ≤ on-hand invariant was broken, a despatch
      // quietly discarded the excess and wrote a stock_out row for more units
      // than actually left — the ledger and the shelf disagreeing, with nothing
      // reported. Every other deduction path validates on-hand first.
      if (actualConsumed > onHandAtLocation) {
        throw Exception(
          'Only $onHandAtLocation unit(s) are on hand at $location, but '
          '$actualConsumed are reserved there. Recount this product before '
          'despatching — see Data Health.',
        );
      }
      final newOnHand = onHandAtLocation - actualConsumed;
      if (newOnHand <= 0) {
        locationQuantities.remove(location);
      } else {
        locationQuantities[location] = newOnHand;
      }
      final onHandTotal = _sumMapValues(locationQuantities);

      txn.update(productRef, {
        'quantity': onHandTotal,
        'locationQuantities': locationQuantities,
        'heldQuantity': heldTotal,
        'heldLocationQuantities': heldLocationQuantities,
        'updatedAt': Timestamp.now(),
      });
      txn.set(
        _transactions.doc(),
        StockTransactionModel(
          id: '',
          productId: productId,
          productName: productName,
          type: TransactionType.stockOut,
          quantity: actualConsumed,
          location: location,
          reason: reason.isNotEmpty ? reason : 'Despatched from held stock',
          userId: userId,
          userName: userName,
          date: now,
          unitCostAtSale:
              unitCostAtSale ??
              (snapshotLiveCost ? _liveCostFromProductData(data) : null),
        ).toMap(),
      );
      return actualConsumed;
    });
  }

  Future<void> syncSalesOrderHoldsOnConfirmOrEdit({
    required SalesOrderModel order,
    SalesOrderModel? previousOrder,
    required String userId,
    required String userName,
    String defaultLocation = 'Main',
  }) async {
    defaultLocation = _normalizeLocation(defaultLocation);
    final shouldHold = order.status == SOStatus.confirmed;
    final previousShouldHold = previousOrder?.status == SOStatus.confirmed;

    Future<void> releaseAllOrderHolds(String orderId) async {
      if (orderId.trim().isEmpty) return;
      final holds = await _stockHolds
          .where('sourceType', isEqualTo: 'sales_order')
          .where('sourceId', isEqualTo: orderId)
          .where('status', whereIn: ['active', 'partially_consumed'])
          .get();
      for (final hold in holds.docs) {
        await releaseStockHold(
          holdId: hold.id,
          userId: userId,
          userName: userName,
          reason: 'SO #${orderId.substring(0, 6)} hold release',
        );
      }
    }

    if (!shouldHold) {
      if (previousShouldHold) {
        await releaseAllOrderHolds(order.id);
      }
      return;
    }

    // Reserve only the undispatched remainder of each line so a partially
    // dispatched order keeps holds for what is still to ship (and never
    // re-reserves units that were already dispatched).
    // Only count the previous order's quantities as already-reserved when it
    // actually held stock (i.e. it was confirmed). For a draft/cancelled
    // previous state there are no holds, so treating its line quantities as
    // held would make delta = 0 and skip reserving on confirm.
    final prevQtyByProduct = <String, int>{};
    if (previousOrder != null && previousShouldHold) {
      for (final item in previousOrder.items) {
        prevQtyByProduct[item.productId] =
            (prevQtyByProduct[item.productId] ?? 0) + item.remainingToDispatch;
      }
    }

    final nextQtyByProduct = <String, int>{};
    for (final item in order.items) {
      nextQtyByProduct[item.productId] =
          (nextQtyByProduct[item.productId] ?? 0) + item.remainingToDispatch;
    }

    final productNames = <String, String>{};
    for (final item in order.items) {
      productNames[item.productId] = item.productName;
    }
    for (final item in previousOrder?.items ?? const <SOItem>[]) {
      productNames[item.productId] = item.productName;
    }

    final allProductIds = <String>{
      ...prevQtyByProduct.keys,
      ...nextQtyByProduct.keys,
    };

    // Pre-validate availability for every product that needs additional
    // reservation BEFORE creating any hold. Holds are created one product at a
    // time (each in its own transaction), so without this pass a later product
    // running short would throw after earlier products' holds were already
    // committed, leaving orphaned reservations behind.
    // Docs read once here and reused by the reservation pass below — the two
    // loops previously fetched the same products, doubling the billed reads.
    final reservationDocs = <String, Map<String, dynamic>>{};

    // Fetched in parallel: one product per round-trip meant confirming a
    // 20-line order sat waiting on twenty sequential reads before the
    // availability check could even start.
    final reserveIds = [
      for (final productId in allProductIds)
        if ((nextQtyByProduct[productId] ?? 0) -
                (prevQtyByProduct[productId] ?? 0) >
            0)
          productId,
    ];
    final reserveSnaps = await Future.wait(
      reserveIds.map((id) => _products.doc(id).get()),
    );

    for (var i = 0; i < reserveIds.length; i++) {
      final productId = reserveIds[i];
      final delta =
          (nextQtyByProduct[productId] ?? 0) -
          (prevQtyByProduct[productId] ?? 0);
      final productSnap = reserveSnaps[i];
      if (!productSnap.exists) {
        throw Exception('Product not found for sales order reservation.');
      }
      final productData = productSnap.data()!;
      reservationDocs[productId] = productData;
      final locationQuantities = _toIntMap(
        (productData['locationQuantities'] as Map<dynamic, dynamic>?),
      );
      final heldLocationQuantities = _toIntMap(
        (productData['heldLocationQuantities'] as Map<dynamic, dynamic>?),
      );
      final available =
          _sumMapValues(locationQuantities) -
          _sumMapValues(heldLocationQuantities);
      if (available < delta) {
        throw Exception(
          'Not enough available stock to reserve for '
          '${productNames[productId] ?? 'product'}. '
          'Required: $delta, available: ${available < 0 ? 0 : available}.',
        );
      }
    }

    // Reservations for every product are planned first and committed in one
    // transaction below. Creating them one product at a time (each its own
    // transaction) meant a later product running short left the earlier
    // products' holds already committed — orphaned reservations against an
    // order that never got confirmed.
    final plannedHolds = <_PlannedHold>[];

    for (final productId in allProductIds) {
      final prevQty = prevQtyByProduct[productId] ?? 0;
      final nextQty = nextQtyByProduct[productId] ?? 0;
      final delta = nextQty - prevQty;
      if (delta == 0) continue;

      if (delta > 0) {
        final productData = reservationDocs[productId];
        if (productData == null) {
          throw Exception('Product not found for sales order reservation.');
        }
        final locationQuantities = _toIntMap(
          (productData['locationQuantities'] as Map<dynamic, dynamic>?),
        );
        final heldLocationQuantities = _toIntMap(
          (productData['heldLocationQuantities'] as Map<dynamic, dynamic>?),
        );

        final locations = <String>[];
        if (locationQuantities.containsKey(defaultLocation)) {
          locations.add(defaultLocation);
        }
        for (final loc in locationQuantities.keys) {
          if (!locations.contains(loc)) locations.add(loc);
        }

        // Product-level budget honoring location-less manual holds: the total
        // we may reserve cannot exceed total on-hand minus everything already
        // held (including the unassigned sentinel bucket).
        final totalOnHand = _sumMapValues(locationQuantities);
        final totalHeld = _sumMapValues(heldLocationQuantities);
        var globalBudget = totalOnHand - totalHeld;

        var remaining = delta;
        for (final loc in locations) {
          if (remaining <= 0 || globalBudget <= 0) break;
          final onHand = locationQuantities[loc] ?? 0;
          final held = heldLocationQuantities[loc] ?? 0;
          final available = onHand - held;
          if (available <= 0) continue;
          var reserveQty = available < remaining ? available : remaining;
          if (reserveQty > globalBudget) reserveQty = globalBudget;
          if (reserveQty <= 0) continue;
          plannedHolds.add(
            _PlannedHold(
              productId: productId,
              productName: productNames[productId] ?? '',
              location: loc,
              quantity: reserveQty,
            ),
          );
          remaining -= reserveQty;
          globalBudget -= reserveQty;
        }

        if (remaining > 0) {
          final totalAvailable = totalOnHand - totalHeld;
          throw Exception(
            'Not enough available stock to reserve for ${productNames[productId] ?? 'product'}. '
            'Required: $delta, available: ${totalAvailable < 0 ? 0 : totalAvailable}.',
          );
        }
      } else {
        var releaseRemaining = -delta;
        final holds = await _stockHolds
            .where('sourceType', isEqualTo: 'sales_order')
            .where('sourceId', isEqualTo: order.id)
            .where('productId', isEqualTo: productId)
            .where('status', whereIn: ['active', 'partially_consumed'])
            .get();
        for (final holdDoc in holds.docs) {
          if (releaseRemaining <= 0) break;
          final hold = StockHoldModel.fromMap(holdDoc.data(), holdDoc.id);
          final releasable = hold.remainingQuantity;
          if (releasable <= 0) continue;
          if (releasable <= releaseRemaining) {
            await releaseStockHold(
              holdId: hold.id,
              userId: userId,
              userName: userName,
              reason: 'SO #${order.id.substring(0, 6)} qty reduced',
            );
            releaseRemaining -= releasable;
          } else {
            await _firestore.runTransaction((txn) async {
              // The hold is re-read *inside* the transaction. It used to be
              // written from the non-transactional query above —
              // `hold.releasedQuantity + releaseRemaining` off a stale base —
              // so two concurrent edits each releasing 5 both read 0 and both
              // wrote 5, while each decremented the product's held map by 5 in
              // its own transaction. Both stuck: 10 units of reservation
              // vanished for 5 released, and the hold and the product no longer
              // agreed. The sibling consumeHeldStockForOutbound documents this
              // exact hazard; it simply had not been applied here.
              final holdSnap = await txn.get(holdDoc.reference);
              if (!holdSnap.exists) return;
              final freshHold = StockHoldModel.fromMap(
                holdSnap.data()!,
                holdSnap.id,
              );
              // Re-clamp against what is genuinely still reserved: another
              // release may have taken part of it since the query ran.
              final release = releaseRemaining < freshHold.remainingQuantity
                  ? releaseRemaining
                  : freshHold.remainingQuantity;
              if (release <= 0) return;

              final productRef = _products.doc(freshHold.productId);
              final productSnap = await txn.get(productRef);
              if (!productSnap.exists) throw Exception('Product not found');
              final productData = productSnap.data()!;
              final heldLocationQuantities = _toIntMap(
                (productData['heldLocationQuantities']
                    as Map<dynamic, dynamic>?),
              );
              final currentHeld =
                  heldLocationQuantities[freshHold.location] ?? 0;
              final nextHeld = currentHeld - release;
              if (nextHeld <= 0) {
                heldLocationQuantities.remove(freshHold.location);
              } else {
                heldLocationQuantities[freshHold.location] = nextHeld;
              }
              final heldTotal = _sumMapValues(heldLocationQuantities);
              final now = DateTime.now();
              final releasedAfter = freshHold.releasedQuantity + release;
              final remainingAfter =
                  freshHold.quantity -
                  freshHold.consumedQuantity -
                  releasedAfter;
              txn.update(holdDoc.reference, {
                'releasedQuantity': releasedAfter,
                'status': remainingAfter <= 0
                    ? 'released'
                    : (freshHold.consumedQuantity > 0
                          ? 'partially_consumed'
                          : 'active'),
                'updatedAt': Timestamp.fromDate(now),
              });
              txn.update(productRef, {
                'heldQuantity': heldTotal,
                'heldLocationQuantities': heldLocationQuantities,
                'updatedAt': Timestamp.fromDate(now),
              });
              txn.set(
                _transactions.doc(),
                StockTransactionModel(
                  id: '',
                  productId: freshHold.productId,
                  productName: freshHold.productName,
                  type: TransactionType.holdRelease,
                  quantity: release,
                  location: freshHold.location,
                  reason: 'SO #${order.id.substring(0, 6)} qty reduced',
                  userId: userId,
                  userName: userName,
                  date: now,
                ).toMap(),
              );
              releaseRemaining -= release;
            });
          }
        }
      }
    }

    await _commitPlannedHolds(
      plannedHolds,
      userId: userId,
      userName: userName,
      sourceType: StockHoldSourceType.salesOrder,
      sourceId: order.id,
      challanNumber: 'SO-${order.id.substring(0, 6)}',
      reason: 'SO #${order.id.substring(0, 6)} confirmed',
    );
  }

  /// Writes every planned reservation in a single transaction: all products are
  /// read first, availability is re-validated against those transactional
  /// reads, and only then are the hold docs, product updates and ledger rows
  /// written. Either the whole order is reserved or none of it is.
  Future<void> _commitPlannedHolds(
    List<_PlannedHold> planned, {
    required String userId,
    required String userName,
    required StockHoldSourceType sourceType,
    required String sourceId,
    String challanNumber = '',
    String reason = '',
  }) async {
    if (planned.isEmpty) return;

    final productIds = planned.map((e) => e.productId).toSet();
    final now = DateTime.now();

    await _firestore.runTransaction((txn) async {
      // Reads first — Firestore requires it, and re-reading here is what makes
      // the availability check race-free.
      final refs = <String, DocumentReference<Map<String, dynamic>>>{};
      final data = <String, Map<String, dynamic>>{};
      for (final productId in productIds) {
        final ref = _products.doc(productId);
        final snap = await txn.get(ref);
        if (!snap.exists) {
          throw Exception('Product not found for sales order reservation.');
        }
        refs[productId] = ref;
        data[productId] = snap.data()!;
      }

      final locMaps = <String, Map<String, int>>{};
      final heldMaps = <String, Map<String, int>>{};
      for (final productId in productIds) {
        locMaps[productId] = _toIntMap(
          (data[productId]!['locationQuantities'] as Map<dynamic, dynamic>?),
        );
        heldMaps[productId] = _toIntMap(
          (data[productId]!['heldLocationQuantities']
              as Map<dynamic, dynamic>?),
        );
      }

      for (final hold in planned) {
        final locMap = locMaps[hold.productId]!;
        final heldMap = heldMaps[hold.productId]!;
        final unit = data[hold.productId]!['unit'] ?? 'pcs';
        final name = data[hold.productId]!['name'] ?? hold.productName;

        final onHand = locMap[hold.location] ?? 0;
        final held = heldMap[hold.location] ?? 0;
        if (onHand - held < hold.quantity) {
          throw Exception(
            'Not enough available stock to reserve for $name at '
            '${hold.location}. Available: ${onHand - held < 0 ? 0 : onHand - held} $unit',
          );
        }
        // Location-less manual holds are not tied to a location, so the total
        // reserved must also stay within the product-level available count.
        if (_sumMapValues(locMap) - _sumMapValues(heldMap) < hold.quantity) {
          throw Exception(
            'Not enough available stock to reserve for $name — some units are '
            'already on hold.',
          );
        }
        heldMap[hold.location] = held + hold.quantity;

        final holdRef = _stockHolds.doc();
        txn.set(
          holdRef,
          StockHoldModel(
            id: holdRef.id,
            productId: hold.productId,
            productName: hold.productName,
            location: hold.location,
            quantity: hold.quantity,
            status: StockHoldStatus.active,
            sourceType: sourceType,
            sourceId: sourceId,
            challanNumber: challanNumber,
            reason: reason,
            createdBy: userId,
            createdByName: userName,
            createdAt: now,
            updatedAt: now,
          ).toMap(),
        );
        txn.set(
          _transactions.doc(),
          StockTransactionModel(
            id: '',
            productId: hold.productId,
            productName: hold.productName,
            type: TransactionType.hold,
            quantity: hold.quantity,
            location: hold.location,
            reason: reason.isNotEmpty ? reason : 'Stock hold created',
            userId: userId,
            userName: userName,
            date: now,
          ).toMap(),
        );
      }

      for (final productId in productIds) {
        txn.update(refs[productId]!, {
          'heldQuantity': _sumMapValues(heldMaps[productId]!),
          'heldLocationQuantities': heldMaps[productId],
          'updatedAt': Timestamp.now(),
        });
      }
    });
  }

  /// Active (or partially-consumed) holds for a given source, optionally
  /// filtered to a single product. Used to despatch an order from the exact
  /// locations it reserved.
  Future<List<StockHoldModel>> getActiveHoldsForSource({
    required String sourceType,
    required String sourceId,
    String productId = '',
  }) async {
    if (sourceId.isEmpty) return [];
    Query<Map<String, dynamic>> query = _stockHolds
        .where('sourceType', isEqualTo: sourceType)
        .where('sourceId', isEqualTo: sourceId)
        .where('status', whereIn: ['active', 'partially_consumed']);
    if (productId.isNotEmpty) {
      query = query.where('productId', isEqualTo: productId);
    }
    final snap = await query.get();
    return snap.docs
        .map((doc) => StockHoldModel.fromMap(doc.data(), doc.id))
        .toList();
  }

  /// Releases every active/partially-consumed hold tied to a given source
  /// (e.g. a sales order). Used to clean up reservations when a reservation
  /// attempt fails or an order is rolled back, so no orphaned holds remain.
  Future<void> releaseHoldsForSource({
    required String sourceType,
    required String sourceId,
    required String userId,
    required String userName,
    String reason = '',
  }) async {
    if (sourceId.isEmpty) return;
    final snap = await _stockHolds
        .where('sourceType', isEqualTo: sourceType)
        .where('sourceId', isEqualTo: sourceId)
        .where('status', whereIn: ['active', 'partially_consumed'])
        .get();
    for (final doc in snap.docs) {
      await releaseStockHold(
        holdId: doc.id,
        userId: userId,
        userName: userName,
        reason: reason.isNotEmpty ? reason : 'Reservation rolled back',
      );
    }
  }

  /// Streams stock holds, newest first.
  ///
  /// [openOnly] restricts to holds that still reserve stock. The app's live
  /// view wants this: without it, consumed and released holds fill the window,
  /// and a workspace creating ~20 holds a day crosses 1000 within two months.
  /// A still-active hold created before that boundary then vanished from the
  /// Hold List and Stock Release screens — impossible to release or dispatch
  /// from the UI, while `heldQuantity` went on blocking the stock.
  Stream<List<StockHoldModel>> getStockHolds({
    String status = '',
    int limit = 500,
    bool openOnly = false,
  }) {
    Query<Map<String, dynamic>> query = _stockHolds.orderBy(
      'createdAt',
      descending: true,
    );
    if (status.isNotEmpty) {
      query = query.where('status', isEqualTo: status);
    } else if (openOnly) {
      query = query.where('status', whereIn: ['active', 'partially_consumed']);
    }
    return query
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => StockHoldModel.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  Future<void> recordDamage({
    required String productId,
    required String productName,
    required int quantity,
    required String location,
    required String userId,
    required String userName,
    required String reason,
    String? expectedBaseUnit,
    DateTime? documentDate,
  }) async {
    location = location.trim();
    await _firestore.runTransaction((txn) async {
      final docRef = _products.doc(productId);
      final snapshot = await txn.get(docRef);

      if (!snapshot.exists) throw Exception('Product not found');
      _assertUnitsUnchanged(
        snapshot.data(),
        expectedBaseUnit: expectedBaseUnit,
        documentDate: documentDate,
      );

      final data = snapshot.data()!;
      final locQty =
          ((data['locationQuantities'] as Map?)?[location] as num?)?.toInt() ??
          0;
      // Held units are reserved for an order; they must not be written off.
      _assertAvailableAtLocation(data, location, quantity);

      final stockTransaction = StockTransactionModel(
        id: '',
        productId: productId,
        productName: productName,
        type: TransactionType.damage,
        quantity: quantity,
        location: location,
        reason: reason,
        userId: userId,
        userName: userName,
        date: DateTime.now(),
        unitCostAtSale: _liveCostFromProductData(data),
      );

      final txnRef = _transactions.doc();
      txn.set(txnRef, stockTransaction.toMap());

      final auditRef = _auditLogs.doc();
      final auditLog = AuditLogModel(
        id: auditRef.id,
        action: 'damage',
        entityType: 'Product',
        entityId: productId,
        entityName: productName,
        userId: userId,
        userName: userName,
        changes: {
          'quantityChange': -quantity,
          'location': location,
          'reason': reason,
        },
        timestamp: DateTime.now(),
      );
      txn.set(auditRef, auditLog.toMap());

      final newLocQty = locQty - quantity;
      final locMap = Map<String, dynamic>.from(
        data['locationQuantities'] ?? {},
      );

      if (newLocQty <= 0) {
        locMap.remove(location);
      } else {
        locMap[location] = newLocQty;
      }

      final totalQty = locMap.values.fold<int>(
        0,
        (acc, v) => acc + ((v as num?)?.toInt() ?? 0),
      );

      final updates = <String, dynamic>{
        'quantity': totalQty,
        'locationQuantities': locMap,
        'updatedAt': Timestamp.now(),
      };

      txn.update(docRef, updates);
    });
  }

  Future<void> transferStock({
    required String productId,
    required String productName,
    required int quantity,
    required String fromLocation,
    required String toLocation,
    required String userId,
    required String userName,
    String reason = '',
    String? expectedBaseUnit,
    DateTime? documentDate,
  }) async {
    // A negative quantity would increase the source (`locQty - (-5)`) and drive
    // the destination negative, while writing a transfer row that says the
    // opposite happened. addStock has always had this guard.
    if (quantity <= 0) throw ArgumentError('quantity must be > 0');

    final from = fromLocation.trim();
    final to = toLocation.trim();

    if (from == to) {
      throw Exception('Source and destination locations must be different');
    }

    await _firestore.runTransaction((txn) async {
      final docRef = _products.doc(productId);
      final snapshot = await txn.get(docRef);

      if (!snapshot.exists) throw Exception('Product not found');
      _assertUnitsUnchanged(
        snapshot.data(),
        expectedBaseUnit: expectedBaseUnit,
        documentDate: documentDate,
      );

      final data = snapshot.data()!;
      final locQty =
          ((data['locationQuantities'] as Map?)?[from] as num?)?.toInt() ?? 0;
      // Reservations are location-bound, so stock on hold at [from] cannot be
      // moved out from under the order holding it.
      _assertAvailableAtLocation(data, from, quantity);

      final stockTransaction = StockTransactionModel(
        id: '',
        productId: productId,
        productName: productName,
        type: TransactionType.transfer,
        quantity: quantity,
        location: '$from → $to',
        reason: reason,
        userId: userId,
        userName: userName,
        date: DateTime.now(),
      );

      final txnRef = _transactions.doc();
      txn.set(txnRef, stockTransaction.toMap());

      final auditRef = _auditLogs.doc();
      final auditLog = AuditLogModel(
        id: auditRef.id,
        action: 'transfer',
        entityType: 'Product',
        entityId: productId,
        entityName: productName,
        userId: userId,
        userName: userName,
        changes: {
          'quantity': quantity,
          'fromLocation': from,
          'toLocation': to,
          'reason': reason,
        },
        timestamp: DateTime.now(),
      );
      txn.set(auditRef, auditLog.toMap());

      final newFromQty = locQty - quantity;
      final locMap = Map<String, dynamic>.from(
        data['locationQuantities'] ?? {},
      );

      if (newFromQty <= 0) {
        locMap.remove(from);
      } else {
        locMap[from] = newFromQty;
      }
      locMap[to] = (locMap[to] ?? 0) + quantity;

      final totalQty = locMap.values.fold<int>(
        0,
        (a, v) => a + ((v is int) ? v : (v as num).toInt()),
      );
      txn.update(docRef, {
        'locationQuantities': locMap,
        'quantity': totalQty,
        'updatedAt': Timestamp.now(),
      });
    });
  }

  /// Records a stock adjustment (physical count correction).
  /// Corrects the stock at [location].
  ///
  /// Pass [countedQuantity] for a physical count — the delta is then derived
  /// inside the transaction, against what the product actually holds at commit
  /// time. [adjustmentDelta] remains for callers that genuinely mean a relative
  /// change.
  ///
  /// A count is an *absolute* statement, and sending it as a delta computed on
  /// the client silently corrupted it: the adjustment screen worked from a
  /// ProductProvider model cached for up to two minutes, so counting 95 against
  /// a displayed 100 sent −5, and if a colleague's 20-unit stock-in landed
  /// first the product ended on 115 rather than the 95 that had just been
  /// physically counted — reported as "Adjusted by −5", as though it had worked.
  Future<void> recordAdjustment({
    required String productId,
    required String productName,
    int? adjustmentDelta,
    int? countedQuantity,
    required String location,
    required String userId,
    required String userName,
    String reason = '',
    String? expectedBaseUnit,
    DateTime? documentDate,
  }) async {
    assert(
      (adjustmentDelta == null) != (countedQuantity == null),
      'pass exactly one of adjustmentDelta or countedQuantity',
    );
    if (countedQuantity != null && countedQuantity < 0) {
      throw ArgumentError('counted quantity cannot be negative');
    }
    location = location.trim();

    await _firestore.runTransaction((txn) async {
      final docRef = _products.doc(productId);
      final snapshot = await txn.get(docRef);

      if (!snapshot.exists) throw Exception('Product not found');
      _assertUnitsUnchanged(
        snapshot.data(),
        expectedBaseUnit: expectedBaseUnit,
        documentDate: documentDate,
      );

      final data = snapshot.data()!;
      final locMap = Map<String, dynamic>.from(
        data['locationQuantities'] ?? {},
      );
      final currentLocQty = (locMap[location] as num?)?.toInt() ?? 0;
      // Derived here, not on the client, so a count lands on the number that
      // was counted whatever else moved in the meantime.
      final delta = countedQuantity != null
          ? countedQuantity - currentLocQty
          : adjustmentDelta!;
      if (delta == 0) return;
      final newLocQty = currentLocQty + delta;

      if (newLocQty < 0) {
        throw Exception(
          'Adjustment would result in negative stock ($newLocQty) at $location',
        );
      }

      // A downward correction must not cut into reserved units. Counting short
      // on stock that is on hold means the reservation is the thing that is
      // wrong, so make the user release it first rather than silently leaving
      // heldQuantity above the on-hand count.
      if (delta < 0) {
        _assertAvailableAtLocation(data, location, -delta);
      }

      if (newLocQty <= 0) {
        locMap.remove(location);
      } else {
        locMap[location] = newLocQty;
      }

      final totalQty = locMap.values.fold<int>(
        0,
        (a, v) => a + ((v is int) ? v : (v as num).toInt()),
      );

      final stockTransaction = StockTransactionModel(
        id: '',
        productId: productId,
        productName: productName,
        type: TransactionType.adjustment,
        quantity: delta.abs(),
        // Keep the sign: quantity is absolute, so without this the ledger
        // cannot tell an increase from a decrease.
        quantityDelta: delta,
        location: location,
        reason: reason,
        userId: userId,
        userName: userName,
        date: DateTime.now(),
      );

      final txnRef = _transactions.doc();
      txn.set(txnRef, stockTransaction.toMap());

      final auditRef = _auditLogs.doc();
      final auditLog = AuditLogModel(
        id: auditRef.id,
        action: 'adjustment',
        entityType: 'Product',
        entityId: productId,
        entityName: productName,
        userId: userId,
        userName: userName,
        changes: {
          'adjustmentDelta': delta,
          'location': location,
          'reason': reason,
        },
        timestamp: DateTime.now(),
      );
      txn.set(auditRef, auditLog.toMap());

      txn.update(docRef, {
        'locationQuantities': locMap,
        'quantity': totalQty,
        'updatedAt': Timestamp.now(),
      });
    });
  }

  Future<void> updateTransactionLocation(
    String transactionId,
    String newLocation,
  ) async {
    _ensureCompanyId();

    await _firestore.runTransaction((txn) async {
      final txDocRef = _transactions.doc(transactionId);
      final txDoc = await txn.get(txDocRef);
      if (!txDoc.exists) throw Exception('Transaction not found');

      final txData = txDoc.data()!;
      final oldLocation = txData['location'] as String? ?? 'Main';
      if (oldLocation == newLocation) return;

      final productId = txData['productId'] as String?;
      if (productId == null || productId.isEmpty) {
        txn.update(txDocRef, {'location': newLocation});
        return;
      }

      final typeStr = txData['type'] as String? ?? '';
      final qty = (txData['quantity'] as num?)?.toInt() ?? 0;

      final productRef = _products.doc(productId);
      final productSnap = await txn.get(productRef);

      if (productSnap.exists) {
        final productData = productSnap.data()!;
        final locationQuantities = _toIntMap(
          (productData['locationQuantities'] as Map<dynamic, dynamic>?),
        );

        final oldLocQty = locationQuantities[oldLocation] ?? 0;
        final newLocQty = locationQuantities[newLocation] ?? 0;

        // An adjustment's stored quantity is an absolute value, so its
        // direction cannot be recovered from the ledger row alone. Correcting
        // one by moving it would have to guess the sign, so refuse instead.
        // A conversion is not a movement anywhere, and a row from before one
        // is in a unit the product no longer counts in.
        if (typeStr == 'unit_conversion') {
          throw const UnitConversionException(
            'A unit conversion has no location to change.',
          );
        }
        _assertUnitsUnchanged(
          productData,
          documentDate: safeTimestamp(txData['date']),
        );
        if (typeStr == 'adjustment') {
          throw Exception('Cannot update location for an adjustment.');
        }

        // Signed effect this row originally had on its location. These must be
        // the serialized values from StockTransactionModel (`stock_out`, not
        // `out`) — a mismatch silently inverts the correction.
        final isDeduction = typeStr == 'stock_out' || typeStr == 'damage';
        final delta = isDeduction ? -qty : qty;

        // Undo the original effect at the old location...
        final revertedOld = oldLocQty - delta;
        if (revertedOld < 0) {
          throw Exception(
            'Cannot move this entry: $oldLocation does not hold enough stock '
            'to reverse it.',
          );
        }
        if (revertedOld == 0) {
          locationQuantities.remove(oldLocation);
        } else {
          locationQuantities[oldLocation] = revertedOld;
        }

        // ...and re-apply it at the new one.
        final appliedNew = newLocQty + delta;
        if (appliedNew < 0) {
          throw Exception(
            'Cannot move this entry: $newLocation does not hold enough stock '
            'to absorb it.',
          );
        }
        if (appliedNew == 0) {
          locationQuantities.remove(newLocation);
        } else {
          locationQuantities[newLocation] = appliedNew;
        }

        txn.update(productRef, {
          'locationQuantities': locationQuantities,
          'updatedAt': Timestamp.now(),
        });
      }

      txn.update(txDocRef, {'location': newLocation});
    });
  }

  /// One product's movements, newest first.
  ///
  /// [limit] exists because this had none: every other transaction query caps
  /// itself (the ledger at 2000, audit logs at 200, price history at 500), and
  /// a fast-moving product accumulates thousands of rows that were all streamed
  /// again on every snapshot the moment its detail screen was opened.
  Stream<List<StockTransactionModel>> getProductTransactions(
    String productId, {
    int limit = 500,
  }) {
    return _transactions
        .where('productId', isEqualTo: productId)
        .orderBy('date', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => StockTransactionModel.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  Stream<List<StockTransactionModel>> getAllTransactions({int limit = 2000}) {
    return _transactions
        .orderBy('date', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => StockTransactionModel.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  Future<List<StockTransactionModel>> getAllTransactionsOnce({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    Query query = _transactions.orderBy('date', descending: true);

    if (startDate != null) {
      query = query.where(
        'date',
        isGreaterThanOrEqualTo: Timestamp.fromDate(startDate),
      );
    }
    if (endDate != null) {
      query = query.where(
        'date',
        isLessThanOrEqualTo: Timestamp.fromDate(
          endDate.add(const Duration(days: 1)),
        ),
      );
    }

    final snapshot = await query.get();
    return snapshot.docs
        .map(
          (doc) => StockTransactionModel.fromMap(
            doc.data() as Map<String, dynamic>,
            doc.id,
          ),
        )
        .toList();
  }

  Stream<List<StockTransactionModel>> getTransactionsByType(
    TransactionType type,
  ) {
    String typeStr;
    switch (type) {
      case TransactionType.stockIn:
        typeStr = 'stock_in';
        break;
      case TransactionType.stockOut:
        typeStr = 'stock_out';
        break;
      case TransactionType.damage:
        typeStr = 'damage';
        break;
      case TransactionType.transfer:
        typeStr = 'transfer';
        break;
      case TransactionType.adjustment:
        typeStr = 'adjustment';
        break;
      case TransactionType.hold:
        typeStr = 'hold';
        break;
      case TransactionType.holdRelease:
        typeStr = 'hold_release';
        break;
      case TransactionType.unitConversion:
        typeStr = 'unit_conversion';
        break;
    }

    return _transactions
        .where('type', isEqualTo: typeStr)
        .orderBy('date', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => StockTransactionModel.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  // ==================== DASHBOARD STATS ====================

  Future<int> getTotalProductCount() async {
    final snapshot = await _products.count().get();
    return snapshot.count ?? 0;
  }

  Future<List<ProductModel>> getAllProductsOnce() async {
    final snapshot = await _products.orderBy('name').get();
    return snapshot.docs
        .map((doc) => ProductModel.fromMap(doc.data(), doc.id))
        .toList();
  }

  // ==================== VENDORS ====================

  Stream<List<VendorModel>> getVendors() {
    return _vendors
        .orderBy('name')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => VendorModel.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  Future<List<VendorModel>> getVendorsOnce() async {
    final snapshot = await _vendors.orderBy('name').get();
    return snapshot.docs
        .map((doc) => VendorModel.fromMap(doc.data(), doc.id))
        .toList();
  }

  Future<VendorModel?> getVendorById(String vendorId) async {
    final doc = await _vendors.doc(vendorId).get();
    if (doc.exists) {
      return VendorModel.fromMap(doc.data()!, doc.id);
    }
    return null;
  }

  Future<String> addVendor(VendorModel vendor) async {
    _validateRequiredPhoneOrThrow(vendor.phone, entity: 'Vendor');
    final docRef = await _vendors.add(vendor.toMap());
    return docRef.id;
  }

  /// Bulk migration from Vyapar / Tally / Khatabook party lists.
  Future<String> importVendor(VendorModel vendor) async {
    _validateOptionalPhoneOrThrow(vendor.phone, entity: 'Vendor');
    final docRef = await _vendors.add(vendor.toMap());
    return docRef.id;
  }

  Future<void> updateVendor(VendorModel vendor) async {
    _validateRequiredPhoneOrThrow(vendor.phone, entity: 'Vendor');
    await _vendors.doc(vendor.id).update(vendor.toMap());
  }

  /// Refuses to delete a vendor that is still referenced. Stock transactions
  /// and purchase orders are financial history — deleting the vendor must not
  /// erase them, so the caller is told to reassign first instead.
  Future<void> deleteVendor(String vendorId) async {
    final referencingTxn = await _transactions
        .where('vendorId', isEqualTo: vendorId)
        .limit(1)
        .get();
    if (referencingTxn.docs.isNotEmpty) {
      throw Exception(
        'Cannot delete this vendor. It is referenced by existing stock '
        'transactions.',
      );
    }

    final referencingPo = await _purchaseOrders
        .where('vendorId', isEqualTo: vendorId)
        .limit(1)
        .get();
    if (referencingPo.docs.isNotEmpty) {
      throw Exception(
        'Cannot delete this vendor. It is referenced by existing purchase '
        'orders.',
      );
    }

    await _vendors.doc(vendorId).delete();
  }

  Stream<List<StockTransactionModel>> getVendorTransactions(String vendorId) {
    return _transactions
        .where('vendorId', isEqualTo: vendorId)
        .orderBy('date', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => StockTransactionModel.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  Future<void> bulkAssignVendor({
    required List<String> productIds,
    required String vendorId,
    required String vendorName,
  }) async {
    var batch = _firestore.batch();
    int count = 0;
    for (final pid in productIds) {
      batch.update(_products.doc(pid), {
        'preferredVendorId': vendorId,
        'preferredVendorName': vendorName,
        'updatedAt': Timestamp.now(),
      });
      count++;
      if (count % kFirestoreBatchLimit == 0) {
        await batch.commit();
        batch = _firestore.batch();
      }
    }
    if (count % kFirestoreBatchLimit != 0) {
      await batch.commit();
    }
  }

  /// Propagate a vendor name change across products, transactions,
  /// purchase orders, and returns.
  Future<void> propagateVendorRename({
    required String vendorId,
    required String newName,
  }) async {
    _ensureCompanyId();

    // 1. Products – preferredVendorName
    var snap = await _products
        .where('preferredVendorId', isEqualTo: vendorId)
        .limit(kFirestoreBatchLimit)
        .get();
    while (snap.docs.isNotEmpty) {
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.update(doc.reference, {'preferredVendorName': newName});
      }
      await batch.commit();
      if (snap.docs.length < kFirestoreBatchLimit) break;
      snap = await _products
          .where('preferredVendorId', isEqualTo: vendorId)
          .limit(kFirestoreBatchLimit)
          .startAfterDocument(snap.docs.last)
          .get();
    }

    // 2. Products – lastVendorName
    snap = await _products
        .where('lastVendorId', isEqualTo: vendorId)
        .limit(kFirestoreBatchLimit)
        .get();
    while (snap.docs.isNotEmpty) {
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.update(doc.reference, {'lastVendorName': newName});
      }
      await batch.commit();
      if (snap.docs.length < kFirestoreBatchLimit) break;
      snap = await _products
          .where('lastVendorId', isEqualTo: vendorId)
          .limit(kFirestoreBatchLimit)
          .startAfterDocument(snap.docs.last)
          .get();
    }

    // 3. Transactions – vendorName
    snap = await _transactions
        .where('vendorId', isEqualTo: vendorId)
        .limit(kFirestoreBatchLimit)
        .get();
    while (snap.docs.isNotEmpty) {
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.update(doc.reference, {'vendorName': newName});
      }
      await batch.commit();
      if (snap.docs.length < kFirestoreBatchLimit) break;
      snap = await _transactions
          .where('vendorId', isEqualTo: vendorId)
          .limit(kFirestoreBatchLimit)
          .startAfterDocument(snap.docs.last)
          .get();
    }

    // 4. Purchase orders – vendorName
    snap = await _purchaseOrders
        .where('vendorId', isEqualTo: vendorId)
        .limit(kFirestoreBatchLimit)
        .get();
    while (snap.docs.isNotEmpty) {
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.update(doc.reference, {'vendorName': newName});
      }
      await batch.commit();
      if (snap.docs.length < kFirestoreBatchLimit) break;
      snap = await _purchaseOrders
          .where('vendorId', isEqualTo: vendorId)
          .limit(kFirestoreBatchLimit)
          .startAfterDocument(snap.docs.last)
          .get();
    }

    // 5. Returns – vendorName (vendor returns)
    snap = await _returns
        .where('vendorId', isEqualTo: vendorId)
        .limit(kFirestoreBatchLimit)
        .get();
    while (snap.docs.isNotEmpty) {
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.update(doc.reference, {'vendorName': newName});
      }
      await batch.commit();
      if (snap.docs.length < kFirestoreBatchLimit) break;
      snap = await _returns
          .where('vendorId', isEqualTo: vendorId)
          .limit(kFirestoreBatchLimit)
          .startAfterDocument(snap.docs.last)
          .get();
    }
  }

  // ==================== PURCHASE ORDERS ====================

  CollectionReference<Map<String, dynamic>> get _purchaseOrders {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('purchaseOrders');
  }

  Stream<List<PurchaseOrderModel>> getPurchaseOrders() {
    return _purchaseOrders
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => PurchaseOrderModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addPurchaseOrder(PurchaseOrderModel po) async {
    await _enforcePlanLimit(PlanLimitKeys.purchaseOrders, 'purchaseOrders');
    final next = await _nextUsageCount(
      PlanLimitKeys.purchaseOrders,
      'purchaseOrders',
    );
    final ref = _purchaseOrders.doc();
    final batch = _firestore.batch();
    batch.set(ref, po.toMap());
    _writeUsageOnBatch(batch, PlanLimitKeys.purchaseOrders, next);
    await batch.commit();
    return ref.id;
  }

  Future<void> updatePurchaseOrder(PurchaseOrderModel po) async {
    await _purchaseOrders.doc(po.id).update(po.toMap());
  }

  Future<void> deletePurchaseOrder(String id) async {
    await _purchaseOrders.doc(id).delete();
    await _syncUsageCount(
      PlanLimitKeys.purchaseOrders,
      'purchaseOrders',
      delta: -1,
    );
  }

  Future<void> setPurchaseOrderInvoiceId(
    String orderId,
    String invoiceId,
  ) async {
    await _purchaseOrders.doc(orderId).update({
      'invoiceId': invoiceId,
      'updatedAt': Timestamp.now(),
    });
  }

  /// Receives stock against a purchase order.
  ///
  /// [receivedByItemIndex] gives the quantity accepted for each line, keyed by
  /// its index in `po.items`; omit it to receive every outstanding unit. This
  /// is what makes a partial goods receipt possible — the previous version
  /// forced receivedQuantity = quantity on every line and stamped the order
  /// 'received', so POStatus.partial was unreachable from the receive action.
  Future<void> receivePurchaseOrder({
    required PurchaseOrderModel po,
    required String userId,
    required String userName,
    required String location,
    Map<int, int>? receivedByItemIndex,
  }) async {
    final bucket = _normalizeLocation(location);

    // One transaction for the whole receipt.
    //
    // This used to pre-read the products, compute new absolute quantities in
    // Dart, and write them in a WriteBatch. A batch is atomic but does *no*
    // conflict detection, so two concurrent receipts of 10 and 5 against a
    // product holding 100 both read 100 and wrote 110 and 105 — the result was
    // one or the other, never 115. Worse, the whole locationQuantities map was
    // overwritten from the stale read, so any sale that landed in the window
    // was erased while its stock_out ledger row survived, leaving the ledger
    // and the on-hand count permanently disagreeing.
    //
    // It also chunk-committed mid-loop and only advanced receivedQuantity in
    // the final chunk, so a failure partway left stock added with the order
    // unadvanced — and re-receiving added it all over again.
    //
    // Every other stock path uses runTransaction; this one now does too, which
    // makes it atomic *and* idempotent: quantities are re-derived from the
    // order as it exists inside the transaction, so a retry after a partial
    // failure cannot double-apply.
    final poRef = _purchaseOrders.doc(po.id);
    // Which products the transaction actually took stock for, so the cost-price
    // refresh below works from what was received rather than re-deriving it
    // from the caller's possibly-stale copy of the order.
    final receivedProductIds = <String>{};

    // Firestore caps a transaction at 500 writes. Each received line costs two
    // (ledger row + product), plus one for the order.
    final lineCount = po.items.where((i) => i.quantity > 0).length;
    if (lineCount * 2 + 1 > kFirestoreBatchLimit) {
      throw Exception(
        'This order has too many lines to receive in one operation. '
        'Receive it in smaller batches.',
      );
    }

    await _firestore.runTransaction((txn) async {
      // Read the order *inside* the transaction: the caller's copy may be stale,
      // and receivedQuantity is what makes a retry safe.
      final poSnap = await txn.get(poRef);
      if (!poSnap.exists) throw Exception('Purchase order not found');
      final poData = poSnap.data()!;
      final status = poData['status'] as String? ?? '';
      if (status == 'cancelled') {
        throw Exception('This purchase order has been cancelled.');
      }
      final freshItems = ((poData['items'] as List<dynamic>?) ?? [])
          .whereType<Map<String, dynamic>>()
          .map(POItem.fromMap)
          .toList();
      if (freshItems.isEmpty) {
        throw Exception('This purchase order has no lines to receive.');
      }

      /// Units to accept for [index], clamped to what is still outstanding
      /// according to the order as it stands right now.
      int acceptedFor(int index, POItem item) {
        final outstanding = item.quantity - item.receivedQuantity;
        if (outstanding <= 0) return 0;
        final requested = receivedByItemIndex == null
            ? outstanding
            : (receivedByItemIndex[index] ?? 0);
        if (requested <= 0) return 0;
        return requested > outstanding ? outstanding : requested;
      }

      final receivedByProduct = <String, int>{};
      for (var i = 0; i < freshItems.length; i++) {
        final qty = acceptedFor(i, freshItems[i]);
        if (qty <= 0) continue;
        receivedByProduct[freshItems[i].productId] =
            (receivedByProduct[freshItems[i].productId] ?? 0) + qty;
      }
      if (receivedByProduct.isEmpty) {
        throw Exception('Enter a quantity to receive.');
      }
      // Reset first: runTransaction may retry the closure on contention, and a
      // set that accumulated across attempts would be wrong.
      receivedProductIds
        ..clear()
        ..addAll(receivedByProduct.keys);

      // All reads must precede all writes in a Firestore transaction.
      final productIds = receivedByProduct.keys.toList();
      final productRefs = {for (final id in productIds) id: _products.doc(id)};
      final productSnaps = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final id in productIds) {
        productSnaps[id] = await txn.get(productRefs[id]!);
      }

      final now = DateTime.now();

      // --- writes ---
      for (final id in productIds) {
        final snap = productSnaps[id]!;
        if (!snap.exists) {
          throw Exception('Product not found while receiving this order.');
        }
        // The whole map is read and rewritten rather than using a
        // 'locationQuantities.$location' shorthand: that is a Firestore *field
        // path*, so a location containing a dot ("Rack 1.2") wrote a nested map
        // that read back as 0 and silently lost the received stock.
        final locMap = _toIntMap(
          snap.data()?['locationQuantities'] as Map<dynamic, dynamic>?,
        );
        locMap[bucket] = (locMap[bucket] ?? 0) + receivedByProduct[id]!;
        txn.update(productRefs[id]!, {
          'quantity': _sumMapValues(locMap),
          'locationQuantities': locMap,
          'updatedAt': Timestamp.fromDate(now),
        });
      }

      final updatedLines = <POItem>[];
      for (var i = 0; i < freshItems.length; i++) {
        final item = freshItems[i];
        final qty = acceptedFor(i, item);
        if (qty <= 0) {
          updatedLines.add(item);
          continue;
        }
        final ledger = StockTransactionModel(
          id: '',
          productId: item.productId,
          productName: item.productName,
          type: TransactionType.stockIn,
          quantity: qty,
          location: bucket,
          reason: 'PO #${po.id.substring(0, 6)}',
          userId: userId,
          userName: userName,
          date: now,
        );
        txn.set(_transactions.doc(), ledger.toMap());
        updatedLines.add(
          item.copyWith(
            receivedQuantity: item.receivedQuantity + qty,
            // Remembered so cancelling this order takes the stock back out of
            // where it actually went, not out of the first configured location.
            receivedLocation: bucket,
          ),
        );
      }

      final fullyReceived = updatedLines.every(
        (l) => l.quantity <= 0 || l.receivedQuantity >= l.quantity,
      );
      txn.update(poRef, {
        'status': fullyReceived ? 'received' : 'partial',
        'items': updatedLines.map((l) => l.toMap()).toList(),
        if (fullyReceived) 'receivedDate': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });
    });

    // Update product costPrice if PO unit price differs. Reads first, all in
    // parallel, then the writes in parallel — this used to be read-write,
    // read-write, serially down the whole order.
    final costItems = [
      for (final item in po.items)
        if (item.unitPrice > 0 && receivedProductIds.contains(item.productId))
          item,
    ];
    final costDocs = await Future.wait(
      costItems.map((item) => _products.doc(item.productId).get()),
    );
    final costWrites = <Future<void>>[];
    for (var i = 0; i < costItems.length; i++) {
      final item = costItems[i];
      final productDoc = costDocs[i];
      if (!productDoc.exists) continue;
      final data = productDoc.data()!;
      final currentCost = (data['costPrice'] as num?)?.toDouble() ?? 0.0;
      if ((currentCost - item.unitPrice).abs() > 0.001) {
        costWrites.add(
          _products.doc(item.productId).update({
            'costPrice': item.unitPrice,
            'updatedAt': Timestamp.now(),
          }),
        );
        costWrites.add(
          addPriceHistory(
            PriceHistoryModel(
              id: '',
              productId: item.productId,
              productName: item.productName,
              field: 'costPrice',
              oldValue: currentCost,
              newValue: item.unitPrice,
              changedBy: userId,
              changedByName: userName,
              timestamp: DateTime.now(),
            ),
          ),
        );
      }
    }
    await Future.wait(costWrites);
  }

  // ==================== SALES ORDERS ====================

  CollectionReference<Map<String, dynamic>> get _salesOrders {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('salesOrders');
  }

  Stream<List<SalesOrderModel>> getSalesOrders() {
    return _salesOrders
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => SalesOrderModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addSalesOrder(SalesOrderModel so) async {
    await _enforcePlanLimit(PlanLimitKeys.salesOrders, 'salesOrders');
    final snapshotted = await _salesOrderForWrite(so, isCreate: true);
    final next = await _nextUsageCount(
      PlanLimitKeys.salesOrders,
      'salesOrders',
    );
    final ref = _salesOrders.doc();
    final batch = _firestore.batch();
    batch.set(ref, snapshotted.toMap());
    _writeUsageOnBatch(batch, PlanLimitKeys.salesOrders, next);
    await batch.commit();
    return ref.id;
  }

  Future<void> updateSalesOrder(SalesOrderModel so) async {
    final preserved = await _salesOrderForWrite(so, isCreate: false);
    await _salesOrders.doc(so.id).update(preserved.toMap());
  }

  Future<void> deleteSalesOrder(String id) async {
    await _salesOrders.doc(id).delete();
    await _syncUsageCount(PlanLimitKeys.salesOrders, 'salesOrders', delta: -1);
  }

  Future<void> setSalesOrderInvoiceId(String orderId, String invoiceId) async {
    await _salesOrders.doc(orderId).update({
      'invoiceId': invoiceId,
      'updatedAt': Timestamp.now(),
    });
  }

  // ==================== RETURNS ====================

  CollectionReference<Map<String, dynamic>> get _returns {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('returns');
  }

  Stream<List<ReturnModel>> getReturns() {
    return _returns
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (s) =>
              s.docs.map((d) => ReturnModel.fromMap(d.data(), d.id)).toList(),
        );
  }

  Future<String> addReturn(ReturnModel r) async {
    final ref = await _returns.add(r.toMap());
    return ref.id;
  }

  Future<void> updateReturn(ReturnModel r) async {
    await _returns.doc(r.id).update(r.toMap());
  }

  /// Reads a return straight from the server so callers can re-check its
  /// status before moving stock. The cached list can be stale, which is how a
  /// return could be processed twice from two devices.
  Future<ReturnModel?> getReturnById(String id) async {
    if (id.isEmpty) return null;
    final doc = await _returns.doc(id).get();
    if (!doc.exists) return null;
    return ReturnModel.fromMap(doc.data()!, doc.id);
  }

  // ==================== CUSTOMERS ====================

  CollectionReference<Map<String, dynamic>> get _customers {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('customers');
  }

  Stream<List<CustomerModel>> getCustomers() {
    return _customers
        .orderBy('name')
        .snapshots()
        .map(
          (s) =>
              s.docs.map((d) => CustomerModel.fromMap(d.data(), d.id)).toList(),
        );
  }

  Future<List<CustomerModel>> getCustomersOnce() async {
    final s = await _customers.orderBy('name').get();
    return s.docs.map((d) => CustomerModel.fromMap(d.data(), d.id)).toList();
  }

  Future<String> addCustomer(CustomerModel c) async {
    _validateRequiredPhoneOrThrow(c.phone, entity: 'Customer');
    final ref = await _customers.add(c.toMap());
    return ref.id;
  }

  /// Bulk migration from Vyapar / Tally / Khatabook party lists.
  Future<String> importCustomer(CustomerModel c) async {
    _validateOptionalPhoneOrThrow(c.phone, entity: 'Customer');
    final ref = await _customers.add(c.toMap());
    return ref.id;
  }

  Future<void> updateCustomer(CustomerModel c) async {
    _validateRequiredPhoneOrThrow(c.phone, entity: 'Customer');
    await _customers.doc(c.id).update(c.toMap());
  }

  Future<void> deleteCustomer(String id) async {
    await _customers.doc(id).delete();
  }

  // ==================== BATCHES ====================

  CollectionReference<Map<String, dynamic>> get _batches {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('batches');
  }

  Stream<List<BatchModel>> getBatches() {
    return _batches
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (s) => s.docs.map((d) => BatchModel.fromMap(d.data(), d.id)).toList(),
        );
  }

  Future<String> addBatch(BatchModel b) async {
    final ref = await _batches.add(b.toMap());
    return ref.id;
  }

  Future<void> updateBatch(BatchModel b) async {
    await _batches.doc(b.id).update(b.toMap());
  }

  Future<void> deleteBatch(String id) async {
    await _batches.doc(id).delete();
  }

  // ==================== STOCK TAKES ====================

  CollectionReference<Map<String, dynamic>> get _stockTakes {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('stockTakes');
  }

  Stream<List<StockTakeModel>> getStockTakes() {
    return _stockTakes
        .orderBy('startedAt', descending: true)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => StockTakeModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addStockTake(StockTakeModel st) async {
    final ref = await _stockTakes.add(st.toMap());
    return ref.id;
  }

  Future<void> updateStockTake(StockTakeModel st) async {
    await _stockTakes.doc(st.id).update(st.toMap());
  }

  // ==================== AUDIT LOGS ====================

  CollectionReference<Map<String, dynamic>> get _auditLogs {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('auditLogs');
  }

  Stream<List<AuditLogModel>> getAuditLogs({int limit = 200}) {
    return _auditLogs
        .orderBy('timestamp', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (s) =>
              s.docs.map((d) => AuditLogModel.fromMap(d.data(), d.id)).toList(),
        );
  }

  Future<void> addAuditLog(AuditLogModel log) async {
    await _auditLogs.add(log.toMap());
  }

  // ==================== NOTIFICATIONS ====================

  CollectionReference<Map<String, dynamic>> get _notifications {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('notifications');
  }

  Stream<List<AppNotificationModel>> getNotifications({int limit = 100}) {
    return _notifications
        .orderBy('timestamp', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => AppNotificationModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<void> addNotification(AppNotificationModel n) async {
    await _notifications.add(n.toMap());
  }

  /// Writes [candidates] using their own ids as document ids, skipping any that
  /// already exist.
  ///
  /// The id is the dedupe key, so a re-scan of an unchanged workspace writes
  /// nothing. The existence check matters beyond saving writes: overwriting a
  /// row the user has already read would silently mark it unread again.
  ///
  /// Returns the candidates that were actually created.
  Future<List<NotificationCandidate>> createAlertsIfAbsent(
    List<NotificationCandidate> candidates,
  ) async {
    if (candidates.isEmpty) return const [];

    final existing = await Future.wait(
      candidates.map((c) => _notifications.doc(c.id).get()),
    );

    final fresh = <NotificationCandidate>[];
    var batch = _firestore.batch();
    var opCount = 0;
    for (var i = 0; i < candidates.length; i++) {
      if (existing[i].exists) continue;
      final c = candidates[i];
      batch.set(_notifications.doc(c.id), {
        'type': c.type,
        'title': c.title,
        'message': c.message,
        'isRead': false,
        'entityType': c.entityType,
        'entityId': c.entityId,
        'severity': c.severity.name,
        'timestamp': FieldValue.serverTimestamp(),
      });
      fresh.add(c);
      opCount++;
      if (opCount >= kFirestoreBatchLimit) {
        await batch.commit();
        batch = _firestore.batch();
        opCount = 0;
      }
    }
    if (opCount > 0) await batch.commit();
    return fresh;
  }

  /// Deletes read notifications older than [olderThan].
  ///
  /// Best effort: rules restrict deletes to admins, so this is a no-op for
  /// everyone else and the caller should not treat a failure as fatal.
  Future<int> pruneNotifications({
    Duration olderThan = const Duration(days: 30),
  }) async {
    final cutoff = Timestamp.fromDate(DateTime.now().subtract(olderThan));
    final snap = await _notifications
        .where('timestamp', isLessThan: cutoff)
        .limit(kFirestoreBatchLimit)
        .get();
    // Keep anything still unread — an old alert nobody has looked at is
    // exactly the one worth keeping.
    final stale = snap.docs.where((d) => d.data()['isRead'] == true).toList();
    if (stale.isEmpty) return 0;
    final batch = _firestore.batch();
    for (final d in stale) {
      batch.delete(d.reference);
    }
    await batch.commit();
    return stale.length;
  }

  Future<void> markNotificationRead(String id) async {
    await _notifications.doc(id).update({'isRead': true});
  }

  Future<void> markAllNotificationsRead() async {
    final snap = await _notifications.where('isRead', isEqualTo: false).get();
    // Firestore rejects a batch over 500 ops, so chunk like the other bulk
    // writers rather than failing outright on a busy workspace.
    var b = _firestore.batch();
    var opCount = 0;
    for (final d in snap.docs) {
      b.update(d.reference, {'isRead': true});
      opCount++;
      if (opCount >= kFirestoreBatchLimit) {
        await b.commit();
        b = _firestore.batch();
        opCount = 0;
      }
    }
    if (opCount > 0) await b.commit();
  }

  Future<void> deleteNotification(String id) async {
    await _notifications.doc(id).delete();
  }

  // ==================== PRICE HISTORY ====================

  CollectionReference<Map<String, dynamic>> get _priceHistory {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('priceHistory');
  }

  Stream<List<PriceHistoryModel>> getPriceHistory({String? productId}) {
    Query<Map<String, dynamic>> q = _priceHistory.orderBy(
      'timestamp',
      descending: true,
    );
    if (productId != null) q = q.where('productId', isEqualTo: productId);
    return q
        .limit(500)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => PriceHistoryModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<void> addPriceHistory(PriceHistoryModel p) async {
    await _priceHistory.add(p.toMap());
  }

  // ==================== WAREHOUSE ZONES ====================

  CollectionReference<Map<String, dynamic>> get _warehouseZones {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('warehouseZones');
  }

  Stream<List<WarehouseZoneModel>> getWarehouseZones() {
    return _warehouseZones
        .orderBy('locationName')
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => WarehouseZoneModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addWarehouseZone(WarehouseZoneModel z) async {
    final ref = await _warehouseZones.add(z.toMap());
    return ref.id;
  }

  Future<void> updateWarehouseZone(WarehouseZoneModel z) async {
    await _warehouseZones.doc(z.id).update(z.toMap());
  }

  Future<void> deleteWarehouseZone(String id) async {
    await _warehouseZones.doc(id).delete();
  }

  // ==================== INVOICES ====================

  CollectionReference<Map<String, dynamic>> get _invoices {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('invoices');
  }

  DocumentReference get _companyDoc {
    _ensureCompanyId();
    return _firestore.collection('companies').doc(_companyId);
  }

  Stream<List<InvoiceModel>> getInvoices() {
    return _invoices
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (s) =>
              s.docs.map((d) => InvoiceModel.fromMap(d.data(), d.id)).toList(),
        );
  }

  Future<String> addInvoice(InvoiceModel invoice) async {
    await _enforcePlanLimit(PlanLimitKeys.invoices, 'invoices');
    final snapshotted = await _invoiceForWrite(invoice, isCreate: true);
    final next = await _nextUsageCount(PlanLimitKeys.invoices, 'invoices');
    final ref = _invoices.doc();
    final id = ref.id;

    await _firestore.runTransaction((txn) async {
      txn.set(ref, snapshotted.toMap());
      _writeUsageOnTxn(txn, PlanLimitKeys.invoices, next);

      if (invoice.linkedSalesOrderId.isNotEmpty) {
        txn.update(_salesOrders.doc(invoice.linkedSalesOrderId), {
          'invoiceId': id,
        });
      }
      if (invoice.linkedPurchaseOrderId.isNotEmpty) {
        txn.update(_purchaseOrders.doc(invoice.linkedPurchaseOrderId), {
          'invoiceId': id,
        });
      }
    });

    return id;
  }

  Future<void> setInvoiceStockDeducted(String invoiceId, bool value) async {
    await _invoices.doc(invoiceId).update({
      'stockDeducted': value,
      'updatedAt': Timestamp.now(),
    });
  }

  Future<SalesOrderModel?> getSalesOrderById(String id) async {
    final doc = await _salesOrders.doc(id).get();
    if (!doc.exists) return null;
    return SalesOrderModel.fromMap(doc.data()!, doc.id);
  }

  Future<PurchaseOrderModel?> getPurchaseOrderById(String id) async {
    final doc = await _purchaseOrders.doc(id).get();
    if (!doc.exists) return null;
    return PurchaseOrderModel.fromMap(doc.data()!, doc.id);
  }

  Future<InvoiceModel?> getInvoiceById(String id) async {
    if (id.isEmpty) return null;
    final doc = await _invoices.doc(id).get();
    if (!doc.exists) return null;
    return InvoiceModel.fromMap(doc.data()!, doc.id);
  }

  Future<void> clearSalesOrderInvoiceId(String orderId) async {
    await _salesOrders.doc(orderId).update({
      'invoiceId': '',
      'updatedAt': Timestamp.now(),
    });
  }

  /// Atomically creates a sales order and sets [linkedSalesOrderId] on the invoice.
  Future<String> createSalesOrderLinkedToInvoice({
    required String invoiceId,
    required SalesOrderModel orderWithoutDocId,
  }) async {
    _ensureCompanyId();
    final batch = _firestore.batch();
    final soRef = _salesOrders.doc();
    final now = DateTime.now();
    var so = orderWithoutDocId.copyWith(
      id: soRef.id,
      invoiceId: invoiceId,
      updatedAt: now,
    );
    final invoice = await getInvoiceById(invoiceId);
    if (invoice != null) {
      so = so.copyWith(
        items: CostAtSale.carryInvoiceCostsOntoSO(
          orderItems: so.items,
          invoiceItems: invoice.items,
        ),
      );
    }
    so = await withSalesOrderCostsSnapshotted(so);
    batch.set(soRef, so.toMap());
    batch.update(_invoices.doc(invoiceId), {
      'linkedSalesOrderId': soRef.id,
      'updatedAt': Timestamp.fromDate(now),
    });
    await batch.commit();
    return soRef.id;
  }

  Future<void> clearPurchaseOrderInvoiceId(String orderId) async {
    await _purchaseOrders.doc(orderId).update({
      'invoiceId': '',
      'updatedAt': Timestamp.now(),
    });
  }

  /// Atomically creates a purchase order and sets [linkedPurchaseOrderId] on the bill.
  Future<String> createPurchaseOrderLinkedToInvoice({
    required String invoiceId,
    required PurchaseOrderModel orderWithoutDocId,
  }) async {
    _ensureCompanyId();
    await _enforcePlanLimit(PlanLimitKeys.purchaseOrders, 'purchaseOrders');
    final next = await _nextUsageCount(
      PlanLimitKeys.purchaseOrders,
      'purchaseOrders',
    );
    final batch = _firestore.batch();
    final poRef = _purchaseOrders.doc();
    final now = DateTime.now();
    final po = orderWithoutDocId.copyWith(
      id: poRef.id,
      invoiceId: invoiceId,
      updatedAt: now,
    );
    batch.set(poRef, po.toMap());
    batch.update(_invoices.doc(invoiceId), {
      'linkedPurchaseOrderId': poRef.id,
      'updatedAt': Timestamp.fromDate(now),
    });
    _writeUsageOnBatch(batch, PlanLimitKeys.purchaseOrders, next);
    await batch.commit();
    return poRef.id;
  }

  Future<void> updateInvoice(InvoiceModel invoice) async {
    final preserved = await _invoiceForWrite(invoice, isCreate: false);
    await _invoices.doc(invoice.id).update(preserved.toMap());
  }

  /// Flags an invoice overdue without touching anything else.
  ///
  /// Deliberately not [updateInvoice]: that writes the whole document from a
  /// caller-held model. The overdue sweep runs on every invoices snapshot, so a
  /// whole-document write there raced [recordPaymentOnInvoice] and restored the
  /// pre-payment `payments` array and `amountPaid` — losing a payment that had
  /// already been taken.
  ///
  /// Re-checked inside a transaction because the sweep's snapshot may be stale:
  /// the invoice may have been paid, cancelled or credited since.
  Future<void> markInvoiceOverdue(String invoiceId) async {
    await _firestore.runTransaction((txn) async {
      final ref = _invoices.doc(invoiceId);
      final snap = await txn.get(ref);
      if (!snap.exists) return;
      final data = snap.data()!;
      final status = data['status'] as String? ?? 'sent';
      if (status != 'sent' && status != 'partiallyPaid') return;

      final grandTotal = (data['grandTotal'] as num?)?.toDouble() ?? 0.0;
      final paid = (data['amountPaid'] as num?)?.toDouble() ?? 0.0;
      final credited = (data['creditedAmount'] as num?)?.toDouble() ?? 0.0;
      if (grandTotal - paid - credited <= 0.01) return;

      final dueDate = (data['dueDate'] as Timestamp?)?.toDate();
      if (dueDate == null || !DateTime.now().isAfter(dueDate)) return;

      txn.update(ref, {'status': 'overdue', 'updatedAt': Timestamp.now()});
    });
  }

  Future<void> deleteInvoice(String id) async {
    await _invoices.doc(id).delete();
    await _syncUsageCount(PlanLimitKeys.invoices, 'invoices', delta: -1);
  }

  DocumentReference<Map<String, dynamic>> get _billingSequencesDoc {
    _ensureCompanyId();
    return _companyDoc.collection('billingSequences').doc('default');
  }

  /// Atomically allocates the next sales invoice sequence. Uses
  /// [billingSequences/default] so users with [canCreateInvoices] need not
  /// update the whole company document (which requires company settings).
  Future<String> getNextInvoiceNumber(String prefix) async {
    final seqRef = _billingSequencesDoc;
    return _firestore.runTransaction((txn) async {
      final seqSnap = await txn.get(seqRef);
      int nextInv = 1;
      int nextPur = 1;
      if (seqSnap.exists && seqSnap.data() != null) {
        final d = seqSnap.data()!;
        nextInv = (d['nextInvoiceNumber'] as num?)?.toInt() ?? 1;
        nextPur = (d['nextPurchaseNumber'] as num?)?.toInt() ?? 1;
      } else {
        final companySnap = await txn.get(_companyDoc);
        if (companySnap.exists) {
          final companyData = companySnap.data() as Map<String, dynamic>?;
          final billing =
              companyData?['settings']?['billing'] as Map<String, dynamic>?;
          if (billing != null) {
            nextInv = (billing['nextInvoiceNumber'] as num?)?.toInt() ?? 1;
            nextPur = (billing['nextPurchaseNumber'] as num?)?.toInt() ?? 1;
          }
        }
      }
      final formatted = BillingSettings.documentNumber(prefix, nextInv);
      txn.set(seqRef, {
        'nextInvoiceNumber': nextInv + 1,
        'nextPurchaseNumber': nextPur,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return formatted;
    });
  }

  /// Allocates the next credit-note number, from its own counter.
  ///
  /// Credit notes used to draw from `nextInvoiceNumber`, which left a permanent
  /// hole in the sales-invoice series: issue INV-0001, then a credit note
  /// (consuming 0002), and the next sales invoice is INV-0003. A gapless
  /// sequential invoice series is a filing requirement under GST and most other
  /// regimes, so the two counters have to be separate.
  Future<String> getNextCreditNoteNumber(String prefix) async {
    final seqRef = _billingSequencesDoc;
    return _firestore.runTransaction((txn) async {
      final seqSnap = await txn.get(seqRef);
      var next = 1;
      if (seqSnap.exists && seqSnap.data() != null) {
        next = (seqSnap.data()!['nextCreditNoteNumber'] as num?)?.toInt() ?? 1;
      }
      final formatted = BillingSettings.documentNumber(prefix, next);
      txn.set(seqRef, {
        'nextCreditNoteNumber': next + 1,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return formatted;
    });
  }

  Future<String> getNextPurchaseInvoiceNumber(String prefix) async {
    final seqRef = _billingSequencesDoc;
    return _firestore.runTransaction((txn) async {
      final seqSnap = await txn.get(seqRef);
      int nextInv = 1;
      int nextPur = 1;
      if (seqSnap.exists && seqSnap.data() != null) {
        final d = seqSnap.data()!;
        nextInv = (d['nextInvoiceNumber'] as num?)?.toInt() ?? 1;
        nextPur = (d['nextPurchaseNumber'] as num?)?.toInt() ?? 1;
      } else {
        final companySnap = await txn.get(_companyDoc);
        if (companySnap.exists) {
          final companyData = companySnap.data() as Map<String, dynamic>?;
          final billing =
              companyData?['settings']?['billing'] as Map<String, dynamic>?;
          if (billing != null) {
            nextInv = (billing['nextInvoiceNumber'] as num?)?.toInt() ?? 1;
            nextPur = (billing['nextPurchaseNumber'] as num?)?.toInt() ?? 1;
          }
        }
      }
      final formatted = BillingSettings.documentNumber(prefix, nextPur);
      txn.set(seqRef, {
        'nextInvoiceNumber': nextInv,
        'nextPurchaseNumber': nextPur + 1,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return formatted;
    });
  }

  /// Allocates the next number from a named counter key in `billingSequences/default`.
  Future<String> getNextTypedDocumentNumber(
    String counterKey,
    String prefix,
  ) async {
    final seqRef = _billingSequencesDoc;
    return _firestore.runTransaction((txn) async {
      final seqSnap = await txn.get(seqRef);
      var next = 1;
      if (seqSnap.exists && seqSnap.data() != null) {
        next = (seqSnap.data()![counterKey] as num?)?.toInt() ?? 1;
      }
      final formatted = BillingSettings.documentNumber(prefix, next);
      txn.set(seqRef, {
        counterKey: next + 1,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return formatted;
    });
  }

  /// Issues a credit note against [sourceInvoiceId] and reduces that invoice's
  /// outstanding balance, in one transaction.
  ///
  /// This is the supported way to unwind money on an invoice that has already
  /// taken payment — cancelling such an invoice is blocked, because cancelled
  /// documents drop out of both invoiced and received totals and the cash
  /// simply disappears from the reports.
  ///
  /// Returns the new credit note's id.
  Future<String> issueCreditNote({
    required String sourceInvoiceId,
    required InvoiceModel creditNote,
  }) async {
    if (creditNote.grandTotal <= 0) {
      throw ArgumentError('Credit note amount must be greater than zero.');
    }

    await _enforcePlanLimit(PlanLimitKeys.invoices, 'invoices');
    final nextInvoiceCount = await _nextUsageCount(
      PlanLimitKeys.invoices,
      'invoices',
    );

    final noteRef = _invoices.doc();
    await _firestore.runTransaction((txn) async {
      final sourceRef = _invoices.doc(sourceInvoiceId);
      final snap = await txn.get(sourceRef);
      if (!snap.exists) throw Exception('Invoice not found');

      final data = snap.data()!;
      final status = data['status'] as String? ?? 'sent';
      if (status == 'cancelled') {
        throw Exception('Cannot credit a cancelled invoice.');
      }

      final grandTotal = (data['grandTotal'] as num?)?.toDouble() ?? 0.0;
      final amountPaid = (data['amountPaid'] as num?)?.toDouble() ?? 0.0;
      final existingCredit =
          (data['creditedAmount'] as num?)?.toDouble() ?? 0.0;

      final creditable = grandTotal - amountPaid - existingCredit;
      if (creditNote.grandTotal > creditable + 0.01) {
        throw Exception(
          'Credit exceeds the outstanding balance on this invoice '
          '(${creditable < 0 ? 0 : creditable}).',
        );
      }

      final newCredited = existingCredit + creditNote.grandTotal;
      final newDue = grandTotal - amountPaid - newCredited;

      final sourceInvoice = InvoiceModel.fromMap(data, sourceInvoiceId);
      final creditedItems = creditNote.items.isEmpty
          ? creditNote.items
          : CostAtSale.carrySOCostsOntoInvoice(
              invoiceItems: creditNote.items,
              orderItems: [
                for (final line in sourceInvoice.items)
                  SOItem(
                    productId: line.productId,
                    productName: line.productName,
                    quantity: line.quantity,
                    unitPrice: line.unitPrice,
                    unitCostAtSale: line.unitCostAtSale,
                  ),
              ],
            );
      txn.set(
        noteRef,
        creditNote
            .copyWith(
              invoiceType: InvoiceType.creditNote,
              items: creditedItems,
              // Reuse linkedSalesOrderId as the back-reference; see
              // InvoiceModel.creditedInvoiceId.
              linkedSalesOrderId: sourceInvoiceId,
            )
            .toMap(),
      );
      txn.update(sourceRef, {
        'creditedAmount': newCredited,
        'amountDue': newDue < 0 ? 0 : newDue,
        'status': newDue <= 0.01 ? 'paid' : status,
        'linkedCreditNoteId': noteRef.id,
        'updatedAt': Timestamp.now(),
      });
      _writeUsageOnTxn(txn, PlanLimitKeys.invoices, nextInvoiceCount);
    });
    return noteRef.id;
  }

  Future<void> recordPaymentOnInvoice(
    String invoiceId,
    PaymentRecord payment,
  ) async {
    await _firestore.runTransaction((txn) async {
      final docRef = _invoices.doc(invoiceId);
      final snap = await txn.get(docRef);
      if (!snap.exists) throw Exception('Invoice not found');

      final data = snap.data()!;
      final double grandTotal = (data['grandTotal'] as num?)?.toDouble() ?? 0.0;
      final double currentPaid =
          (data['amountPaid'] as num?)?.toDouble() ?? 0.0;
      // Credit notes reduce what is owed. issueCreditNote above already
      // subtracts all three, and omitting it here let a customer overpay: a
      // 1,000 invoice with a 400 credit note owes 600, but a 1,000 payment was
      // accepted, amountDue clamped to 0, and the credit note was silently
      // annihilated with the workspace 400 up.
      final double currentCredited =
          (data['creditedAmount'] as num?)?.toDouble() ?? 0.0;
      final double currentDue = grandTotal - currentPaid - currentCredited;

      final currentStatus = data['status'] as String? ?? 'sent';
      if (currentStatus == 'draft' || currentStatus == 'cancelled') {
        throw Exception('Cannot record payment on a $currentStatus invoice');
      }
      // A credit note is money going the other way; it is not something a
      // payment can be taken against. Its own grandTotal is positive, so
      // without this the balance check reads as "400 due" and accepts one.
      if ((data['invoiceType'] as String?) == 'creditNote') {
        throw Exception('Cannot record a payment against a credit note.');
      }

      if (payment.amount <= 0) {
        throw Exception('Payment amount must be greater than zero.');
      }
      if (payment.amount > currentDue + 0.01) {
        throw Exception('Payment amount exceeds amount due');
      }

      final newPaid = currentPaid + payment.amount;
      final newDue = grandTotal - newPaid - currentCredited;

      // A part-paid invoice that is still past its due date stays overdue —
      // otherwise taking any payment quietly clears it from the overdue list.
      final dueDate = (data['dueDate'] as Timestamp?)?.toDate();
      final stillOverdue = dueDate != null && DateTime.now().isAfter(dueDate);
      final newStatus = newDue <= 0.01
          ? 'paid'
          : (stillOverdue ? 'overdue' : 'partiallyPaid');

      final paymentsRaw = data['payments'] as List<dynamic>? ?? [];
      final paymentsList = List<Map<String, dynamic>>.from(paymentsRaw);
      paymentsList.add(payment.toMap());

      txn.update(docRef, {
        'payments': paymentsList,
        'amountPaid': newPaid,
        'amountDue': newDue < 0 ? 0 : newDue,
        'status': newStatus,
        'updatedAt': Timestamp.now(),
      });
    });
  }

  // ==================== BILL OF MATERIALS ====================

  CollectionReference<Map<String, dynamic>> get _boms {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('boms');
  }

  Stream<List<BomModel>> getBoms() {
    return _boms
        .orderBy('name')
        .snapshots()
        .map(
          (s) => s.docs.map((d) => BomModel.fromMap(d.data(), d.id)).toList(),
        );
  }

  Future<String> addBom(BomModel bom) async {
    final ref = await _boms.add(bom.toMap());
    return ref.id;
  }

  Future<void> updateBom(BomModel bom) async {
    await _boms.doc(bom.id).update(bom.toMap());
  }

  Future<void> deleteBom(String id) async {
    await _boms.doc(id).delete();
  }

  /// Consumes [bom]'s components and produces its output, in one transaction.
  ///
  /// Atomic on purpose: a build that took the components but failed before
  /// creating the finished goods would destroy stock, and the two-manual-
  /// movements workaround this replaces could do exactly that. Returns the
  /// number of output units produced.
  ///
  /// [reverse] runs the same movement backwards (an unbuild), consuming the
  /// finished goods and returning the components to the shelf.
  Future<int> runAssembly({
    required BomModel bom,
    required int runs,
    required String location,
    required String userId,
    required String userName,
    bool reverse = false,
    String reason = '',
  }) async {
    if (runs <= 0) throw ArgumentError('runs must be > 0');
    if (bom.components.isEmpty) {
      throw Exception('This BOM has no components to build from.');
    }
    final bucket = _normalizeLocation(location);
    final consumption = bom.consumptionFor(runs);
    final output = bom.outputFor(runs);
    if (output <= 0) throw Exception('This BOM produces no output.');
    if (bom.outputProductId.isEmpty) {
      throw Exception('This BOM has no output product.');
    }

    // What each product's stock must do. A product that is both a component
    // and the output nets out here rather than being written twice — a
    // second txn.update on the same document inside one transaction would
    // silently drop the first.
    final deltas = <String, int>{};
    for (final entry in consumption.entries) {
      deltas[entry.key] =
          (deltas[entry.key] ?? 0) + (reverse ? entry.value : -entry.value);
    }
    deltas[bom.outputProductId] =
        (deltas[bom.outputProductId] ?? 0) + (reverse ? -output : output);

    final names = <String, String>{
      for (final c in bom.components) c.productId: c.productName,
      bom.outputProductId: bom.outputProductName,
    };

    final now = DateTime.now();
    final label = reverse ? 'unbuild' : 'build';
    final movementReason = reason.isNotEmpty
        ? reason
        : 'Assembly $label — ${bom.name}';

    await _firestore.runTransaction((txn) async {
      // Every read first: Firestore refuses a read after a write in the same
      // transaction.
      final snapshots = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final productId in deltas.keys) {
        final snap = await txn.get(_products.doc(productId));
        if (!snap.exists) {
          throw Exception(
            'Product "${names[productId] ?? productId}" no longer exists.',
          );
        }
        snapshots[productId] = snap;
      }

      for (final entry in deltas.entries) {
        final delta = entry.value;
        if (delta == 0) continue;
        final data = snapshots[entry.key]!.data()!;
        final name = names[entry.key] ?? '';
        if (delta < 0) {
          _assertAvailableAtLocation(data, bucket, -delta);
        }

        final locMap = _toIntMap(
          data['locationQuantities'] as Map<dynamic, dynamic>?,
        );
        final next = (locMap[bucket] ?? 0) + delta;
        if (next <= 0) {
          locMap.remove(bucket);
        } else {
          locMap[bucket] = next;
        }
        txn.update(_products.doc(entry.key), {
          'quantity': _sumMapValues(locMap),
          'locationQuantities': locMap,
          'updatedAt': Timestamp.fromDate(now),
        });

        final movement = StockTransactionModel(
          id: '',
          productId: entry.key,
          productName: name,
          type: delta > 0 ? TransactionType.stockIn : TransactionType.stockOut,
          quantity: delta.abs(),
          location: bucket,
          reason: movementReason,
          userId: userId,
          userName: userName,
          date: now,
          unitCostAtSale: delta < 0 ? _liveCostFromProductData(data) : null,
        );
        txn.set(_transactions.doc(), movement.toMap());
      }

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: 'assembly_$label',
          entityType: 'BOM',
          entityId: bom.id,
          entityName: bom.name,
          userId: userId,
          userName: userName,
          changes: {
            'runs': runs,
            'outputUnits': reverse ? -output : output,
            'location': bucket,
            'components': consumption.length,
          },
          timestamp: now,
        ).toMap(),
      );

      if (bom.id.isNotEmpty) {
        final built = bom.totalBuilt + (reverse ? -output : output);
        txn.update(_boms.doc(bom.id), {
          'totalBuilt': built < 0 ? 0 : built,
          'lastBuiltAt': Timestamp.fromDate(now),
          'updatedAt': Timestamp.fromDate(now),
        });
      }
    });

    return output;
  }

  // ==================== SERIAL NUMBERS ====================

  CollectionReference<Map<String, dynamic>> get _serials {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('serials');
  }

  /// Recent serials, newest first.
  ///
  /// Capped because a serialised catalog grows without bound and the register
  /// screen only ever shows a page of it; targeted lookups go through
  /// [findSerial], which queries rather than scans.
  Stream<List<SerialModel>> getSerials({int limit = 500}) {
    return _serials
        .orderBy('updatedAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (s) =>
              s.docs.map((d) => SerialModel.fromMap(d.data(), d.id)).toList(),
        );
  }

  /// The unit carrying [serialNumber], or null.
  ///
  /// Matches on the normalised key, so "sn 001", "SN-001 " and "sn001" are not
  /// silently treated as three different units.
  Future<SerialModel?> findSerial(String serialNumber) async {
    final key = SerialModel.normalizeSerial(serialNumber);
    if (key.isEmpty) return null;
    final snap = await _serials
        .where('serialKey', isEqualTo: key)
        .limit(1)
        .get();
    if (snap.docs.isEmpty) return null;
    final doc = snap.docs.first;
    return SerialModel.fromMap(doc.data(), doc.id);
  }

  /// Registers [serials], refusing any whose number is already on file.
  ///
  /// Returns the numbers that were rejected as duplicates. A serial number that
  /// identifies two units identifies neither, so a partial success that names
  /// the clashes beats an all-or-nothing failure on a fifty-unit intake.
  Future<List<String>> addSerials(List<SerialModel> serials) async {
    if (serials.isEmpty) return const [];
    final rejected = <String>[];
    final candidates = <SerialModel>[];
    final seen = <String>{};

    for (final serial in serials) {
      final key = serial.serialKey;
      if (key.isEmpty) continue;
      // Duplicates inside the submitted batch, caught before touching the
      // server.
      if (!seen.add(key)) {
        rejected.add(serial.serialNumber);
        continue;
      }
      candidates.add(serial);
    }

    // Existing numbers are looked up in batches rather than one query per
    // serial: a fifty-unit intake was fifty round trips, which is the common
    // case for this screen. 30 is the `whereIn` ceiling.
    final taken = <String>{};
    for (var i = 0; i < candidates.length; i += 30) {
      final chunk = candidates
          .skip(i)
          .take(30)
          .map((s) => s.serialKey)
          .toList();
      final snap = await _serials.where('serialKey', whereIn: chunk).get();
      for (final doc in snap.docs) {
        taken.add(safeString(doc.data()['serialKey']));
      }
    }

    final accepted = <SerialModel>[];
    for (final serial in candidates) {
      if (taken.contains(serial.serialKey)) {
        rejected.add(serial.serialNumber);
      } else {
        accepted.add(serial);
      }
    }

    for (var i = 0; i < accepted.length; i += kFirestoreBatchLimit) {
      final chunk = accepted.skip(i).take(kFirestoreBatchLimit).toList();
      final batch = _firestore.batch();
      for (final serial in chunk) {
        batch.set(_serials.doc(), serial.toMap());
      }
      await batch.commit();
    }

    return rejected;
  }

  Future<void> updateSerial(SerialModel serial) async {
    await _serials.doc(serial.id).update(serial.toMap());
  }

  Future<void> deleteSerial(String id) async {
    await _serials.doc(id).delete();
  }

  // ==================== TRANSFER ORDERS ====================

  /// The virtual location dispatched-but-not-received stock sits in.
  ///
  /// Modelling in-transit as a location rather than as "gone from the source"
  /// keeps a product's total on-hand constant across the whole journey, which
  /// is what makes valuation and the stock ledger reconcile while a shipment is
  /// on the road. Transfer transactions net to zero for exactly this reason.
  static const String inTransitLocation = 'In transit';

  CollectionReference<Map<String, dynamic>> get _transferOrders {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('transferOrders');
  }

  Stream<List<TransferOrderModel>> getTransferOrders() {
    return _transferOrders
        .orderBy('createdAt', descending: true)
        .limit(300)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => TransferOrderModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addTransferOrder(TransferOrderModel order) async {
    final ref = await _transferOrders.add(order.toMap());
    return ref.id;
  }

  Future<void> updateTransferOrder(TransferOrderModel order) async {
    await _transferOrders.doc(order.id).update(order.toMap());
  }

  Future<void> deleteTransferOrder(String id) async {
    await _transferOrders.doc(id).delete();
  }

  /// Moves every line's stock from the source location into [inTransitLocation]
  /// and marks the order dispatched.
  Future<void> dispatchTransferOrder({
    required TransferOrderModel order,
    required String userId,
    required String userName,
  }) async {
    if (!order.canDispatch) {
      throw Exception('This transfer order cannot be dispatched.');
    }
    final from = _normalizeLocation(order.fromLocation);
    final to = _normalizeLocation(order.toLocation);
    if (from == to) {
      throw Exception('Source and destination locations must be different.');
    }
    await _moveTransferStock(
      order: order,
      quantities: {
        for (final line in order.lines)
          if (line.quantity > 0) line.productId: line.quantity,
      },
      fromBucket: from,
      toBucket: inTransitLocation,
      routeLabel: '$from → $inTransitLocation',
      action: 'transfer_dispatch',
      userId: userId,
      userName: userName,
      applyToLines: (line, moved) =>
          line.copyWith(dispatchedQuantity: line.dispatchedQuantity + moved),
      orderUpdates: {
        'status': TransferOrderModel.statusToString(
          TransferOrderStatus.dispatched,
        ),
        'dispatchedAt': Timestamp.now(),
        'dispatchedBy': userId,
        'dispatchedByName': userName,
      },
    );
  }

  /// Receives [quantities] (keyed by product id) into the destination.
  ///
  /// A partial receipt leaves the order in transit with the remainder still in
  /// [inTransitLocation]; [closeShort] settles the rest as a shortage so an
  /// order that will never fully arrive can be closed without inventing stock.
  Future<void> receiveTransferOrder({
    required TransferOrderModel order,
    required Map<String, int> quantities,
    required String userId,
    required String userName,
    bool closeShort = false,
  }) async {
    if (!order.canReceive) {
      throw Exception('This transfer order has nothing left to receive.');
    }
    final to = _normalizeLocation(order.toLocation);

    final capped = <String, int>{};
    for (final line in order.lines) {
      final asked = quantities[line.productId] ?? 0;
      if (asked <= 0) continue;
      // Never receive more than actually left: the difference would be stock
      // conjured out of a data-entry slip.
      final allowed = asked > line.inTransitQuantity
          ? line.inTransitQuantity
          : asked;
      if (allowed > 0) capped[line.productId] = allowed;
    }
    if (capped.isEmpty && !closeShort) {
      throw Exception('Enter at least one quantity to receive.');
    }

    final receivedTotal = capped.values.fold(0, (acc, v) => acc + v);
    final fullyReceived = closeShort || receivedTotal >= order.totalInTransit;

    await _moveTransferStock(
      order: order,
      quantities: capped,
      fromBucket: inTransitLocation,
      toBucket: to,
      routeLabel: '$inTransitLocation → $to',
      action: 'transfer_receive',
      userId: userId,
      userName: userName,
      applyToLines: (line, moved) =>
          line.copyWith(receivedQuantity: line.receivedQuantity + moved),
      orderUpdates: fullyReceived
          ? {
              'status': TransferOrderModel.statusToString(
                TransferOrderStatus.received,
              ),
              'receivedAt': Timestamp.now(),
              'receivedBy': userId,
              'receivedByName': userName,
            }
          : const {},
    );
  }

  /// Cancels [order], returning anything still in transit to the source.
  Future<void> cancelTransferOrder({
    required TransferOrderModel order,
    required String userId,
    required String userName,
  }) async {
    if (!order.canCancel) {
      throw Exception('This transfer order can no longer be cancelled.');
    }
    final cancelled = {
      'status': TransferOrderModel.statusToString(
        TransferOrderStatus.cancelled,
      ),
      'updatedAt': Timestamp.now(),
    };

    if (order.status == TransferOrderStatus.draft ||
        order.totalInTransit == 0) {
      await _transferOrders.doc(order.id).update(cancelled);
      return;
    }

    final from = _normalizeLocation(order.fromLocation);
    await _moveTransferStock(
      order: order,
      quantities: {
        for (final line in order.lines)
          if (line.inTransitQuantity > 0)
            line.productId: line.inTransitQuantity,
      },
      fromBucket: inTransitLocation,
      toBucket: from,
      routeLabel: '$inTransitLocation → $from',
      action: 'transfer_cancel',
      userId: userId,
      userName: userName,
      applyToLines: (line, moved) =>
          line.copyWith(dispatchedQuantity: line.dispatchedQuantity - moved),
      orderUpdates: cancelled,
    );
  }

  /// Shared movement path for dispatch, receipt and cancellation.
  ///
  /// One transaction covering every line and the order document, so a transfer
  /// can never be half-dispatched: either all the stock moves and the order
  /// records it, or nothing happens at all.
  Future<void> _moveTransferStock({
    required TransferOrderModel order,
    required Map<String, int> quantities,
    required String fromBucket,
    required String toBucket,
    required String routeLabel,
    required String action,
    required String userId,
    required String userName,
    required TransferOrderLine Function(TransferOrderLine line, int moved)
    applyToLines,
    required Map<String, dynamic> orderUpdates,
  }) async {
    final moves = Map<String, int>.from(quantities)
      ..removeWhere((_, value) => value <= 0);

    final now = DateTime.now();
    await _firestore.runTransaction((txn) async {
      final snapshots = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final productId in moves.keys) {
        final snap = await txn.get(_products.doc(productId));
        if (!snap.exists) {
          throw Exception('A product on this transfer no longer exists.');
        }
        snapshots[productId] = snap;
      }

      for (final entry in moves.entries) {
        final data = snapshots[entry.key]!.data()!;
        _assertAvailableAtLocation(data, fromBucket, entry.value);

        final locMap = _toIntMap(
          data['locationQuantities'] as Map<dynamic, dynamic>?,
        );
        final remaining = (locMap[fromBucket] ?? 0) - entry.value;
        if (remaining <= 0) {
          locMap.remove(fromBucket);
        } else {
          locMap[fromBucket] = remaining;
        }
        locMap[toBucket] = (locMap[toBucket] ?? 0) + entry.value;

        txn.update(_products.doc(entry.key), {
          'quantity': _sumMapValues(locMap),
          'locationQuantities': locMap,
          'updatedAt': Timestamp.fromDate(now),
        });

        txn.set(
          _transactions.doc(),
          StockTransactionModel(
            id: '',
            productId: entry.key,
            productName: safeString(data['name']),
            type: TransactionType.transfer,
            quantity: entry.value,
            location: routeLabel,
            reason: order.referenceNumber.isEmpty
                ? 'Transfer order'
                : 'Transfer order ${order.referenceNumber}',
            userId: userId,
            userName: userName,
            date: now,
          ).toMap(),
        );
      }

      final lines = [
        for (final line in order.lines)
          moves.containsKey(line.productId)
              ? applyToLines(line, moves[line.productId]!)
              : line,
      ];

      txn.update(_transferOrders.doc(order.id), {
        'lines': lines.map((l) => l.toMap()).toList(),
        'updatedAt': Timestamp.fromDate(now),
        ...orderUpdates,
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: action,
          entityType: 'TransferOrder',
          entityId: order.id,
          entityName: order.referenceNumber.isEmpty
              ? '${order.fromLocation} → ${order.toLocation}'
              : order.referenceNumber,
          userId: userId,
          userName: userName,
          changes: {
            'units': moves.values.fold(0, (acc, v) => acc + v),
            'lines': moves.length,
            'route': routeLabel,
          },
          timestamp: now,
        ).toMap(),
      );
    });
  }

  // ==================== REQUISITIONS ====================

  CollectionReference<Map<String, dynamic>> get _requisitions {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('requisitions');
  }

  Stream<List<RequisitionModel>> getRequisitions() {
    return _requisitions
        .orderBy('createdAt', descending: true)
        .limit(300)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => RequisitionModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addRequisition(RequisitionModel requisition) async {
    final ref = await _requisitions.add(requisition.toMap());
    return ref.id;
  }

  Future<void> updateRequisition(RequisitionModel requisition) async {
    await _requisitions.doc(requisition.id).update(requisition.toMap());
  }

  Future<void> deleteRequisition(String id) async {
    await _requisitions.doc(id).delete();
  }

  /// Records an approve/reject decision on [requisition].
  ///
  /// The status transition is checked inside the transaction against what the
  /// document actually says, not against the copy the approver has on screen —
  /// two approvers looking at the same queue would otherwise both "decide" it.
  Future<void> decideRequisition({
    required RequisitionModel requisition,
    required bool approved,
    required String note,
    required String userId,
    required String userName,
  }) async {
    final now = DateTime.now();
    await _firestore.runTransaction((txn) async {
      final ref = _requisitions.doc(requisition.id);
      final snap = await txn.get(ref);
      if (!snap.exists) throw Exception('This requisition no longer exists.');
      final current = RequisitionModel.fromMap(snap.data()!, snap.id);
      if (!current.canDecide) {
        throw Exception(
          'This requisition has already been ${current.statusLabel.toLowerCase()}.',
        );
      }

      txn.update(ref, {
        'status': RequisitionModel.statusToString(
          approved ? RequisitionStatus.approved : RequisitionStatus.rejected,
        ),
        'decidedBy': userId,
        'decidedByName': userName,
        'decidedAt': Timestamp.fromDate(now),
        'decisionNote': note,
        'updatedAt': Timestamp.fromDate(now),
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: approved ? 'requisition_approved' : 'requisition_rejected',
          entityType: 'Requisition',
          entityId: requisition.id,
          entityName: current.referenceNumber.isEmpty
              ? current.title
              : current.referenceNumber,
          userId: userId,
          userName: userName,
          changes: {
            'estimatedTotal': current.estimatedTotal,
            'lines': current.lines.length,
            'note': note,
          },
          timestamp: now,
        ).toMap(),
      );
    });
  }

  /// Turns an approved requisition into a draft purchase order.
  ///
  /// Both documents are written together so a requisition can never be marked
  /// ordered against a purchase order that failed to save. Returns the new
  /// purchase order id.
  Future<String> convertRequisitionToPurchaseOrder({
    required RequisitionModel requisition,
    required DateTime expectedDate,
    required String userId,
    required String userName,
  }) async {
    if (!requisition.canConvert) {
      throw Exception('Only an approved requisition can become an order.');
    }
    await _enforcePlanLimit(PlanLimitKeys.purchaseOrders, 'purchaseOrders');
    final nextPoCount = await _nextUsageCount(
      PlanLimitKeys.purchaseOrders,
      'purchaseOrders',
    );

    final now = DateTime.now();
    final poRef = _purchaseOrders.doc();
    final order = PurchaseOrderModel(
      id: poRef.id,
      vendorId: requisition.vendorId,
      vendorName: requisition.vendorName,
      status: POStatus.draft,
      items: [
        for (final line in requisition.lines)
          if (line.quantity > 0)
            POItem(
              productId: line.productId,
              productName: line.productName,
              quantity: line.quantity,
              unitPrice: line.estimatedUnitCost,
            ),
      ],
      totalAmount: requisition.estimatedTotal,
      expectedDate: expectedDate,
      notes: requisition.referenceNumber.isEmpty
          ? requisition.justification
          : 'From requisition ${requisition.referenceNumber}. '
                '${requisition.justification}',
      createdBy: userId,
      createdByName: userName,
      createdAt: now,
      updatedAt: now,
    );
    if (order.items.isEmpty) {
      throw Exception('This requisition has no orderable lines.');
    }

    await _firestore.runTransaction((txn) async {
      final reqRef = _requisitions.doc(requisition.id);
      final snap = await txn.get(reqRef);
      if (!snap.exists) throw Exception('This requisition no longer exists.');
      final current = RequisitionModel.fromMap(snap.data()!, snap.id);
      if (!current.canConvert) {
        throw Exception('This requisition has already been ordered.');
      }

      txn.set(poRef, order.toMap());
      _writeUsageOnTxn(txn, PlanLimitKeys.purchaseOrders, nextPoCount);
      txn.update(reqRef, {
        'status': RequisitionModel.statusToString(RequisitionStatus.converted),
        'purchaseOrderId': poRef.id,
        'updatedAt': Timestamp.fromDate(now),
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: 'requisition_converted',
          entityType: 'Requisition',
          entityId: requisition.id,
          entityName: current.referenceNumber.isEmpty
              ? current.title
              : current.referenceNumber,
          userId: userId,
          userName: userName,
          changes: {
            'purchaseOrderId': poRef.id,
            'lines': order.items.length,
            'totalAmount': order.totalAmount,
          },
          timestamp: now,
        ).toMap(),
      );
    });
    return poRef.id;
  }

  // ==================== RECURRING INVOICES ====================

  CollectionReference<Map<String, dynamic>> get _recurringInvoices {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('recurringInvoices');
  }

  Stream<List<RecurringInvoiceModel>> getRecurringInvoices() {
    return _recurringInvoices
        .orderBy('nextRunAt')
        .limit(300)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => RecurringInvoiceModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addRecurringInvoice(RecurringInvoiceModel schedule) async {
    final ref = await _recurringInvoices.add(schedule.toMap());
    return ref.id;
  }

  Future<void> updateRecurringInvoice(RecurringInvoiceModel schedule) async {
    await _recurringInvoices.doc(schedule.id).update(schedule.toMap());
  }

  Future<void> deleteRecurringInvoice(String id) async {
    await _recurringInvoices.doc(id).delete();
  }

  /// Issues the invoice [schedule] currently owes and advances it.
  ///
  /// Idempotent by construction: the invoice write and the `nextRunAt` advance
  /// are one transaction, and the transaction re-reads the schedule and bails
  /// if it is no longer due. Two people pressing "Generate due" at the same
  /// moment therefore produce one invoice, not two — which for a billing
  /// feature is the only acceptable behaviour.
  ///
  /// Returns the new invoice id, or null when the schedule was not due.
  Future<String?> generateRecurringInvoice({
    required RecurringInvoiceModel schedule,
    required String invoiceNumber,
    required InvoiceModel Function(DateTime issueDate, String number) build,
    required String userId,
    required String userName,
  }) async {
    if (!schedule.isDue()) return null;
    await _enforcePlanLimit(PlanLimitKeys.invoices, 'invoices');
    final nextInvoiceCount = await _nextUsageCount(
      PlanLimitKeys.invoices,
      'invoices',
    );

    final now = DateTime.now();
    final invoiceRef = _invoices.doc();
    String? issuedId;
    // Freeze cost before the transaction, the same way addInvoice does.
    // Product reads inside the transaction would have to be transactional,
    // and a later costPrice edit must not rewrite this generated sale.
    final snapshotted = await _invoiceForWrite(
      build(schedule.nextRunAt, invoiceNumber).copyWith(id: invoiceRef.id),
      isCreate: true,
    );

    await _firestore.runTransaction((txn) async {
      final scheduleRef = _recurringInvoices.doc(schedule.id);
      final snap = await txn.get(scheduleRef);
      if (!snap.exists) throw Exception('This schedule no longer exists.');
      final current = RecurringInvoiceModel.fromMap(snap.data()!, snap.id);
      if (!current.isDue()) {
        // Somebody else generated it between the button press and here.
        issuedId = null;
        return;
      }

      final issueDate = current.nextRunAt;
      final invoice = build(
        issueDate,
        invoiceNumber,
      ).copyWith(id: invoiceRef.id, items: snapshotted.items);
      txn.set(invoiceRef, invoice.toMap());
      _writeUsageOnTxn(txn, PlanLimitKeys.invoices, nextInvoiceCount);

      final nextRun = current.advanceFrom(issueDate);
      final generated = [...current.generatedInvoiceIds, invoiceRef.id];
      final trimmed = generated.length > RecurringInvoiceModel.historyLimit
          ? generated.sublist(
              generated.length - RecurringInvoiceModel.historyLimit,
            )
          : generated;
      final count = current.generatedCount + 1;
      final reachedCap =
          current.maxOccurrences > 0 && count >= current.maxOccurrences;
      final pastEnd =
          current.endDate != null && nextRun.isAfter(current.endDate!);

      txn.update(scheduleRef, {
        'nextRunAt': Timestamp.fromDate(nextRun),
        'lastRunAt': Timestamp.fromDate(now),
        'generatedCount': count,
        'generatedInvoiceIds': trimmed,
        'updatedAt': Timestamp.fromDate(now),
        if (reachedCap || pastEnd)
          'status': RecurringInvoiceModel.statusToString(
            RecurringInvoiceStatus.ended,
          ),
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: 'recurring_invoice_generated',
          entityType: 'RecurringInvoice',
          entityId: current.id,
          entityName: current.title.isEmpty
              ? current.customerName
              : current.title,
          userId: userId,
          userName: userName,
          changes: {
            'invoiceId': invoiceRef.id,
            'invoiceNumber': invoiceNumber,
            'grandTotal': invoice.grandTotal,
          },
          timestamp: now,
        ).toMap(),
      );

      issuedId = invoiceRef.id;
    });

    return issuedId;
  }

  // ==================== PRICE LISTS ====================

  CollectionReference<Map<String, dynamic>> get _priceLists {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('priceLists');
  }

  Stream<List<PriceListModel>> getPriceLists() {
    return _priceLists
        .orderBy('name')
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => PriceListModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addPriceList(PriceListModel list) async {
    final ref = await _priceLists.add(list.toMap());
    return ref.id;
  }

  Future<void> updatePriceList(PriceListModel list) async {
    await _priceLists.doc(list.id).update(list.toMap());
  }

  Future<void> deletePriceList(String id) async {
    await _priceLists.doc(id).delete();
  }

  // ==================== LANDED COSTS ====================

  CollectionReference<Map<String, dynamic>> get _landedCosts {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('landedCosts');
  }

  Stream<List<LandedCostModel>> getLandedCosts() {
    return _landedCosts
        .orderBy('shipmentDate', descending: true)
        .limit(300)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => LandedCostModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addLandedCost(LandedCostModel sheet) async {
    final ref = await _landedCosts.add(sheet.toMap());
    return ref.id;
  }

  Future<void> updateLandedCost(LandedCostModel sheet) async {
    await _landedCosts.doc(sheet.id).update(sheet.toMap());
  }

  Future<void> deleteLandedCost(String id) async {
    await _landedCosts.doc(id).delete();
  }

  /// Writes each line's landed unit cost onto its product's `costPrice`.
  ///
  /// The pre-existing cost is captured on the line as it goes, so [reverse] can
  /// put back exactly what was there rather than subtracting an allocation from
  /// a cost that may have moved for unrelated reasons in between. A price
  /// history row is written per product, so the change shows up in the same
  /// place every other cost change does.
  Future<void> applyLandedCost({
    required LandedCostModel sheet,
    required String userId,
    required String userName,
    bool reverse = false,
  }) async {
    if (!reverse && !sheet.canApply) {
      throw Exception('This landed cost sheet is not ready to apply.');
    }
    if (reverse && !sheet.canReverse) {
      throw Exception('Only an applied sheet can be reversed.');
    }

    final now = DateTime.now();
    await _firestore.runTransaction((txn) async {
      final sheetRef = _landedCosts.doc(sheet.id);
      final sheetSnap = await txn.get(sheetRef);
      if (!sheetSnap.exists) throw Exception('This sheet no longer exists.');
      final current = LandedCostModel.fromMap(sheetSnap.data()!, sheetSnap.id);
      if (reverse ? !current.canReverse : !current.canApply) {
        throw Exception(
          'This sheet has already been ${current.statusLabel.toLowerCase()}.',
        );
      }

      final snapshots = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final line in current.lines) {
        if (line.productId.isEmpty) continue;
        snapshots[line.productId] = await txn.get(
          _products.doc(line.productId),
        );
      }

      // One cost per product, not one per line: see
      // [LandedCostAllocator.aggregateByProduct] for why.
      final updatedLines = <LandedCostLine>[];
      final applicable = <LandedCostLine>[];
      final costBefore = <String, double>{};

      for (final line in current.lines) {
        final snap = snapshots[line.productId];
        // A product deleted since the sheet was drafted is skipped rather than
        // failing the whole apply — the sheet keeps its record of what it
        // intended, and the remaining products still get their true cost.
        if (snap == null || !snap.exists) {
          updatedLines.add(line);
          continue;
        }
        final existingCost = safeDouble(snap.data()!['costPrice']);
        costBefore[line.productId] = existingCost;
        applicable.add(line);
        updatedLines.add(
          reverse ? line : line.copyWith(previousUnitCost: existingCost),
        );
      }

      for (final change in LandedCostAllocator.aggregateByProduct(applicable)) {
        final newCost = reverse
            ? change.previousUnitCost
            : change.landedUnitCost;

        txn.update(_products.doc(change.productId), {
          'costPrice': newCost,
          'updatedAt': Timestamp.fromDate(now),
        });

        // Recorded through the same collection every other cost change goes
        // through, so the Price History screen shows landed costs alongside
        // manual edits instead of leaving an unexplained jump.
        txn.set(
          _priceHistory.doc(),
          PriceHistoryModel(
            id: '',
            productId: change.productId,
            productName: change.productName,
            field: 'costPrice',
            oldValue: costBefore[change.productId] ?? 0,
            newValue: newCost,
            changedBy: userId,
            changedByName: userName,
            timestamp: now,
          ).toMap(),
        );
      }

      txn.update(sheetRef, {
        'lines': updatedLines.map((l) => l.toMap()).toList(),
        'status': LandedCostModel.statusToString(
          reverse ? LandedCostStatus.reversed : LandedCostStatus.applied,
        ),
        'appliedBy': userId,
        'appliedByName': userName,
        'appliedAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: reverse ? 'landed_cost_reversed' : 'landed_cost_applied',
          entityType: 'LandedCost',
          entityId: current.id,
          entityName: current.referenceNumber.isEmpty
              ? current.purchaseOrderNumber
              : current.referenceNumber,
          userId: userId,
          userName: userName,
          changes: {
            'charges': current.totalCharges,
            'lines': current.lines.length,
            'upliftPercent': current.upliftPercent,
          },
          timestamp: now,
        ).toMap(),
      );
    });
  }

  // ==================== QUOTATIONS ====================

  CollectionReference<Map<String, dynamic>> get _quotations {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('quotations');
  }

  Stream<List<QuotationModel>> getQuotations() {
    return _quotations
        .orderBy('createdAt', descending: true)
        .limit(300)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => QuotationModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addQuotation(QuotationModel quotation) async {
    final ref = await _quotations.add(quotation.toMap());
    return ref.id;
  }

  Future<void> updateQuotation(QuotationModel quotation) async {
    await _quotations.doc(quotation.id).update(quotation.toMap());
  }

  Future<void> deleteQuotation(String id) async {
    await _quotations.doc(id).delete();
  }

  Future<QuotationModel?> getQuotationById(String id) async {
    if (id.isEmpty) return null;
    final doc = await _quotations.doc(id).get();
    if (!doc.exists) return null;
    return QuotationModel.fromMap(doc.data()!, doc.id);
  }

  /// Marks a quotation sent, so the validity clock starts from a real date.
  Future<void> markQuotationSent(String quotationId) async {
    final now = DateTime.now();
    await _quotations.doc(quotationId).update({
      'status': QuotationModel.statusToString(QuotationStatus.sent),
      'sentAt': Timestamp.fromDate(now),
      'updatedAt': Timestamp.fromDate(now),
    });
  }

  /// Records the customer's answer.
  ///
  /// The status is re-checked against the stored document inside the
  /// transaction rather than against the copy on screen: two people working the
  /// same pipeline would otherwise both "decide" one quote, and the second
  /// decision would silently overwrite the first.
  Future<void> decideQuotation({
    required QuotationModel quotation,
    required bool accepted,
    required String note,
    required String userId,
    required String userName,
  }) async {
    final now = DateTime.now();
    await _firestore.runTransaction((txn) async {
      final ref = _quotations.doc(quotation.id);
      final snap = await txn.get(ref);
      if (!snap.exists) throw Exception('This quotation no longer exists.');
      final current = QuotationModel.fromMap(snap.data()!, snap.id);
      if (!current.canDecide) {
        throw Exception(
          'This quotation is already ${current.statusLabel.toLowerCase()}.',
        );
      }

      txn.update(ref, {
        'status': QuotationModel.statusToString(
          accepted ? QuotationStatus.accepted : QuotationStatus.declined,
        ),
        'decidedAt': Timestamp.fromDate(now),
        'decisionNote': note,
        'updatedAt': Timestamp.fromDate(now),
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: accepted ? 'quotation_accepted' : 'quotation_declined',
          entityType: 'Quotation',
          entityId: current.id,
          entityName: current.quoteNumber.isEmpty
              ? current.customerName
              : current.quoteNumber,
          userId: userId,
          userName: userName,
          changes: {
            'value': current.grandTotal,
            'lines': current.lines.length,
            if (note.isNotEmpty) 'note': note,
          },
          timestamp: now,
        ).toMap(),
      );
    });
  }

  /// Turns an accepted quotation into a sales order.
  ///
  /// Both writes happen in one transaction and the quote is re-read inside it,
  /// so two taps on "Convert" produce one order rather than two orders for one
  /// piece of work. Returns the new sales order's id.
  Future<String> convertQuotationToSalesOrder({
    required QuotationModel quotation,
    required String userId,
    required String userName,
  }) async {
    if (quotation.lines.isEmpty) {
      throw Exception('This quotation has no lines to convert.');
    }
    await _enforcePlanLimit(PlanLimitKeys.salesOrders, 'salesOrders');
    final nextSoCount = await _nextUsageCount(
      PlanLimitKeys.salesOrders,
      'salesOrders',
    );
    final now = DateTime.now();
    final orderRef = _salesOrders.doc();

    await _firestore.runTransaction((txn) async {
      final quoteRef = _quotations.doc(quotation.id);
      final snap = await txn.get(quoteRef);
      if (!snap.exists) throw Exception('This quotation no longer exists.');
      final current = QuotationModel.fromMap(snap.data()!, snap.id);
      if (!current.canConvert) {
        throw Exception(
          current.convertedSalesOrderId.isNotEmpty
              ? 'This quotation has already been converted.'
              : 'Only an accepted quotation can be converted.',
        );
      }
      if (current.customerId.isEmpty) {
        throw Exception('Choose a customer before converting this quotation.');
      }

      final costByProduct = <String, double?>{};
      for (final line in current.lines) {
        if (line.productId.isEmpty ||
            costByProduct.containsKey(line.productId)) {
          continue;
        }
        final productSnap = await txn.get(_products.doc(line.productId));
        costByProduct[line.productId] = productSnap.exists
            ? _liveCostFromProductData(productSnap.data())
            : null;
      }

      final order = SalesOrderModel(
        id: orderRef.id,
        customerId: current.customerId,
        customerName: current.customerName,
        status: SOStatus.draft,
        items: [
          for (final line in current.lines)
            if (line.quantity > 0)
              SOItem(
                productId: line.productId,
                productName: line.productName,
                quantity: line.quantity,
                // The quoted price, discount included: converting must not
                // quietly re-price what the customer already agreed to.
                unitPrice: line.quantity <= 0
                    ? line.unitPrice
                    : line.taxable / line.quantity,
                unitCostAtSale: costByProduct[line.productId],
              ),
        ],
        totalAmount: current.grandTotal,
        notes: current.quoteNumber.isEmpty
            ? current.notes
            : 'From quotation ${current.quoteNumber}. ${current.notes}'.trim(),
        createdBy: userId,
        createdByName: userName,
        createdAt: now,
        updatedAt: now,
      );

      txn.set(orderRef, order.toMap());
      _writeUsageOnTxn(txn, PlanLimitKeys.salesOrders, nextSoCount);
      txn.update(quoteRef, {
        'status': QuotationModel.statusToString(QuotationStatus.converted),
        'convertedSalesOrderId': orderRef.id,
        'updatedAt': Timestamp.fromDate(now),
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: 'quotation_converted',
          entityType: 'Quotation',
          entityId: current.id,
          entityName: current.quoteNumber.isEmpty
              ? current.customerName
              : current.quoteNumber,
          userId: userId,
          userName: userName,
          changes: {
            'salesOrderId': orderRef.id,
            'value': current.grandTotal,
            'lines': current.lines.length,
          },
          timestamp: now,
        ).toMap(),
      );
    });
    return orderRef.id;
  }

  // ==================== SHIPMENTS ====================

  CollectionReference<Map<String, dynamic>> get _shipments {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('shipments');
  }

  Stream<List<ShipmentModel>> getShipments() {
    return _shipments
        .orderBy('createdAt', descending: true)
        .limit(300)
        .snapshots()
        .map(
          (s) =>
              s.docs.map((d) => ShipmentModel.fromMap(d.data(), d.id)).toList(),
        );
  }

  Future<String> addShipment(ShipmentModel shipment) async {
    final ref = await _shipments.add(shipment.toMap());
    return ref.id;
  }

  Future<void> updateShipment(ShipmentModel shipment) async {
    await _shipments.doc(shipment.id).update(shipment.toMap());
  }

  Future<void> deleteShipment(String id) async {
    await _shipments.doc(id).delete();
  }

  Future<ShipmentModel?> getShipmentById(String id) async {
    if (id.isEmpty) return null;
    final doc = await _shipments.doc(id).get();
    if (!doc.exists) return null;
    return ShipmentModel.fromMap(doc.data()!, doc.id);
  }

  /// Stamps a shipment dispatched, once its stock has actually moved.
  ///
  /// This deliberately moves no stock. Dispatch goes through the sales order
  /// path, which consumes the order's reserved holds from the exact locations
  /// they were held at; a second implementation here would either double-deduct
  /// or leave holds stranded. The caller moves the stock first and then calls
  /// this: a repeat attempt dispatches nothing (the order has no remaining
  /// units) and simply re-stamps, which is why that order is the safe one.
  Future<void> markShipmentDispatched({
    required ShipmentModel shipment,
    required String userId,
    required String userName,
  }) async {
    final now = DateTime.now();
    await _firestore.runTransaction((txn) async {
      final ref = _shipments.doc(shipment.id);
      final snap = await txn.get(ref);
      if (!snap.exists) throw Exception('This shipment no longer exists.');
      final current = ShipmentModel.fromMap(snap.data()!, snap.id);
      if (current.status == ShipmentStatus.dispatched ||
          current.status == ShipmentStatus.delivered) {
        // Already stamped by the first attempt; nothing more to do.
        return;
      }

      txn.update(ref, {
        'status': ShipmentModel.statusToString(ShipmentStatus.dispatched),
        'dispatchedAt': Timestamp.fromDate(now),
        'dispatchedBy': userId,
        'dispatchedByName': userName,
        'updatedAt': Timestamp.fromDate(now),
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: 'shipment_dispatched',
          entityType: 'Shipment',
          entityId: current.id,
          entityName: current.shipmentNumber.isEmpty
              ? current.customerName
              : current.shipmentNumber,
          userId: userId,
          userName: userName,
          changes: {
            'units': current.totalPacked,
            'salesOrderId': current.salesOrderId,
            'carrier': current.carrier,
          },
          timestamp: now,
        ).toMap(),
      );
    });
  }

  // ==================== OPERATING EXPENSES ====================

  CollectionReference<Map<String, dynamic>> get _expenses {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('expenses');
  }

  /// Expenses newest first, by the date they were incurred rather than entered:
  /// last month's rent keyed in today belongs to last month.
  Stream<List<ExpenseModel>> getExpenses() {
    return _expenses
        .orderBy('expenseDate', descending: true)
        .limit(500)
        .snapshots()
        .map(
          (s) =>
              s.docs.map((d) => ExpenseModel.fromMap(d.data(), d.id)).toList(),
        );
  }

  Future<String> addExpense(ExpenseModel expense) async {
    final ref = await _expenses.add(expense.toMap());
    return ref.id;
  }

  Future<void> updateExpense(ExpenseModel expense) async {
    await _expenses.doc(expense.id).update(expense.toMap());
  }

  Future<void> deleteExpense(String id) async {
    await _expenses.doc(id).delete();
  }

  // ==================== REGISTER SESSIONS ====================

  CollectionReference<Map<String, dynamic>> get _registerSessions {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('registerSessions');
  }

  /// The document that guarantees one open shift per register.
  ///
  /// A Firestore transaction cannot run a query, only read documents by id, so
  /// "is this register already open?" has to be a document rather than a
  /// `where` clause. It lives in the same collection to keep one set of rules
  /// over the whole feature; it carries no `openedAt`, which is what keeps it
  /// out of [getRegisterSessions] — Firestore's `orderBy` silently excludes
  /// documents missing the field it orders on.
  DocumentReference<Map<String, dynamic>> _registerLock(String registerKey) {
    final safe = registerKey.replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    return _registerSessions.doc('lock_${safe.isEmpty ? 'main' : safe}');
  }

  Stream<List<RegisterSessionModel>> getRegisterSessions() {
    return _registerSessions
        .orderBy('openedAt', descending: true)
        .limit(200)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => RegisterSessionModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  /// Opens a shift, refusing a second one on the same register.
  ///
  /// Returns the session as stored, id included, so the till can start stamping
  /// sales with it immediately.
  Future<RegisterSessionModel> openRegisterSession({
    required String registerName,
    required double openingFloat,
    required String userId,
    required String userName,
    String notes = '',
  }) async {
    final now = DateTime.now();
    final key = RegisterSessionModel.keyFor(registerName);
    final sessionRef = _registerSessions.doc();
    final session = RegisterSessionModel(
      id: sessionRef.id,
      registerName: registerName.trim().isEmpty ? 'Main' : registerName.trim(),
      openingFloat: openingFloat,
      openedBy: userId,
      openedByName: userName,
      openedAt: now,
      notes: notes,
    );

    await _firestore.runTransaction((txn) async {
      final lockRef = _registerLock(key);
      final lockSnap = await txn.get(lockRef);
      final openId = lockSnap.exists
          ? safeString(lockSnap.data()!['openSessionId'])
          : '';

      if (openId.isNotEmpty) {
        final openSnap = await txn.get(_registerSessions.doc(openId));
        if (openSnap.exists) {
          final existing = RegisterSessionModel.fromMap(
            openSnap.data()!,
            openSnap.id,
          );
          if (existing.isOpen) {
            throw Exception(
              '${existing.registerName} already has a shift open, started by '
              '${existing.openedByName.isEmpty ? 'someone else' : existing.openedByName}.',
            );
          }
        }
        // The lock outlived its session (a close that half-failed). Falling
        // through re-points it rather than leaving the register unusable.
      }

      txn.set(sessionRef, session.toMap());
      txn.set(lockRef, {
        'docType': 'lock',
        'registerKey': key,
        'openSessionId': sessionRef.id,
        'updatedAt': Timestamp.fromDate(now),
      });
    });

    return session;
  }

  /// Records a drop or a payout against an open shift.
  Future<void> addCashMovement({
    required String sessionId,
    required CashMovement movement,
  }) async {
    await _firestore.runTransaction((txn) async {
      final ref = _registerSessions.doc(sessionId);
      final snap = await txn.get(ref);
      if (!snap.exists) throw Exception('This shift no longer exists.');
      final current = RegisterSessionModel.fromMap(snap.data()!, snap.id);
      if (!current.isOpen) {
        throw Exception('This shift is closed. Open a new one to record cash.');
      }
      txn.update(ref, {
        'movements': [
          ...current.movements.map((m) => m.toMap()),
          movement.toMap(),
        ],
      });
    });
  }

  /// Closes a shift with the counted figure and the tally it is measured
  /// against.
  ///
  /// The expected figure is stamped here rather than recomputed on every later
  /// read: a refund or a cancellation next week must not rewrite the history of
  /// a drawer that was counted and signed off today.
  Future<void> closeRegisterSession({
    required RegisterSessionModel session,
    required double countedCash,
    required double expectedCash,
    required Map<String, double> takingsByMethod,
    required int invoiceCount,
    required double salesTotal,
    required String userId,
    required String userName,
    String notes = '',
  }) async {
    final now = DateTime.now();
    await _firestore.runTransaction((txn) async {
      final ref = _registerSessions.doc(session.id);
      final snap = await txn.get(ref);
      if (!snap.exists) throw Exception('This shift no longer exists.');
      final current = RegisterSessionModel.fromMap(snap.data()!, snap.id);
      if (!current.isOpen) throw Exception('This shift is already closed.');

      final lockRef = _registerLock(current.registerKey);
      final lockSnap = await txn.get(lockRef);
      final lockPointsHere =
          lockSnap.exists &&
          safeString(lockSnap.data()!['openSessionId']) == current.id;

      txn.update(ref, {
        'status': RegisterSessionModel.statusToString(
          RegisterSessionStatus.closed,
        ),
        'countedCash': countedCash,
        'expectedCash': expectedCash,
        'takingsByMethod': takingsByMethod,
        'invoiceCount': invoiceCount,
        'salesTotal': salesTotal,
        'closedBy': userId,
        'closedByName': userName,
        'closedAt': Timestamp.fromDate(now),
        if (notes.isNotEmpty) 'notes': notes,
      });

      if (lockPointsHere) {
        txn.update(lockRef, {
          'openSessionId': '',
          'updatedAt': Timestamp.fromDate(now),
        });
      }

      final variance = countedCash - expectedCash;
      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: 'register_session_closed',
          entityType: 'RegisterSession',
          entityId: current.id,
          entityName: current.registerName,
          userId: userId,
          userName: userName,
          changes: {
            'expected': expectedCash,
            'counted': countedCash,
            'variance': variance,
            'invoices': invoiceCount,
            'sales': salesTotal,
          },
          timestamp: now,
        ).toMap(),
      );
    });
  }

  // ==================== COMMISSION PLANS ====================

  CollectionReference<Map<String, dynamic>> get _commissionPlans {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('commissionPlans');
  }

  Stream<List<CommissionPlanModel>> getCommissionPlans() {
    return _commissionPlans
        .orderBy('name')
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => CommissionPlanModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addCommissionPlan(CommissionPlanModel plan) async {
    final ref = await _commissionPlans.add(plan.toMap());
    return ref.id;
  }

  Future<void> updateCommissionPlan(CommissionPlanModel plan) async {
    await _commissionPlans.doc(plan.id).update(plan.toMap());
  }

  Future<void> deleteCommissionPlan(String id) async {
    await _commissionPlans.doc(id).delete();
  }

  // ==================== BUDGETS ====================

  CollectionReference<Map<String, dynamic>> get _budgets {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('budgets');
  }

  Stream<List<BudgetModel>> getBudgets() {
    return _budgets
        .orderBy('periodStart', descending: true)
        .limit(200)
        .snapshots()
        .map(
          (s) =>
              s.docs.map((d) => BudgetModel.fromMap(d.data(), d.id)).toList(),
        );
  }

  Future<String> addBudget(BudgetModel budget) async {
    final ref = await _budgets.add(budget.toMap());
    return ref.id;
  }

  Future<void> updateBudget(BudgetModel budget) async {
    await _budgets.doc(budget.id).update(budget.toMap());
  }

  Future<void> deleteBudget(String id) async {
    await _budgets.doc(id).delete();
  }

  // ==================== SERVICE JOBS ====================

  CollectionReference<Map<String, dynamic>> get _serviceJobs {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('serviceJobs');
  }

  Stream<List<ServiceJobModel>> getServiceJobs() {
    return _serviceJobs
        .orderBy('receivedAt', descending: true)
        .limit(300)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => ServiceJobModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addServiceJob(ServiceJobModel job) async {
    final ref = await _serviceJobs.add(job.toMap());
    return ref.id;
  }

  Future<void> updateServiceJob(ServiceJobModel job) async {
    await _serviceJobs.doc(job.id).update(job.toMap());
  }

  Future<void> deleteServiceJob(String id) async {
    await _serviceJobs.doc(id).delete();
  }

  Future<ServiceJobModel?> getServiceJobById(String id) async {
    if (id.isEmpty) return null;
    final doc = await _serviceJobs.doc(id).get();
    if (!doc.exists) return null;
    return ServiceJobModel.fromMap(doc.data()!, doc.id);
  }

  /// Takes the job's unissued parts out of stock, in one transaction.
  ///
  /// Parts fitted during a repair are real stock leaving the building, and a
  /// service department that consumes them off the books is the classic way an
  /// inventory drifts from reality. The `issued` flag on each part is what makes
  /// this safe to press twice: a part already issued is skipped, so a retry
  /// after a timeout cannot take the same spares out again.
  ///
  /// Returns the number of part units issued.
  Future<int> issueServiceParts({
    required ServiceJobModel job,
    required String location,
    required String userId,
    required String userName,
  }) async {
    final bucket = _normalizeLocation(location);
    final now = DateTime.now();
    var issuedUnits = 0;

    await _firestore.runTransaction((txn) async {
      final jobRef = _serviceJobs.doc(job.id);
      final jobSnap = await txn.get(jobRef);
      if (!jobSnap.exists) throw Exception('This job no longer exists.');
      final current = ServiceJobModel.fromMap(jobSnap.data()!, jobSnap.id);
      if (!current.isOpen) {
        throw Exception('This job is closed; parts cannot be issued.');
      }

      // Net the demand per product first: the same spare can legitimately
      // appear on two lines of one job, and two updates to one document inside
      // a transaction would silently drop the first.
      final demand = <String, int>{};
      final names = <String, String>{};
      for (final part in current.parts) {
        if (part.issued || part.quantity <= 0 || part.productId.isEmpty) {
          continue;
        }
        demand[part.productId] = (demand[part.productId] ?? 0) + part.quantity;
        names[part.productId] = part.productName;
      }
      if (demand.isEmpty) {
        throw Exception('Every part on this job has already been issued.');
      }

      final snapshots = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final productId in demand.keys) {
        final snap = await txn.get(_products.doc(productId));
        if (!snap.exists) {
          throw Exception(
            'Part "${names[productId] ?? productId}" no longer exists.',
          );
        }
        snapshots[productId] = snap;
      }

      for (final entry in demand.entries) {
        final data = snapshots[entry.key]!.data()!;
        _assertAvailableAtLocation(data, bucket, entry.value);

        final locMap = _toIntMap(
          data['locationQuantities'] as Map<dynamic, dynamic>?,
        );
        final remaining = (locMap[bucket] ?? 0) - entry.value;
        if (remaining <= 0) {
          locMap.remove(bucket);
        } else {
          locMap[bucket] = remaining;
        }

        txn.update(_products.doc(entry.key), {
          'quantity': _sumMapValues(locMap),
          'locationQuantities': locMap,
          'updatedAt': Timestamp.fromDate(now),
        });

        txn.set(
          _transactions.doc(),
          StockTransactionModel(
            id: '',
            productId: entry.key,
            productName: safeString(data['name'], names[entry.key] ?? ''),
            type: TransactionType.stockOut,
            quantity: entry.value,
            location: bucket,
            reason: current.jobNumber.isEmpty
                ? 'Service job'
                : 'Service job ${current.jobNumber}',
            userId: userId,
            userName: userName,
            date: now,
            unitCostAtSale: _liveCostFromProductData(data),
          ).toMap(),
        );
        issuedUnits += entry.value;
      }

      txn.update(jobRef, {
        'parts': [
          for (final part in current.parts)
            (part.issued || part.quantity <= 0 || part.productId.isEmpty
                    ? part
                    : part.copyWith(issued: true))
                .toMap(),
        ],
        'partsIssuedAt': Timestamp.fromDate(now),
        'status': ServiceJobModel.statusToString(
          current.status == ServiceJobStatus.received ||
                  current.status == ServiceJobStatus.awaitingParts
              ? ServiceJobStatus.inProgress
              : current.status,
        ),
        'updatedAt': Timestamp.fromDate(now),
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: 'service_parts_issued',
          entityType: 'ServiceJob',
          entityId: current.id,
          entityName: current.jobNumber.isEmpty
              ? current.customerName
              : current.jobNumber,
          userId: userId,
          userName: userName,
          changes: {
            'parts': demand.length,
            'units': demand.values.fold(0, (acc, v) => acc + v),
            'location': bucket,
          },
          timestamp: now,
        ).toMap(),
      );
    });

    return issuedUnits;
  }

  /// Moves a job to [status], re-checking the stored document first.
  ///
  /// Resolving and closing are decisions other people act on — a closed job is
  /// handed back to the customer — so the transition is validated against the
  /// server's copy rather than the screen's.
  Future<void> setServiceJobStatus({
    required ServiceJobModel job,
    required ServiceJobStatus status,
    required String userId,
    required String userName,
    String resolution = '',
  }) async {
    final now = DateTime.now();
    await _firestore.runTransaction((txn) async {
      final ref = _serviceJobs.doc(job.id);
      final snap = await txn.get(ref);
      if (!snap.exists) throw Exception('This job no longer exists.');
      final current = ServiceJobModel.fromMap(snap.data()!, snap.id);

      if (status == ServiceJobStatus.resolved && !current.canResolve) {
        throw Exception(
          current.hasUnissuedParts
              ? 'Issue the parts on this job before resolving it.'
              : 'This job cannot be resolved from ${current.statusLabel}.',
        );
      }
      if (status == ServiceJobStatus.closed && !current.canClose) {
        throw Exception('Only a resolved job can be closed.');
      }
      if (status == ServiceJobStatus.cancelled && !current.canCancel) {
        throw Exception(
          'Parts have already been issued on this job, so it cannot be '
          'cancelled. Resolve and close it instead.',
        );
      }

      txn.update(ref, {
        'status': ServiceJobModel.statusToString(status),
        if (resolution.isNotEmpty) 'resolution': resolution,
        if (status == ServiceJobStatus.resolved)
          'resolvedAt': Timestamp.fromDate(now),
        if (status == ServiceJobStatus.closed)
          'closedAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: 'service_job_${ServiceJobModel.statusToString(status)}',
          entityType: 'ServiceJob',
          entityId: current.id,
          entityName: current.jobNumber.isEmpty
              ? current.customerName
              : current.jobNumber,
          userId: userId,
          userName: userName,
          changes: {
            'from': ServiceJobModel.statusToString(current.status),
            'to': ServiceJobModel.statusToString(status),
            'billable': current.billableTotal,
          },
          timestamp: now,
        ).toMap(),
      );
    });
  }

  // ==================== JOB WORK (SUBCONTRACTING) ====================

  /// Where components live while a subcontractor has them.
  ///
  /// The same idea as [inTransitLocation]: being at a vendor is a location, not
  /// a state. Issued components stay in `locationQuantities` under this bucket,
  /// so a product's total on-hand is unchanged by sending work out and
  /// valuation keeps reconciling while it is away.
  static const String atVendorLocation = 'At vendor';

  CollectionReference<Map<String, dynamic>> get _jobWorkOrders {
    _ensureCompanyId();
    return _firestore
        .collection('companies')
        .doc(_companyId)
        .collection('jobWorkOrders');
  }

  Stream<List<JobWorkOrderModel>> getJobWorkOrders() {
    return _jobWorkOrders
        .orderBy('createdAt', descending: true)
        .limit(300)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => JobWorkOrderModel.fromMap(d.data(), d.id))
              .toList(),
        );
  }

  Future<String> addJobWorkOrder(JobWorkOrderModel order) async {
    final ref = await _jobWorkOrders.add(order.toMap());
    return ref.id;
  }

  Future<void> updateJobWorkOrder(JobWorkOrderModel order) async {
    await _jobWorkOrders.doc(order.id).update(order.toMap());
  }

  Future<void> deleteJobWorkOrder(String id) async {
    await _jobWorkOrders.doc(id).delete();
  }

  Future<JobWorkOrderModel?> getJobWorkOrderById(String id) async {
    if (id.isEmpty) return null;
    final doc = await _jobWorkOrders.doc(id).get();
    if (!doc.exists) return null;
    return JobWorkOrderModel.fromMap(doc.data()!, doc.id);
  }

  /// Sends the components out: source location → [atVendorLocation].
  Future<void> issueJobWork({
    required JobWorkOrderModel order,
    required String userId,
    required String userName,
  }) async {
    if (!order.canIssue) {
      throw Exception('This job work order cannot be issued.');
    }
    final from = _normalizeLocation(order.issueLocation);
    if (from == atVendorLocation) {
      throw Exception('Components cannot be issued from the vendor bucket.');
    }
    final now = DateTime.now();

    await _firestore.runTransaction((txn) async {
      final orderRef = _jobWorkOrders.doc(order.id);
      final orderSnap = await txn.get(orderRef);
      if (!orderSnap.exists) throw Exception('This job no longer exists.');
      final current = JobWorkOrderModel.fromMap(
        orderSnap.data()!,
        orderSnap.id,
      );
      if (!current.canIssue) {
        throw Exception(
          'This job is already ${current.statusLabel.toLowerCase()}.',
        );
      }

      final moves = current.issueQuantities
        ..removeWhere((_, value) => value <= 0);
      if (moves.isEmpty) throw Exception('There is nothing to issue.');

      final snapshots = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final productId in moves.keys) {
        final snap = await txn.get(_products.doc(productId));
        if (!snap.exists) {
          throw Exception('A component on this job no longer exists.');
        }
        snapshots[productId] = snap;
      }

      for (final entry in moves.entries) {
        final data = snapshots[entry.key]!.data()!;
        _assertAvailableAtLocation(data, from, entry.value);

        final locMap = _toIntMap(
          data['locationQuantities'] as Map<dynamic, dynamic>?,
        );
        final remaining = (locMap[from] ?? 0) - entry.value;
        if (remaining <= 0) {
          locMap.remove(from);
        } else {
          locMap[from] = remaining;
        }
        locMap[atVendorLocation] =
            (locMap[atVendorLocation] ?? 0) + entry.value;

        txn.update(_products.doc(entry.key), {
          // Total on-hand is unchanged: the units moved bucket, not existence.
          'quantity': _sumMapValues(locMap),
          'locationQuantities': locMap,
          'updatedAt': Timestamp.fromDate(now),
        });

        txn.set(
          _transactions.doc(),
          StockTransactionModel(
            id: '',
            productId: entry.key,
            productName: safeString(data['name']),
            type: TransactionType.transfer,
            quantity: entry.value,
            location: '$from → $atVendorLocation',
            reason: current.referenceNumber.isEmpty
                ? 'Job work issue — ${current.vendorName}'
                : 'Job work ${current.referenceNumber}',
            userId: userId,
            userName: userName,
            vendorId: current.vendorId,
            vendorName: current.vendorName,
            date: now,
          ).toMap(),
        );
      }

      txn.update(orderRef, {
        // Per line, not per product: two lines of the same component are netted
        // for the stock move but must each record their own issued quantity.
        'components': [
          for (final component in current.components)
            component
                .copyWith(
                  issuedQuantity:
                      component.issuedQuantity +
                      current.lineQuantityFor(
                        component,
                        current.outputQuantity,
                      ),
                )
                .toMap(),
        ],
        'status': JobWorkOrderModel.statusToString(JobWorkStatus.issued),
        'issuedAt': Timestamp.fromDate(now),
        'issuedBy': userId,
        'issuedByName': userName,
        'updatedAt': Timestamp.fromDate(now),
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: 'job_work_issued',
          entityType: 'JobWorkOrder',
          entityId: current.id,
          entityName: current.referenceNumber.isEmpty
              ? current.outputProductName
              : current.referenceNumber,
          userId: userId,
          userName: userName,
          changes: {
            'vendor': current.vendorName,
            'components': moves.length,
            'units': moves.values.fold(0, (acc, v) => acc + v),
            'from': from,
          },
          timestamp: now,
        ).toMap(),
      );
    });
  }

  /// Receives [units] of finished goods back, consuming the components the
  /// vendor used.
  ///
  /// One transaction, all reads first: a receipt that created finished goods
  /// but failed before consuming the components would invent stock out of
  /// nothing, which is worse than the feature not existing.
  ///
  /// Returns the cost per finished unit that was computed — components plus the
  /// conversion charge — whether or not it was written to the product.
  Future<double> receiveJobWork({
    required JobWorkOrderModel order,
    required int units,
    required String userId,
    required String userName,
    bool closeShort = false,
  }) async {
    if (units <= 0) throw ArgumentError('units must be > 0');
    if (!order.canReceive) {
      throw Exception('This job work order cannot receive stock.');
    }
    final to = _normalizeLocation(order.receiveLocation);
    final now = DateTime.now();
    var computedUnitCost = 0.0;

    await _firestore.runTransaction((txn) async {
      final orderRef = _jobWorkOrders.doc(order.id);
      final orderSnap = await txn.get(orderRef);
      if (!orderSnap.exists) throw Exception('This job no longer exists.');
      final current = JobWorkOrderModel.fromMap(
        orderSnap.data()!,
        orderSnap.id,
      );
      if (!current.canReceive) {
        throw Exception(
          'This job is already ${current.statusLabel.toLowerCase()}.',
        );
      }
      final receiving = units > current.remainingOutput
          ? current.remainingOutput
          : units;
      if (receiving <= 0) throw Exception('There is nothing left to receive.');

      final consumption = current.consumptionFor(receiving)
        ..removeWhere((_, value) => value <= 0);

      // Reads: every component, then the output product.
      final snapshots = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final productId in consumption.keys) {
        final snap = await txn.get(_products.doc(productId));
        if (!snap.exists) {
          throw Exception('A component on this job no longer exists.');
        }
        snapshots[productId] = snap;
      }
      final outputSnap = await txn.get(_products.doc(current.outputProductId));
      if (!outputSnap.exists) {
        throw Exception('The finished product no longer exists.');
      }
      final outputData = outputSnap.data()!;

      // Consume the components out of the vendor's bucket.
      var componentCostPerUnit = 0.0;
      for (final entry in consumption.entries) {
        final data = snapshots[entry.key]!.data()!;
        final locMap = _toIntMap(
          data['locationQuantities'] as Map<dynamic, dynamic>?,
        );
        final atVendor = locMap[atVendorLocation] ?? 0;
        if (atVendor < entry.value) {
          throw Exception(
            'The vendor is not holding enough '
            '"${safeString(data['name'])}" for $receiving unit(s). '
            'They have $atVendor, this needs ${entry.value}.',
          );
        }
        final remaining = atVendor - entry.value;
        if (remaining <= 0) {
          locMap.remove(atVendorLocation);
        } else {
          locMap[atVendorLocation] = remaining;
        }

        txn.update(_products.doc(entry.key), {
          'quantity': _sumMapValues(locMap),
          'locationQuantities': locMap,
          'updatedAt': Timestamp.fromDate(now),
        });

        txn.set(
          _transactions.doc(),
          StockTransactionModel(
            id: '',
            productId: entry.key,
            productName: safeString(data['name']),
            type: TransactionType.stockOut,
            quantity: entry.value,
            location: atVendorLocation,
            reason: current.referenceNumber.isEmpty
                ? 'Job work consumed — ${current.outputProductName}'
                : 'Job work ${current.referenceNumber} consumed',
            userId: userId,
            userName: userName,
            date: now,
            unitCostAtSale: _liveCostFromProductData(data),
          ).toMap(),
        );

        // Cost of this component per finished unit, from what it is worth on
        // the books today.
        final perOutput = receiving <= 0 ? 0 : entry.value / receiving;
        componentCostPerUnit += safeDouble(data['costPrice']) * perOutput;
      }

      // Create the finished goods.
      final outLoc = _toIntMap(
        outputData['locationQuantities'] as Map<dynamic, dynamic>?,
      );
      outLoc[to] = (outLoc[to] ?? 0) + receiving;

      final unitCost = componentCostPerUnit + current.chargePerOutputUnit;
      computedUnitCost = unitCost;
      final previousCost = safeDouble(outputData['costPrice']);

      txn.update(_products.doc(current.outputProductId), {
        'quantity': _sumMapValues(outLoc),
        'locationQuantities': outLoc,
        if (current.updateOutputCost) 'costPrice': unitCost,
        'updatedAt': Timestamp.fromDate(now),
      });

      txn.set(
        _transactions.doc(),
        StockTransactionModel(
          id: '',
          productId: current.outputProductId,
          productName: current.outputProductName,
          type: TransactionType.stockIn,
          quantity: receiving,
          location: to,
          reason: current.referenceNumber.isEmpty
              ? 'Job work received — ${current.vendorName}'
              : 'Job work ${current.referenceNumber} received',
          userId: userId,
          userName: userName,
          vendorId: current.vendorId,
          vendorName: current.vendorName,
          date: now,
        ).toMap(),
      );

      // Cost changes go through the same collection as every manual edit, so
      // the Price History screen explains the jump instead of leaving it
      // unaccounted for.
      if (current.updateOutputCost && (unitCost - previousCost).abs() > 0.001) {
        txn.set(
          _priceHistory.doc(),
          PriceHistoryModel(
            id: '',
            productId: current.outputProductId,
            productName: current.outputProductName,
            field: 'costPrice',
            oldValue: previousCost,
            newValue: unitCost,
            changedBy: userId,
            changedByName: userName,
            timestamp: now,
          ).toMap(),
        );
      }

      final receivedTotal = current.receivedQuantity + receiving;
      final complete = receivedTotal >= current.outputQuantity;

      txn.update(orderRef, {
        'components': [
          for (final component in current.components)
            component
                .copyWith(
                  consumedQuantity:
                      component.consumedQuantity +
                      current.lineQuantityFor(component, receiving),
                )
                .toMap(),
        ],
        'receivedQuantity': receivedTotal,
        'status': JobWorkOrderModel.statusToString(
          complete
              ? JobWorkStatus.completed
              : (closeShort
                    ? JobWorkStatus.closed
                    : JobWorkStatus.partiallyReceived),
        ),
        'lastReceiptAt': Timestamp.fromDate(now),
        if (complete || closeShort) 'closedAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: 'job_work_received',
          entityType: 'JobWorkOrder',
          entityId: current.id,
          entityName: current.referenceNumber.isEmpty
              ? current.outputProductName
              : current.referenceNumber,
          userId: userId,
          userName: userName,
          changes: {
            'units': receiving,
            'unitCost': unitCost,
            'costWritten': current.updateOutputCost,
            'location': to,
          },
          timestamp: now,
        ).toMap(),
      );
    });

    return computedUnitCost;
  }

  /// Sends whatever the vendor still holds back to the shelf and closes the
  /// job.
  ///
  /// A job that will never finish otherwise leaves its components stranded in
  /// the vendor bucket, counted as on-hand but findable nowhere.
  Future<void> closeJobWorkOrder({
    required JobWorkOrderModel order,
    required String userId,
    required String userName,
  }) async {
    if (!order.canClose) throw Exception('This job cannot be closed.');
    final back = _normalizeLocation(order.issueLocation);
    final now = DateTime.now();

    await _firestore.runTransaction((txn) async {
      final orderRef = _jobWorkOrders.doc(order.id);
      final orderSnap = await txn.get(orderRef);
      if (!orderSnap.exists) throw Exception('This job no longer exists.');
      final current = JobWorkOrderModel.fromMap(
        orderSnap.data()!,
        orderSnap.id,
      );
      if (!current.canClose) {
        throw Exception(
          'This job is already ${current.statusLabel.toLowerCase()}.',
        );
      }

      // Netted per product for the same reason issuing is: two lines of one
      // component would otherwise return only the last line's units, stranding
      // the rest in the vendor bucket for good.
      final returns = <String, int>{};
      for (final component in current.components) {
        if (component.atVendorQuantity <= 0) continue;
        returns[component.productId] =
            (returns[component.productId] ?? 0) + component.atVendorQuantity;
      }

      final snapshots = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final productId in returns.keys) {
        final snap = await txn.get(_products.doc(productId));
        if (snap.exists) snapshots[productId] = snap;
      }

      for (final entry in returns.entries) {
        final snap = snapshots[entry.key];
        // A component deleted while the job was out is skipped rather than
        // blocking the close: the job still has to be closable.
        if (snap == null) continue;
        final data = snap.data()!;
        final locMap = _toIntMap(
          data['locationQuantities'] as Map<dynamic, dynamic>?,
        );
        final atVendor = locMap[atVendorLocation] ?? 0;
        final moving = atVendor < entry.value ? atVendor : entry.value;
        if (moving <= 0) continue;
        final remaining = atVendor - moving;
        if (remaining <= 0) {
          locMap.remove(atVendorLocation);
        } else {
          locMap[atVendorLocation] = remaining;
        }
        locMap[back] = (locMap[back] ?? 0) + moving;

        txn.update(_products.doc(entry.key), {
          'quantity': _sumMapValues(locMap),
          'locationQuantities': locMap,
          'updatedAt': Timestamp.fromDate(now),
        });

        txn.set(
          _transactions.doc(),
          StockTransactionModel(
            id: '',
            productId: entry.key,
            productName: safeString(data['name']),
            type: TransactionType.transfer,
            quantity: moving,
            location: '$atVendorLocation → $back',
            reason: current.referenceNumber.isEmpty
                ? 'Job work returned — ${current.vendorName}'
                : 'Job work ${current.referenceNumber} returned',
            userId: userId,
            userName: userName,
            date: now,
          ).toMap(),
        );
      }

      txn.update(orderRef, {
        'components': [
          for (final component in current.components)
            component
                .copyWith(consumedQuantity: component.issuedQuantity)
                .toMap(),
        ],
        'status': JobWorkOrderModel.statusToString(JobWorkStatus.closed),
        'closedAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });

      final auditRef = _auditLogs.doc();
      txn.set(
        auditRef,
        AuditLogModel(
          id: auditRef.id,
          action: 'job_work_closed',
          entityType: 'JobWorkOrder',
          entityId: current.id,
          entityName: current.referenceNumber.isEmpty
              ? current.outputProductName
              : current.referenceNumber,
          userId: userId,
          userName: userName,
          changes: {
            'returnedComponents': returns.length,
            'returnedUnits': returns.values.fold(0, (acc, v) => acc + v),
            'receivedUnits': current.receivedQuantity,
          },
          timestamp: now,
        ).toMap(),
      );
    });
  }
}

/// Thrown when a chunked bulk write fails partway through. [committed] rows were
/// already saved before the failure, so callers can surface which portion of an
/// import actually landed (and warn that re-importing may duplicate those rows)
/// instead of silently leaving an unreported partial commit.
class BulkWriteException implements Exception {
  final int committed;
  final int total;
  final Object cause;

  BulkWriteException({
    required this.committed,
    required this.total,
    required this.cause,
  });

  @override
  String toString() =>
      'Saved $committed of $total row(s) before the operation failed ($cause). '
      'The $committed already-saved row(s) may be duplicated if you retry — '
      'review your data before re-importing.';
}

/// One reservation planned for a sales order, pending an atomic commit.
class _PlannedHold {
  final String productId;
  final String productName;
  final String location;
  final int quantity;

  const _PlannedHold({
    required this.productId,
    required this.productName,
    required this.location,
    required this.quantity,
  });
}
