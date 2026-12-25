import 'dart:async';
import 'package:flutter/material.dart';
import '../models/vendor_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/error_helpers.dart';
import '../utils/validators.dart';
import '../services/database_service.dart';
import '../services/unsent_changes.dart';

class VendorProvider extends ChangeNotifier {
  final DatabaseService _databaseService = DatabaseService();

  List<VendorModel> _vendors = [];
  bool _isLoading = false;
  String? _errorMessage;
  StreamSubscription? _vendorsSubscription;

  List<VendorModel> get vendors => _vendors;
  List<VendorModel> get activeVendors =>
      _vendors.where((v) => v.isActive).toList();
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  bool _validateVendorPhone(String phone) {
    final validationError = validateRequiredPhone(phone);
    if (validationError != null) {
      _errorMessage = validationError;
      notifyListeners();
      return false;
    }
    return true;
  }

  VendorModel? getVendorById(String id) {
    for (final v in _vendors) {
      if (v.id == id) return v;
    }
    return null;
  }

  Map<String, VendorModel> getVendorIdMap() {
    final map = <String, VendorModel>{};
    for (var vendor in _vendors) {
      map[vendor.id] = vendor;
    }
    return map;
  }

  Map<String, VendorModel> getVendorNameMap() {
    final map = <String, VendorModel>{};
    for (var vendor in _vendors) {
      map[vendor.name.toLowerCase()] = vendor;
    }
    return map;
  }

  Future<Map<String, VendorModel>> fetchVendorNameMap() async {
    try {
      final vendors = await _databaseService.getVendorsOnce();
      _vendors = vendors;
      notifyListeners();
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not load suppliers.');
      notifyListeners();
    }
    return getVendorNameMap();
  }

  void reset() {
    _vendorsSubscription?.cancel();
    _vendorsSubscription = null;
    _vendors = [];
    _isLoading = false;
    _errorMessage = null;
    notifyListeners();
  }

  void initialize({required String companyId}) {
    _databaseService.setCompanyId(companyId);
    _vendorsSubscription?.cancel();
    _isLoading = true;
    _vendorsSubscription = _databaseService.getVendors().listen(
      (vendors) {
        _vendors = vendors;
        _isLoading = false;
        notifyListeners();
      },
      onError: (error) {
        _errorMessage = friendlyError(
          error,
          fallback: 'Could not load suppliers.',
        );
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  Future<VendorModel?> addVendor(VendorModel vendor) async {
    if (_isLoading) return null;
    if (!_validateVendorPhone(vendor.phone)) return null;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final newId = await _databaseService.addVendor(vendor);
      _isLoading = false;
      notifyListeners();
      return vendor.copyWith(id: newId);
    } catch (e) {
      _errorMessage = friendlyError(
        e,
        fallback: 'Could not save the supplier.',
      );
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  /// Writes down somebody who came and is on no list yet. Their number and the
  /// rest can follow on their own page.
  VendorModel addByName(
    String name, {
    required String userId,
    required String userName,
  }) {
    final now = DateTime.now();
    final vendor = _databaseService.addVendorByName(
      VendorModel(
        id: '',
        name: name.trim(),
        createdAt: now,
        updatedAt: now,
        createdBy: userId,
        createdByName: userName,
      ),
    );
    _vendors = [..._vendors, vendor];
    notifyListeners();
    return vendor;
  }

  Future<bool> updateVendor(VendorModel vendor) async {
    if (_isLoading) return false;
    if (!_validateVendorPhone(vendor.phone)) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _databaseService.updateVendor(vendor);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(
        e,
        fallback: 'Could not save the supplier.',
      );
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Into the lists again, or out of them.
  Future<bool> setHidden(String id, {required bool hidden}) async {
    _errorMessage = null;
    return UnsentChanges.instance.keep(() async {
      try {
        await _databaseService.setVendorHidden(id, hidden: hidden);
        return true;
      } catch (e) {
        _errorMessage = friendlyError(e, fallback: 'This could not be saved.');
        notifyListeners();
        return false;
      }
    }());
  }

  Future<bool> deleteVendor(String vendorId) async {
    if (_isLoading) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _databaseService.deleteVendor(vendorId);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(
        e,
        fallback: 'Could not save the supplier.',
      );
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Update vendor and propagate name change to products, transactions,
  /// purchase orders, and returns when the name has changed.
  Future<bool> updateVendorAndPropagate(
    VendorModel vendor, {
    String? oldName,
  }) async {
    final success = await updateVendor(vendor);
    if (!success) return false;
    if (oldName != null && oldName != vendor.name) {
      try {
        await _databaseService.propagateVendorRename(
          vendorId: vendor.id,
          newName: vendor.name,
        );
      } catch (_) {
        // Vendor doc was updated; propagation failure is non-fatal.
      }
    }
    return true;
  }

  List<MapEntry<String, int>> vendorsByTransactionVolume(
    List<StockTransactionModel> allTransactions,
  ) {
    final map = <String, int>{};
    for (final t in allTransactions) {
      if (t.vendorId.isNotEmpty) {
        final name = t.vendorName.isNotEmpty ? t.vendorName : t.vendorId;
        map[name] = (map[name] ?? 0) + 1;
      }
    }
    final sorted = map.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted;
  }

  double weightedAverageCost(
    String productId,
    List<StockTransactionModel> allTransactions,
    Map<String, double> vendorPrices,
  ) {
    final stockIns = allTransactions
        .where(
          (t) =>
              t.productId == productId &&
              t.type == TransactionType.stockIn &&
              t.vendorId.isNotEmpty,
        )
        .toList();

    if (stockIns.isEmpty || vendorPrices.isEmpty) return 0;

    double totalCost = 0;
    int totalQty = 0;
    for (final t in stockIns) {
      final price = vendorPrices[t.vendorId] ?? 0;
      if (price > 0) {
        totalCost += price * t.quantity;
        totalQty += t.quantity;
      }
    }
    return totalQty > 0 ? totalCost / totalQty : 0;
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _vendorsSubscription?.cancel();
    super.dispose();
  }
}
