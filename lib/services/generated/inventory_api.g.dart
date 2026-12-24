// GENERATED — DO NOT EDIT BY HAND.
//
// Source: rag_backend/openapi.json (API version 1.0.0)
// Regenerate: cd rag_backend && venv/bin/python tools/generate_client.py
//
// These are data classes for the inventory agent API, generated so that the
// field names on the wire exist in exactly one place. CI regenerates this file
// and fails if the result differs from what is committed, which is what stops
// a field renamed on the server from becoming a silent null here.
//
// ignore_for_file: type=lint

/// `ActionDoneRequest` from the API contract.
class ActionDoneRequest {
  final String? sessionId;

  const ActionDoneRequest({
    this.sessionId,
  });

  factory ActionDoneRequest.fromJson(Map<String, dynamic> json) => ActionDoneRequest(
        sessionId: json['session_id'] as String?,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'session_id': sessionId,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'session_id',
  ];
}

/// `BillCandidateModel` from the API contract.
class BillCandidateModel {
  final String barcode;
  final double costPrice;
  final int currentStock;
  final String location;
  final String name;
  final String productId;
  final double score;
  final String unit;

  const BillCandidateModel({
    this.barcode = "",
    this.costPrice = 0.0,
    this.currentStock = 0,
    this.location = "",
    required this.name,
    required this.productId,
    this.score = 0.0,
    this.unit = "pcs",
  });

  factory BillCandidateModel.fromJson(Map<String, dynamic> json) => BillCandidateModel(
        barcode: json['barcode'] as String? ?? "",
        costPrice: (json['cost_price'] as num?)?.toDouble() ?? 0.0,
        currentStock: json['current_stock'] as int? ?? 0,
        location: json['location'] as String? ?? "",
        name: json['name'] as String,
        productId: json['product_id'] as String,
        score: (json['score'] as num?)?.toDouble() ?? 0.0,
        unit: json['unit'] as String? ?? "pcs",
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'barcode': barcode,
        'cost_price': costPrice,
        'current_stock': currentStock,
        'location': location,
        'name': name,
        'product_id': productId,
        'score': score,
        'unit': unit,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'barcode',
    'cost_price',
    'current_stock',
    'location',
    'name',
    'product_id',
    'score',
    'unit',
  ];
}

/// `BillCommitLine` from the API contract.
class BillCommitLine {
  final String? barcode;
  final double buyRate;
  final bool checked;
  final bool createNew;
  final String? lineId;
  final String? location;
  final String? name;
  final String? productId;
  final double qty;
  final String? rawName;
  final String status;
  final String unit;

  const BillCommitLine({
    this.barcode,
    this.buyRate = 0.0,
    this.checked = true,
    this.createNew = false,
    this.lineId,
    this.location,
    this.name,
    this.productId,
    this.qty = 0,
    this.rawName,
    this.status = "matched",
    this.unit = "pcs",
  });

  factory BillCommitLine.fromJson(Map<String, dynamic> json) => BillCommitLine(
        barcode: json['barcode'] as String?,
        buyRate: (json['buy_rate'] as num?)?.toDouble() ?? 0.0,
        checked: json['checked'] as bool? ?? true,
        createNew: json['create_new'] as bool? ?? false,
        lineId: json['line_id'] as String?,
        location: json['location'] as String?,
        name: json['name'] as String?,
        productId: json['product_id'] as String?,
        qty: (json['qty'] as num?)?.toDouble() ?? 0,
        rawName: json['raw_name'] as String?,
        status: json['status'] as String? ?? "matched",
        unit: json['unit'] as String? ?? "pcs",
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'barcode': barcode,
        'buy_rate': buyRate,
        'checked': checked,
        'create_new': createNew,
        'line_id': lineId,
        'location': location,
        'name': name,
        'product_id': productId,
        'qty': qty,
        'raw_name': rawName,
        'status': status,
        'unit': unit,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'barcode',
    'buy_rate',
    'checked',
    'create_new',
    'line_id',
    'location',
    'name',
    'product_id',
    'qty',
    'raw_name',
    'status',
    'unit',
  ];
}

/// `BillCommitRequest` from the API contract.
class BillCommitRequest {
  final String billDate;
  final String billNumber;
  final String? idempotencyKey;
  final List<BillCommitLine> lines;
  final String supplierName;

  const BillCommitRequest({
    this.billDate = "",
    this.billNumber = "",
    this.idempotencyKey,
    required this.lines,
    this.supplierName = "",
  });

  factory BillCommitRequest.fromJson(Map<String, dynamic> json) => BillCommitRequest(
        billDate: json['bill_date'] as String? ?? "",
        billNumber: json['bill_number'] as String? ?? "",
        idempotencyKey: json['idempotency_key'] as String?,
        lines: (json['lines'] as List<dynamic>?)?.map((dynamic e) => BillCommitLine.fromJson(Map<String, dynamic>.from(e as Map))).toList() ?? const [],
        supplierName: json['supplier_name'] as String? ?? "",
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'bill_date': billDate,
        'bill_number': billNumber,
        'idempotency_key': idempotencyKey,
        'lines': lines.map((e) => e.toJson()).toList(),
        'supplier_name': supplierName,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'bill_date',
    'bill_number',
    'idempotency_key',
    'lines',
    'supplier_name',
  ];
}

