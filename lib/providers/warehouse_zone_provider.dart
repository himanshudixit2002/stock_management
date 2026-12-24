import 'dart:async';
import 'package:flutter/material.dart';
import '../models/warehouse_zone_model.dart';
import '../services/database_service.dart';
import '../utils/error_helpers.dart';

class WarehouseZoneProvider extends ChangeNotifier {
  WarehouseZoneProvider({DatabaseService? databaseService})
    : _databaseService = databaseService ?? DatabaseService();

  final DatabaseService _databaseService;

  List<WarehouseZoneModel> _zones = [];
  String _companyId = '';
  bool _hasLoaded = false;
  bool _isLoading = false;
  String? _errorMessage;
  String? _loadError;
  StreamSubscription? _zonesSubscription;

  List<WarehouseZoneModel> get zones => _zones;
  bool get isLoading => _isLoading;

  /// The zones have arrived at least once, also when there are none.
  bool get hasLoaded => _hasLoaded;
  String? get errorMessage => _errorMessage;

  /// Why the list did not arrive. Apart from [errorMessage], which also tells
  /// that a zone could not be saved: then there is nothing to load again.
  String? get loadError => _loadError;

  List<WarehouseZoneModel> getZonesByLocation(String locationName) {
    return _zones
        .where(
          (z) => z.locationName.toLowerCase() == locationName.toLowerCase(),
        )
        .toList();
  }

  void reset() {
    _zonesSubscription?.cancel();
    _zonesSubscription = null;
    _zones = [];
    _hasLoaded = false;
    _isLoading = false;
    _errorMessage = null;
    _loadError = null;
    notifyListeners();
  }

  /// Starts listening the first time a page shows this list. Nothing did: the
  /// page waited for a pull that an empty list does not take.
  void open(String companyId) {
    if (companyId.isEmpty) return;
    if (_zonesSubscription != null && _companyId == companyId) return;
    initialize(companyId: companyId);
  }

  void initialize({required String companyId}) {
    _companyId = companyId;
    _databaseService.setCompanyId(companyId);
    _zonesSubscription?.cancel();
    _isLoading = true;
    _errorMessage = null;
    _loadError = null;
    notifyListeners();

    _zonesSubscription = _databaseService.getWarehouseZones().listen(
      (zones) {
        _zones = zones;
        _hasLoaded = true;
        _loadError = null;
        _isLoading = false;
        notifyListeners();
      },
      onError: (error) {
        _errorMessage = _loadError = friendlyError(
          error,
          fallback: 'Could not load the zones.',
        );
        _zonesSubscription = null;
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  Future<WarehouseZoneModel?> addZone(WarehouseZoneModel zone) async {
    if (_isLoading) return null;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final newId = await _databaseService.addWarehouseZone(zone);
      _isLoading = false;
      notifyListeners();
      return zone.copyWith(id: newId);
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not add the zone.');
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  Future<bool> updateZone(WarehouseZoneModel zone) async {
    if (_isLoading) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _databaseService.updateWarehouseZone(zone);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not save the zone.');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteZone(String zoneId) async {
    if (_isLoading) return false;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _databaseService.deleteWarehouseZone(zoneId);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = friendlyError(e, fallback: 'Could not delete the zone.');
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
    _zonesSubscription?.cancel();
    super.dispose();
  }
}
