import 'dart:async';
import 'package:flutter/material.dart';
import '../models/customer_model.dart';
import '../utils/error_helpers.dart';
import '../utils/validators.dart';
import '../services/database_service.dart';
import '../services/unsent_changes.dart';

class CustomerProvider extends ChangeNotifier {
  final DatabaseService _databaseService = DatabaseService();

  List<CustomerModel> _customers = [];
  bool _isLoading = false;
  String? _errorMessage;
  StreamSubscription? _customersSubscription;

  List<CustomerModel> get customers => _customers;
  List<CustomerModel> get activeCustomers =>
      _customers.where((c) => c.isActive).toList();

  /// Whom one may choose from while [typed] stands in the search. Nobody who is
  /// hidden, until somebody looks for them: not found, they were written down a
  /// second time, and their khata was split in two.
  List<CustomerModel> toChoose(String typed) => typed.trim().isEmpty
      ? activeCustomers
      : [
          ...activeCustomers,
          for (final c in customers)
            if (!c.isActive) c,
        ];

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  bool _phoneIsFine(String phone) {
    final problem = validatePhone(phone);
    if (problem == null) return true;
    _errorMessage = problem;
    notifyListeners();
    return false;
  }

  CustomerModel? getCustomerById(String id) {
    for (final c in _customers) {
      if (c.id == id) return c;
    }
    return null;
  }

  void initialize({required String companyId}) {
    _databaseService.setCompanyId(companyId);
    _customersSubscription?.cancel();
    _isLoading = true;
    _customersSubscription = _databaseService.getCustomers().listen(
      (customers) {
        _customers = customers;
        _isLoading = false;
        notifyListeners();
      },
      onError: (error) {
        _errorMessage = friendlyError(
          error,
          fallback: 'Could not load customers.',
        );
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  void reset() {
    _customersSubscription?.cancel();
    _customersSubscription = null;
    _customers = [];
    _isLoading = false;
    _errorMessage = null;
    notifyListeners();
  }

  /// The customer with their id, or null when it was refused. Without internet it
  /// is kept here and sent later: nobody waits at the counter for it.
  Future<CustomerModel?> addCustomer(CustomerModel customer) async {
    if (!_phoneIsFine(customer.phone)) return null;
    final added = customer.copyWith(id: _databaseService.newCustomerId());
    final kept = await _keep(
      _databaseService.addCustomer(added),
      problem: 'Could not add customer.',
    );
    return kept ? added : null;
  }

  Future<bool> updateCustomer(CustomerModel customer) async {
    if (!_phoneIsFine(customer.phone)) return false;
    return _keep(
      _databaseService.updateCustomer(customer),
      problem: 'Could not update customer.',
    );
  }

  /// Into the lists again, or out of them.
  Future<bool> setHidden(String id, {required bool hidden}) => _keep(
    _databaseService.setCustomerHidden(id, hidden: hidden),
    problem: 'This could not be saved.',
  );

  Future<bool> _keep(Future<Object?> save, {required String problem}) {
    _errorMessage = null;
    return UnsentChanges.instance.keep(() async {
      try {
        await save;
        return true;
      } catch (e) {
        _errorMessage = friendlyError(e, fallback: problem);
        notifyListeners();
        return false;
      }
    }());
  }

  /// Saves what is agreed about paying later, and nothing else: it can be done by
  /// somebody who may not change customers, and for one without a phone.
  Future<bool> saveUdhaar(
    String id, {
    required double limit,
    required int termDays,
    required int payDay,
    required bool stopped,
  }) async {
    _errorMessage = null;
    try {
      await _databaseService.updateCustomerCredit(
        id,
        creditLimit: limit,
        creditHold: stopped,
        paymentTermDays: termDays,
        payDay: payDay,
      );
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'This could not be saved.');
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteCustomer(String id) async {
    if (_isLoading) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _databaseService.deleteCustomer(id);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not delete customer.');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _customersSubscription?.cancel();
    super.dispose();
  }
}