/// `BillCommitResponse` from the API contract.
class BillCommitResponse {
  final int added;
  final String billNumber;
  final String? error;
  final String message;
  final List<BillCommitResultLine> results;
  final bool success;
  final String supplierName;

  const BillCommitResponse({
    this.added = 0,
    this.billNumber = "",
    this.error,
    this.message = "",
    this.results = const [],
    required this.success,
    this.supplierName = "",
  });

  factory BillCommitResponse.fromJson(Map<String, dynamic> json) => BillCommitResponse(
        added: json['added'] as int? ?? 0,
        billNumber: json['bill_number'] as String? ?? "",
        error: json['error'] as String?,
        message: json['message'] as String? ?? "",
        results: (json['results'] as List<dynamic>?)?.map((dynamic e) => BillCommitResultLine.fromJson(Map<String, dynamic>.from(e as Map))).toList() ?? const [],
        success: json['success'] as bool,
        supplierName: json['supplier_name'] as String? ?? "",
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'added': added,
        'bill_number': billNumber,
        'error': error,
        'message': message,
        'results': results.map((e) => e.toJson()).toList(),
        'success': success,
        'supplier_name': supplierName,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'added',
    'bill_number',
    'error',
    'message',
    'results',
    'success',
    'supplier_name',
  ];
}

/// `BillCommitResultLine` from the API contract.
class BillCommitResultLine {
  final String? barcode;
  final double? buyRate;
  final double? costPrice;
  final String kind;
  final int? newStock;
  final int? oldStock;
  final String? productId;
  final String? productName;
  final int? quantity;

  const BillCommitResultLine({
    this.barcode,
    this.buyRate,
    this.costPrice,
    required this.kind,
    this.newStock,
    this.oldStock,
    this.productId,
    this.productName,
    this.quantity,
  });

  factory BillCommitResultLine.fromJson(Map<String, dynamic> json) => BillCommitResultLine(
        barcode: json['barcode'] as String?,
        buyRate: (json['buy_rate'] as num?)?.toDouble(),
        costPrice: (json['cost_price'] as num?)?.toDouble(),
        kind: json['kind'] as String,
        newStock: json['new_stock'] as int?,
        oldStock: json['old_stock'] as int?,
        productId: json['product_id'] as String?,
        productName: json['product_name'] as String?,
        quantity: json['quantity'] as int?,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'barcode': barcode,
        'buy_rate': buyRate,
        'cost_price': costPrice,
        'kind': kind,
        'new_stock': newStock,
        'old_stock': oldStock,
        'product_id': productId,
        'product_name': productName,
        'quantity': quantity,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'barcode',
    'buy_rate',
    'cost_price',
    'kind',
    'new_stock',
    'old_stock',
    'product_id',
    'product_name',
    'quantity',
  ];
}

/// `BillNewItemModel` from the API contract.
class BillNewItemModel {
  final double buyRate;
  final String name;
  final double qty;
  final String unit;

  const BillNewItemModel({
    this.buyRate = 0.0,
    required this.name,
    this.qty = 0,
    this.unit = "pcs",
  });

  factory BillNewItemModel.fromJson(Map<String, dynamic> json) => BillNewItemModel(
        buyRate: (json['buy_rate'] as num?)?.toDouble() ?? 0.0,
        name: json['name'] as String,
        qty: (json['qty'] as num?)?.toDouble() ?? 0,
        unit: json['unit'] as String? ?? "pcs",
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'buy_rate': buyRate,
        'name': name,
        'qty': qty,
        'unit': unit,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'buy_rate',
    'name',
    'qty',
    'unit',
  ];
}

/// `BillScanLineModel` from the API contract.
class BillScanLineModel {
  final int? afterStock;
  final int? beforeStock;
  final double buyRate;
  final List<BillCandidateModel> candidates;
  final bool checked;
  final double confidence;
  final String lineId;
  final bool lowConfidenceQty;
  final bool lowConfidenceRate;
  final BillCandidateModel? matchedProduct;
  final BillNewItemModel? newItem;
  final double qty;
  final double qtyConfidence;
  final double rateConfidence;
  final String rawName;
  final String status;
  final String unit;

  const BillScanLineModel({
    this.afterStock,
    this.beforeStock,
    this.buyRate = 0.0,
    this.candidates = const [],
    this.checked = true,
    this.confidence = 0.0,
    required this.lineId,
    this.lowConfidenceQty = false,
    this.lowConfidenceRate = false,
    this.matchedProduct,
    this.newItem,
    this.qty = 0,
    this.qtyConfidence = 0.0,
    this.rateConfidence = 0.0,
    required this.rawName,
    required this.status,
    this.unit = "pcs",
  });

  factory BillScanLineModel.fromJson(Map<String, dynamic> json) => BillScanLineModel(
        afterStock: json['after_stock'] as int?,
        beforeStock: json['before_stock'] as int?,
        buyRate: (json['buy_rate'] as num?)?.toDouble() ?? 0.0,
        candidates: (json['candidates'] as List<dynamic>?)?.map((dynamic e) => BillCandidateModel.fromJson(Map<String, dynamic>.from(e as Map))).toList() ?? const [],
        checked: json['checked'] as bool? ?? true,
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
        lineId: json['line_id'] as String,
        lowConfidenceQty: json['low_confidence_qty'] as bool? ?? false,
        lowConfidenceRate: json['low_confidence_rate'] as bool? ?? false,
        matchedProduct: json['matched_product'] == null ? null : BillCandidateModel.fromJson(Map<String, dynamic>.from(json['matched_product'] as Map)),
        newItem: json['new_item'] == null ? null : BillNewItemModel.fromJson(Map<String, dynamic>.from(json['new_item'] as Map)),
        qty: (json['qty'] as num?)?.toDouble() ?? 0,
        qtyConfidence: (json['qty_confidence'] as num?)?.toDouble() ?? 0.0,
        rateConfidence: (json['rate_confidence'] as num?)?.toDouble() ?? 0.0,
        rawName: json['raw_name'] as String,
        status: json['status'] as String,
        unit: json['unit'] as String? ?? "pcs",
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'after_stock': afterStock,
        'before_stock': beforeStock,
        'buy_rate': buyRate,
        'candidates': candidates.map((e) => e.toJson()).toList(),
        'checked': checked,
        'confidence': confidence,
        'line_id': lineId,
        'low_confidence_qty': lowConfidenceQty,
        'low_confidence_rate': lowConfidenceRate,
        'matched_product': matchedProduct?.toJson(),
        'new_item': newItem?.toJson(),
        'qty': qty,
        'qty_confidence': qtyConfidence,
        'rate_confidence': rateConfidence,
        'raw_name': rawName,
        'status': status,
        'unit': unit,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'after_stock',
    'before_stock',
    'buy_rate',
    'candidates',
    'checked',
    'confidence',
    'line_id',
    'low_confidence_qty',
    'low_confidence_rate',
    'matched_product',
    'new_item',
    'qty',
    'qty_confidence',
    'rate_confidence',
    'raw_name',
    'status',
    'unit',
  ];
}

/// `BillScanResponse` from the API contract.
class BillScanResponse {
  final String billDate;
  final String billNumber;
  final int lineCount;
  final List<BillScanLineModel> lines;
  final String mimeType;
  final String supplierName;
  final double totalAmount;
  final bool wrote;

  const BillScanResponse({
    this.billDate = "",
    this.billNumber = "",
    this.lineCount = 0,
    this.lines = const [],
    this.mimeType = "",
    this.supplierName = "",
    this.totalAmount = 0.0,
    this.wrote = false,
  });

  factory BillScanResponse.fromJson(Map<String, dynamic> json) => BillScanResponse(
        billDate: json['bill_date'] as String? ?? "",
        billNumber: json['bill_number'] as String? ?? "",
        lineCount: json['line_count'] as int? ?? 0,
        lines: (json['lines'] as List<dynamic>?)?.map((dynamic e) => BillScanLineModel.fromJson(Map<String, dynamic>.from(e as Map))).toList() ?? const [],
        mimeType: json['mime_type'] as String? ?? "",
        supplierName: json['supplier_name'] as String? ?? "",
        totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0.0,
        wrote: json['wrote'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'bill_date': billDate,
        'bill_number': billNumber,
        'line_count': lineCount,
        'lines': lines.map((e) => e.toJson()).toList(),
        'mime_type': mimeType,
        'supplier_name': supplierName,
        'total_amount': totalAmount,
        'wrote': wrote,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'bill_date',
    'bill_number',
    'line_count',
    'lines',
    'mime_type',
    'supplier_name',
    'total_amount',
    'wrote',
  ];
}

/// `ChatMessage` from the API contract.
class ChatMessage {
  final String content;
  final String role;

  const ChatMessage({
    required this.content,
    required this.role,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        content: json['content'] as String,
        role: json['role'] as String,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'content': content,
        'role': role,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'content',
    'role',
  ];
}

/// `GuardrailValidationRequest` from the API contract.
class GuardrailValidationRequest {
  final String actionType;
  final String? barcode;
  final Map<String, dynamic> payload;

  const GuardrailValidationRequest({
    required this.actionType,
    this.barcode,
    required this.payload,
  });

  factory GuardrailValidationRequest.fromJson(Map<String, dynamic> json) => GuardrailValidationRequest(
        actionType: json['action_type'] as String,
        barcode: json['barcode'] as String?,
        payload: (json['payload'] == null ? null : Map<String, dynamic>.from(json['payload'] as Map)) ?? const {},
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'action_type': actionType,
        'barcode': barcode,
        'payload': payload,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'action_type',
    'barcode',
    'payload',
  ];
}

/// `InventorySyncRequest` from the API contract.
class InventorySyncRequest {
  final List<Map<String, dynamic>> products;

  const InventorySyncRequest({
    required this.products,
  });

  factory InventorySyncRequest.fromJson(Map<String, dynamic> json) => InventorySyncRequest(
        products: (json['products'] as List<dynamic>?)?.map((dynamic e) => Map<String, dynamic>.from(e as Map)).toList() ?? const [],
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'products': products,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'products',
  ];
}

/// `POApprovalRequest` from the API contract.
class POApprovalRequest {
  final String poId;

  const POApprovalRequest({
    required this.poId,
  });

  factory POApprovalRequest.fromJson(Map<String, dynamic> json) => POApprovalRequest(
        poId: json['po_id'] as String,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'po_id': poId,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'po_id',
  ];
}

/// `ProductIngestItem` from the API contract.
class ProductIngestItem {
  final String barcode;
  final String category;
  final double costPrice;
  final int leadTimeDays;
  final int minThreshold;
  final String name;
  final double salesVelocity;
  final double sellingPrice;
  final int stock;

  const ProductIngestItem({
    required this.barcode,
    this.category = "General",
    this.costPrice = 0.0,
    this.leadTimeDays = 3,
    this.minThreshold = 10,
    required this.name,
    this.salesVelocity = 0.0,
    this.sellingPrice = 0.0,
    required this.stock,
  });

  factory ProductIngestItem.fromJson(Map<String, dynamic> json) => ProductIngestItem(
        barcode: json['barcode'] as String,
        category: json['category'] as String? ?? "General",
        costPrice: (json['cost_price'] as num?)?.toDouble() ?? 0.0,
        leadTimeDays: json['lead_time_days'] as int? ?? 3,
        minThreshold: json['min_threshold'] as int? ?? 10,
        name: json['name'] as String,
        salesVelocity: (json['sales_velocity'] as num?)?.toDouble() ?? 0.0,
        sellingPrice: (json['selling_price'] as num?)?.toDouble() ?? 0.0,
        stock: json['stock'] as int,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'barcode': barcode,
        'category': category,
        'cost_price': costPrice,
        'lead_time_days': leadTimeDays,
        'min_threshold': minThreshold,
        'name': name,
        'sales_velocity': salesVelocity,
        'selling_price': sellingPrice,
        'stock': stock,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'barcode',
    'category',
    'cost_price',
    'lead_time_days',
    'min_threshold',
    'name',
    'sales_velocity',
    'selling_price',
    'stock',
  ];
}

/// `ProductIngestRequest` from the API contract.
class ProductIngestRequest {
  final List<ProductIngestItem> products;

  const ProductIngestRequest({
    required this.products,
  });

  factory ProductIngestRequest.fromJson(Map<String, dynamic> json) => ProductIngestRequest(
        products: (json['products'] as List<dynamic>?)?.map((dynamic e) => ProductIngestItem.fromJson(Map<String, dynamic>.from(e as Map))).toList() ?? const [],
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'products': products.map((e) => e.toJson()).toList(),
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'products',
  ];
}

/// `QueryRequest` from the API contract.
class QueryRequest {
  final String? actionId;
  final List<String>? alternatives;
  final String businessType;
  final bool clientActions;
  final String companyId;
  final String? context;
  final List<ChatMessage>? history;
  final String question;
  final String? sessionId;
  final bool spoken;
  final String? userName;

  const QueryRequest({
    this.actionId,
    this.alternatives,
    this.businessType = "retail_store",
    this.clientActions = false,
    this.companyId = "default",
    this.context,
    this.history,
    required this.question,
    this.sessionId,
    this.spoken = false,
    this.userName,
  });

  factory QueryRequest.fromJson(Map<String, dynamic> json) => QueryRequest(
        actionId: json['action_id'] as String?,
        alternatives: (json['alternatives'] as List<dynamic>?)?.map((dynamic e) => (e as String)).toList(),
        businessType: json['business_type'] as String? ?? "retail_store",
        clientActions: json['client_actions'] as bool? ?? false,
        companyId: json['company_id'] as String? ?? "default",
        context: json['context'] as String?,
        history: (json['history'] as List<dynamic>?)?.map((dynamic e) => ChatMessage.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        question: json['question'] as String,
        sessionId: json['session_id'] as String?,
        spoken: json['spoken'] as bool? ?? false,
        userName: json['user_name'] as String?,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'action_id': actionId,
        'alternatives': alternatives,
        'business_type': businessType,
        'client_actions': clientActions,
        'company_id': companyId,
        'context': context,
        'history': history?.map((e) => e.toJson()).toList(),
        'question': question,
        'session_id': sessionId,
        'spoken': spoken,
        'user_name': userName,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'action_id',
    'alternatives',
    'business_type',
    'client_actions',
    'company_id',
    'context',
    'history',
    'question',
    'session_id',
    'spoken',
    'user_name',
  ];
}

/// `QueryResponse` from the API contract.
class QueryResponse {
  final List<Map<String, dynamic>>? actions;
  final Map<String, dynamic>? analyticsData;
  final String answer;
  final String? answeredBy;
  final List<Map<String, dynamic>>? clarificationOptions;
  final Map<String, dynamic>? evidence;
  final List<Map<String, dynamic>> executedActions;
  final bool? expectsReply;
  final String intent;
  final List<Map<String, dynamic>>? items;
  final int? latencyMs;
  final String? nudge;
  final Map<String, dynamic>? pendingAction;
  final String responseKind;
  final int retries;
  final List<Map<String, dynamic>>? sections;
  final Map<String, dynamic>? speech;
  final List<Map<String, dynamic>>? suggestions;
  final List<Map<String, dynamic>>? trace;
  final List<Map<String, dynamic>>? updatedCatalog;
  final Map<String, dynamic>? visual;

  const QueryResponse({
    this.actions,
    this.analyticsData,
    required this.answer,
    this.answeredBy,
    this.clarificationOptions,
    this.evidence,
    this.executedActions = const [],
    this.expectsReply,
    this.intent = "KNOWLEDGE",
    this.items,
    this.latencyMs,
    this.nudge,
    this.pendingAction,
    this.responseKind = "prose",
    this.retries = 0,
    this.sections,
    this.speech,
    this.suggestions,
    this.trace,
    this.updatedCatalog,
    this.visual,
  });

  factory QueryResponse.fromJson(Map<String, dynamic> json) => QueryResponse(
        actions: (json['actions'] as List<dynamic>?)?.map((dynamic e) => Map<String, dynamic>.from(e as Map)).toList(),
        analyticsData: json['analytics_data'] == null ? null : Map<String, dynamic>.from(json['analytics_data'] as Map),
        answer: json['answer'] as String,
        answeredBy: json['answered_by'] as String?,
        clarificationOptions: (json['clarification_options'] as List<dynamic>?)?.map((dynamic e) => Map<String, dynamic>.from(e as Map)).toList(),
        evidence: json['evidence'] == null ? null : Map<String, dynamic>.from(json['evidence'] as Map),
        executedActions: (json['executed_actions'] as List<dynamic>?)?.map((dynamic e) => Map<String, dynamic>.from(e as Map)).toList() ?? const [],
        expectsReply: json['expects_reply'] as bool?,
        intent: json['intent'] as String? ?? "KNOWLEDGE",
        items: (json['items'] as List<dynamic>?)?.map((dynamic e) => Map<String, dynamic>.from(e as Map)).toList(),
        latencyMs: json['latency_ms'] as int?,
        nudge: json['nudge'] as String?,
        pendingAction: json['pending_action'] == null ? null : Map<String, dynamic>.from(json['pending_action'] as Map),
        responseKind: json['response_kind'] as String? ?? "prose",
        retries: json['retries'] as int? ?? 0,
        sections: (json['sections'] as List<dynamic>?)?.map((dynamic e) => Map<String, dynamic>.from(e as Map)).toList(),
        speech: json['speech'] == null ? null : Map<String, dynamic>.from(json['speech'] as Map),
        suggestions: (json['suggestions'] as List<dynamic>?)?.map((dynamic e) => Map<String, dynamic>.from(e as Map)).toList(),
        trace: (json['trace'] as List<dynamic>?)?.map((dynamic e) => Map<String, dynamic>.from(e as Map)).toList(),
        updatedCatalog: (json['updated_catalog'] as List<dynamic>?)?.map((dynamic e) => Map<String, dynamic>.from(e as Map)).toList(),
        visual: json['visual'] == null ? null : Map<String, dynamic>.from(json['visual'] as Map),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'actions': actions,
        'analytics_data': analyticsData,
        'answer': answer,
        'answered_by': answeredBy,
        'clarification_options': clarificationOptions,
        'evidence': evidence,
        'executed_actions': executedActions,
        'expects_reply': expectsReply,
        'intent': intent,
        'items': items,
        'latency_ms': latencyMs,
        'nudge': nudge,
        'pending_action': pendingAction,
        'response_kind': responseKind,
        'retries': retries,
        'sections': sections,
        'speech': speech,
        'suggestions': suggestions,
        'trace': trace,
        'updated_catalog': updatedCatalog,
        'visual': visual,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'actions',
    'analytics_data',
    'answer',
    'answered_by',
    'clarification_options',
    'evidence',
    'executed_actions',
    'expects_reply',
    'intent',
    'items',
    'latency_ms',
    'nudge',
    'pending_action',
    'response_kind',
    'retries',
    'sections',
    'speech',
    'suggestions',
    'trace',
    'updated_catalog',
    'visual',
  ];
}

/// `ScannedGstModel` from the API contract.
class ScannedGstModel {
  final String hsn;
  final String label;
  final double? rate;

  const ScannedGstModel({
    required this.hsn,
    this.label = "",
    this.rate,
  });

  factory ScannedGstModel.fromJson(Map<String, dynamic> json) => ScannedGstModel(
        hsn: json['hsn'] as String,
        label: json['label'] as String? ?? "",
        rate: (json['rate'] as num?)?.toDouble(),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'hsn': hsn,
        'label': label,
        'rate': rate,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'hsn',
    'label',
    'rate',
  ];
}

/// `ScannedProductModel` from the API contract.
class ScannedProductModel {
  final String barcode;
  final List<double>? box;
  final String brand;
  final String category;
  final double? cost;
  final bool costSure;
  final ScannedGstModel? gst;
  final double? mrp;
  final String mrpText;
  final String name;
  final bool nameClear;
  final int photo;
  final double? price;
  final bool priceSure;
  final int? quantity;
  final bool quantitySure;
  final String said;
  final String size;
  final String unit;
  final int visible;

  const ScannedProductModel({
    this.barcode = "",
    this.box,
    this.brand = "",
    this.category = "",
    this.cost,
    this.costSure = false,
    this.gst,
    this.mrp,
    this.mrpText = "",
    required this.name,
    this.nameClear = false,
    this.photo = -1,
    this.price,
    this.priceSure = false,
    this.quantity,
    this.quantitySure = false,
    this.said = "",
    this.size = "",
    this.unit = "",
    this.visible = 0,
  });

  factory ScannedProductModel.fromJson(Map<String, dynamic> json) => ScannedProductModel(
        barcode: json['barcode'] as String? ?? "",
        box: (json['box'] as List<dynamic>?)?.map((dynamic e) => (e as double)).toList(),
        brand: json['brand'] as String? ?? "",
        category: json['category'] as String? ?? "",
        cost: (json['cost'] as num?)?.toDouble(),
        costSure: json['cost_sure'] as bool? ?? false,
        gst: json['gst'] == null ? null : ScannedGstModel.fromJson(Map<String, dynamic>.from(json['gst'] as Map)),
        mrp: (json['mrp'] as num?)?.toDouble(),
        mrpText: json['mrp_text'] as String? ?? "",
        name: json['name'] as String,
        nameClear: json['name_clear'] as bool? ?? false,
        photo: json['photo'] as int? ?? -1,
        price: (json['price'] as num?)?.toDouble(),
        priceSure: json['price_sure'] as bool? ?? false,
        quantity: json['quantity'] as int?,
        quantitySure: json['quantity_sure'] as bool? ?? false,
        said: json['said'] as String? ?? "",
        size: json['size'] as String? ?? "",
        unit: json['unit'] as String? ?? "",
        visible: json['visible'] as int? ?? 0,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'barcode': barcode,
        'box': box,
        'brand': brand,
        'category': category,
        'cost': cost,
        'cost_sure': costSure,
        'gst': gst?.toJson(),
        'mrp': mrp,
        'mrp_text': mrpText,
        'name': name,
        'name_clear': nameClear,
        'photo': photo,
        'price': price,
        'price_sure': priceSure,
        'quantity': quantity,
        'quantity_sure': quantitySure,
        'said': said,
        'size': size,
        'unit': unit,
        'visible': visible,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'barcode',
    'box',
    'brand',
    'category',
    'cost',
    'cost_sure',
    'gst',
    'mrp',
    'mrp_text',
    'name',
    'name_clear',
    'photo',
    'price',
    'price_sure',
    'quantity',
    'quantity_sure',
    'said',
    'size',
    'unit',
    'visible',
  ];
}

/// One setting and what it should be: a switch, a number, words or names.
class SetupChangeModel {
  final String id;
  final dynamic value;

  const SetupChangeModel({
    required this.id,
    this.value,
  });

  factory SetupChangeModel.fromJson(Map<String, dynamic> json) => SetupChangeModel(
        id: json['id'] as String,
        value: json['value'],
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'value': value,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'id',
    'value',
  ];
}

/// `SetupChatRequest` from the API contract.
class SetupChatRequest {
  final String? asking;
  final List<SetupChatTurn>? history;
  final String message;
  final List<String>? on;
  final Map<String, dynamic>? settings;

  const SetupChatRequest({
    this.asking,
    this.history,
    required this.message,
    this.on,
    this.settings,
  });

  factory SetupChatRequest.fromJson(Map<String, dynamic> json) => SetupChatRequest(
        asking: json['asking'] as String?,
        history: (json['history'] as List<dynamic>?)?.map((dynamic e) => SetupChatTurn.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        message: json['message'] as String,
        on: (json['on'] as List<dynamic>?)?.map((dynamic e) => (e as String)).toList(),
        settings: json['settings'] == null ? null : Map<String, dynamic>.from(json['settings'] as Map),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'asking': asking,
        'history': history?.map((e) => e.toJson()).toList(),
        'message': message,
        'on': on,
        'settings': settings,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'asking',
    'history',
    'message',
    'on',
    'settings',
  ];
}

/// `SetupChatResponse` from the API contract.
class SetupChatResponse {
  final dynamic answer;
  final List<SetupChangeModel> changes;
  final List<SetupChangeModel>? maybe;
  final bool none;
  final String reply;
  final List<String> show;

  const SetupChatResponse({
    this.answer,
    required this.changes,
    this.maybe,
    this.none = false,
    this.reply = "",
    required this.show,
  });

  factory SetupChatResponse.fromJson(Map<String, dynamic> json) => SetupChatResponse(
        answer: json['answer'],
        changes: (json['changes'] as List<dynamic>?)?.map((dynamic e) => SetupChangeModel.fromJson(Map<String, dynamic>.from(e as Map))).toList() ?? const [],
        maybe: (json['maybe'] as List<dynamic>?)?.map((dynamic e) => SetupChangeModel.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        none: json['none'] as bool? ?? false,
        reply: json['reply'] as String? ?? "",
        show: (json['show'] as List<dynamic>?)?.map((dynamic e) => (e as String)).toList() ?? const [],
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'answer': answer,
        'changes': changes.map((e) => e.toJson()).toList(),
        'maybe': maybe?.map((e) => e.toJson()).toList(),
        'none': none,
        'reply': reply,
        'show': show,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'answer',
    'changes',
    'maybe',
    'none',
    'reply',
    'show',
  ];
}

/// `SetupChatTurn` from the API contract.
class SetupChatTurn {
  final bool mine;
  final String text;

  const SetupChatTurn({
    this.mine = false,
    this.text = "",
  });

  factory SetupChatTurn.fromJson(Map<String, dynamic> json) => SetupChatTurn(
        mine: json['mine'] as bool? ?? false,
        text: json['text'] as String? ?? "",
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'mine': mine,
        'text': text,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'mine',
    'text',
  ];
}

/// `SetupDetailsModel` from the API contract.
class SetupDetailsModel {
  final String address;
  final String businessName;
  final String email;
  final String gstin;
  final String ownerName;
  final String phone;
  final String state;
  final String upiId;

  const SetupDetailsModel({
    this.address = "",
    this.businessName = "",
    this.email = "",
    this.gstin = "",
    this.ownerName = "",
    this.phone = "",
    this.state = "",
    this.upiId = "",
  });

  factory SetupDetailsModel.fromJson(Map<String, dynamic> json) => SetupDetailsModel(
        address: json['address'] as String? ?? "",
        businessName: json['business_name'] as String? ?? "",
        email: json['email'] as String? ?? "",
        gstin: json['gstin'] as String? ?? "",
        ownerName: json['owner_name'] as String? ?? "",
        phone: json['phone'] as String? ?? "",
        state: json['state'] as String? ?? "",
        upiId: json['upi_id'] as String? ?? "",
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'address': address,
        'business_name': businessName,
        'email': email,
        'gstin': gstin,
        'owner_name': ownerName,
        'phone': phone,
        'state': state,
        'upi_id': upiId,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'address',
    'business_name',
    'email',
    'gstin',
    'owner_name',
    'phone',
    'state',
    'upi_id',
  ];
}

/// `SetupItemModel` from the API contract.
class SetupItemModel {
  final String category;
  final double? cost;
  final String name;
  final double? price;
  final int? quantity;
  final String unit;

  const SetupItemModel({
    this.category = "",
    this.cost,
    required this.name,
    this.price,
    this.quantity,
    this.unit = "",
  });

  factory SetupItemModel.fromJson(Map<String, dynamic> json) => SetupItemModel(
        category: json['category'] as String? ?? "",
        cost: (json['cost'] as num?)?.toDouble(),
        name: json['name'] as String,
        price: (json['price'] as num?)?.toDouble(),
        quantity: json['quantity'] as int?,
        unit: json['unit'] as String? ?? "",
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'category': category,
        'cost': cost,
        'name': name,
        'price': price,
        'quantity': quantity,
        'unit': unit,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'category',
    'cost',
    'name',
    'price',
    'quantity',
    'unit',
  ];
}

/// `SetupPlanRequest` from the API contract.
class SetupPlanRequest {
  final String businessName;
  final String description;

  const SetupPlanRequest({
    this.businessName = "",
    required this.description,
  });

  factory SetupPlanRequest.fromJson(Map<String, dynamic> json) => SetupPlanRequest(
        businessName: json['business_name'] as String? ?? "",
        description: json['description'] as String,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'business_name': businessName,
        'description': description,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'business_name',
    'description',
  ];
}

/// `SetupPlanResponse` from the API contract.
class SetupPlanResponse {
  final List<String> brands;
  final String businessLabel;
  final String businessType;
  final List<String> categories;
  final SetupDetailsModel details;
  final List<SetupItemModel> items;
  final List<String> locations;
  final List<String> needs;
  final List<SetupChangeModel>? settings;
  final List<String> sizes;
  final String summary;
  final double? taxRate;
  final List<String> units;
  final List<String> unsure;

  const SetupPlanResponse({
    required this.brands,
    this.businessLabel = "",
    required this.businessType,
    required this.categories,
    required this.details,
    required this.items,
    required this.locations,
    required this.needs,
    this.settings,
    required this.sizes,
    this.summary = "",
    this.taxRate,
    required this.units,
    required this.unsure,
  });

  factory SetupPlanResponse.fromJson(Map<String, dynamic> json) => SetupPlanResponse(
        brands: (json['brands'] as List<dynamic>?)?.map((dynamic e) => (e as String)).toList() ?? const [],
        businessLabel: json['business_label'] as String? ?? "",
        businessType: json['business_type'] as String,
        categories: (json['categories'] as List<dynamic>?)?.map((dynamic e) => (e as String)).toList() ?? const [],
        details: SetupDetailsModel.fromJson(Map<String, dynamic>.from(json['details'] as Map)),
        items: (json['items'] as List<dynamic>?)?.map((dynamic e) => SetupItemModel.fromJson(Map<String, dynamic>.from(e as Map))).toList() ?? const [],
        locations: (json['locations'] as List<dynamic>?)?.map((dynamic e) => (e as String)).toList() ?? const [],
        needs: (json['needs'] as List<dynamic>?)?.map((dynamic e) => (e as String)).toList() ?? const [],
        settings: (json['settings'] as List<dynamic>?)?.map((dynamic e) => SetupChangeModel.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        sizes: (json['sizes'] as List<dynamic>?)?.map((dynamic e) => (e as String)).toList() ?? const [],
        summary: json['summary'] as String? ?? "",
        taxRate: (json['tax_rate'] as num?)?.toDouble(),
        units: (json['units'] as List<dynamic>?)?.map((dynamic e) => (e as String)).toList() ?? const [],
        unsure: (json['unsure'] as List<dynamic>?)?.map((dynamic e) => (e as String)).toList() ?? const [],
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'brands': brands,
        'business_label': businessLabel,
        'business_type': businessType,
        'categories': categories,
        'details': details.toJson(),
        'items': items.map((e) => e.toJson()).toList(),
        'locations': locations,
        'needs': needs,
        'settings': settings?.map((e) => e.toJson()).toList(),
        'sizes': sizes,
        'summary': summary,
        'tax_rate': taxRate,
        'units': units,
        'unsure': unsure,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'brands',
    'business_label',
    'business_type',
    'categories',
    'details',
    'items',
    'locations',
    'needs',
    'settings',
    'sizes',
    'summary',
    'tax_rate',
    'units',
    'unsure',
  ];
}

/// `ShopScanAllowanceResponse` from the API contract.
class ShopScanAllowanceResponse {
  final int monthlyPhotos;
  final int photosLeft;

  const ShopScanAllowanceResponse({
    this.monthlyPhotos = 0,
    this.photosLeft = 0,
  });

  factory ShopScanAllowanceResponse.fromJson(Map<String, dynamic> json) => ShopScanAllowanceResponse(
        monthlyPhotos: json['monthly_photos'] as int? ?? 0,
        photosLeft: json['photos_left'] as int? ?? 0,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'monthly_photos': monthlyPhotos,
        'photos_left': photosLeft,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'monthly_photos',
    'photos_left',
  ];
}

/// `ShopScanResponse` from the API contract.
class ShopScanResponse {
  final String heard;
  final List<ScannedProductModel> items;
  final int monthlyPhotos;
  final int photosLeft;
  final String problem;

  const ShopScanResponse({
    this.heard = "",
    this.items = const [],
    this.monthlyPhotos = 0,
    this.photosLeft = 0,
    this.problem = "",
  });

  factory ShopScanResponse.fromJson(Map<String, dynamic> json) => ShopScanResponse(
        heard: json['heard'] as String? ?? "",
        items: (json['items'] as List<dynamic>?)?.map((dynamic e) => ScannedProductModel.fromJson(Map<String, dynamic>.from(e as Map))).toList() ?? const [],
        monthlyPhotos: json['monthly_photos'] as int? ?? 0,
        photosLeft: json['photos_left'] as int? ?? 0,
        problem: json['problem'] as String? ?? "",
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'heard': heard,
        'items': items.map((e) => e.toJson()).toList(),
        'monthly_photos': monthlyPhotos,
        'photos_left': photosLeft,
        'problem': problem,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'heard',
    'items',
    'monthly_photos',
    'photos_left',
    'problem',
  ];
}

/// `SpeakRequest` from the API contract.
class SpeakRequest {
  final String lang;
  final String text;

  const SpeakRequest({
    this.lang = "hi-IN",
    required this.text,
  });

  factory SpeakRequest.fromJson(Map<String, dynamic> json) => SpeakRequest(
        lang: json['lang'] as String? ?? "hi-IN",
        text: json['text'] as String,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'lang': lang,
        'text': text,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'lang',
    'text',
  ];
}

/// `SwarmEventRequest` from the API contract.
class SwarmEventRequest {
  final String eventName;
  final Map<String, dynamic> payload;

  const SwarmEventRequest({
    required this.eventName,
    this.payload = const {},
  });

  factory SwarmEventRequest.fromJson(Map<String, dynamic> json) => SwarmEventRequest(
        eventName: json['event_name'] as String,
        payload: (json['payload'] == null ? null : Map<String, dynamic>.from(json['payload'] as Map)) ?? const {},
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'event_name': eventName,
        'payload': payload,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'event_name',
    'payload',
  ];
}

/// `SwarmQueryRequest` from the API contract.
class SwarmQueryRequest {
  final String query;

  const SwarmQueryRequest({
    required this.query,
  });

  factory SwarmQueryRequest.fromJson(Map<String, dynamic> json) => SwarmQueryRequest(
        query: json['query'] as String,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'query': query,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'query',
  ];
}

/// `VisualAuditItem` from the API contract.
class VisualAuditItem {
  final int count;
  final String name;

  const VisualAuditItem({
    required this.count,
    required this.name,
  });

  factory VisualAuditItem.fromJson(Map<String, dynamic> json) => VisualAuditItem(
        count: json['count'] as int,
        name: json['name'] as String,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'count': count,
        'name': name,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'count',
    'name',
  ];
}

/// `VisualAuditRequest` from the API contract.
class VisualAuditRequest {
  final List<VisualAuditItem> detectedItems;

  const VisualAuditRequest({
    required this.detectedItems,
  });

  factory VisualAuditRequest.fromJson(Map<String, dynamic> json) => VisualAuditRequest(
        detectedItems: (json['detected_items'] as List<dynamic>?)?.map((dynamic e) => VisualAuditItem.fromJson(Map<String, dynamic>.from(e as Map))).toList() ?? const [],
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'detected_items': detectedItems.map((e) => e.toJson()).toList(),
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'detected_items',
  ];
}

/// `VoiceCommandRequest` from the API contract.
class VoiceCommandRequest {
  final String speechText;

  const VoiceCommandRequest({
    required this.speechText,
  });

  factory VoiceCommandRequest.fromJson(Map<String, dynamic> json) => VoiceCommandRequest(
        speechText: json['speech_text'] as String,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'speech_text': speechText,
      };

  /// Every wire key this model reads, so a contract test can
  /// assert the hand-written parser reads the same ones.
  static const List<String> wireKeys = <String>[
    'speech_text',
  ];
}
