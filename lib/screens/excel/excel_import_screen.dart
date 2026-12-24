import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import '../../services/excel_service.dart';
import '../../services/database_service.dart';
import '../../services/unit_conversion_planner.dart';
import '../../providers/product_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../providers/settings_provider.dart';
import '../../models/product_model.dart';
import '../../models/customer_model.dart';
import '../../models/vendor_model.dart';
import '../../config/theme.dart';
import '../../utils/competitor_import_presets.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/dialogs.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';
import '../../utils/responsive.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/animations.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/success_overlay.dart';
import '../pos/widgets/pos_ui.dart';

class ExcelImportScreen extends StatefulWidget {
  const ExcelImportScreen({super.key});

  @override
  State<ExcelImportScreen> createState() => _ExcelImportScreenState();
}

class _ExcelImportScreenState extends State<ExcelImportScreen> {
  final ExcelService _excelService = ExcelService();

  String? _fileName;
  List<Map<String, dynamic>>? _parsedData;
  bool _isLoading = false;
  bool _isImporting = false;
  bool _isDownloadingTemplate = false;
  String? _error;

  int _skippedRows = 0;

  CompetitorImportPreset _preset = CompetitorImportPreset.smartShelfKart;
  bool _presetChosenByUser = false;
  CompetitorPresetMatch? _detection;
  RawSpreadsheet? _rawSheet;
  ImportSheetKind _sheetKind = ImportSheetKind.products;
  Map<String, int> _columnMap = {};
  final Map<String, int?> _columnOverrides = {};
  bool _mappingCustomized = false;
  bool _isCsv = false;
  Uint8List? _fileBytes;

  int get _currentStep {
    if (_parsedData != null && _parsedData!.isNotEmpty) return 3;
    if (_fileName != null) return 2;
    return 1;
  }

  bool get _isPartyImport => _sheetKind == ImportSheetKind.parties;

  Future<void> _pickFile() async {
    try {
      final picked = await FilePicker.pickFile(
        type: kIsWeb ? FileType.any : FileType.custom,
        allowedExtensions: kIsWeb ? null : ['xlsx', 'csv'],
      );
      if (!mounted) return;

      if (picked != null && picked.name.isNotEmpty) {
        final pickedName = picked.name.toLowerCase();
        if (!pickedName.endsWith('.xlsx') && !pickedName.endsWith('.csv')) {
          setState(() {
            _error =
                'This file type does not work. Choose an .xlsx or .csv file.';
          });
          return;
        }

        setState(() {
          _fileName = picked.name;
          _isLoading = true;
          _error = null;
          _parsedData = null;
          _rawSheet = null;
          _columnOverrides.clear();
          _mappingCustomized = false;
          _presetChosenByUser = false;
        });

        try {
          final isCsv = _fileName!.toLowerCase().endsWith('.csv');
          // Read through the picker, not a path: Android can hand back a
          // content:// file that has none.
          final bytes = await picked.readAsBytes();
          if (!mounted) return;

          _isCsv = isCsv;
          _fileBytes = bytes;
          await _applySpreadsheet(bytes, isCsv: isCsv, autoDetect: true);
        } catch (e) {
          if (!mounted) return;
          setState(() {
            _error =
                'Could not read the file: ${e.toString().replaceAll('Exception: ', '')}';
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not open file picker: ${e.toString()}';
      });
    }
  }

  Future<void> _applySpreadsheet(
    Uint8List bytes, {
    required bool isCsv,
    required bool autoDetect,
  }) async {
    final raw = isCsv
        ? _excelService.readCsvTableBytes(bytes)
        : _excelService.readExcelTableBytes(bytes);
    final detection = autoDetectCompetitorPreset(raw.headers);
    if (autoDetect && !_presetChosenByUser) {
      _preset = detection.preset;
    }
    _detection = detection;
    _rawSheet = raw;
    _sheetKind = detectImportSheetKind(raw.headers, preset: _preset);

    late final ParseResult parseResult;
    final useDefaultParser =
        _preset == CompetitorImportPreset.smartShelfKart &&
        !_mappingCustomized &&
        _sheetKind == ImportSheetKind.products;

    if (useDefaultParser) {
      parseResult = isCsv
          ? _excelService.parseCsvBytes(bytes)
          : _excelService.parseExcelBytes(bytes);
      _columnMap = columnMapForPreset(
        preset: _preset,
        headers: raw.headers,
        kind: _sheetKind,
        overrides: _columnOverrides,
      );
    } else {
      _columnMap = columnMapForPreset(
        preset: _preset,
        headers: raw.headers,
        kind: _sheetKind,
        overrides: _columnOverrides,
      );
      parseResult = _sheetKind == ImportSheetKind.parties
          ? _excelService.parseMappedParties(raw, _columnMap)
          : _excelService.parseMappedProducts(raw, _columnMap);
    }

    if (parseResult.data.isEmpty) {
      setState(() {
        _error = _sheetKind == ImportSheetKind.parties
            ? 'No customers or suppliers found in the file. Check that it has '
                  'data rows.'
            : 'No products found in the file. Check that it has data rows.';
        _isLoading = false;
        _parsedData = null;
      });
      return;
    }

    setState(() {
      _parsedData = parseResult.data;
      _skippedRows = parseResult.skippedRows;
      _isLoading = false;
      _error = null;
    });
  }

  Future<void> _reparseCurrentFile() async {
    final bytes = _fileBytes;
    if (bytes == null) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      await _applySpreadsheet(bytes, isCsv: _isCsv, autoDetect: false);
    } catch (e) {
      setState(() {
        _error =
            'Could not read the file: ${e.toString().replaceAll('Exception: ', '')}';
        _isLoading = false;
      });
    }
  }

  Future<void> _onPresetSelected(CompetitorImportPreset preset) async {
    if (_preset == preset && !_presetChosenByUser) {
      setState(() => _presetChosenByUser = true);
      return;
    }
    setState(() {
      _preset = preset;
      _presetChosenByUser = true;
      _columnOverrides.clear();
      _mappingCustomized = false;
    });
    if (_fileBytes != null) {
      await _reparseCurrentFile();
    }
  }

  Future<void> _onColumnMapped(String field, int? columnIndex) async {
    setState(() {
      _columnOverrides[field] = columnIndex;
      _mappingCustomized = true;
    });
    await _reparseCurrentFile();
  }

  Future<void> _importData() async {
    if (_parsedData == null || _parsedData!.isEmpty) return;
    if (_isPartyImport) {
      await _importParties();
      return;
    }

    setState(() => _isImporting = true);

    try {
      final user = context.read<AuthProvider>().currentUser;
      if (user == null) {
        setState(() => _isImporting = false);
        if (mounted) {
          showErrorSnackBar(context, 'You are signed out. Sign in again.');
        }
        return;
      }
      final categoryProvider = context.read<CategoryProvider>();
      final vendorProvider = context.read<VendorProvider>();
      final productProvider = context.read<ProductProvider>();
      final settingsProvider = context.read<SettingsProvider>();

      final categoryMap = categoryProvider.getCategoryNameMap();
      final vendorMap = vendorProvider.getVendorNameMap();

      final existingCategories = categoryMap.keys.toSet();
      final dataCategories = _parsedData!
          .map((d) => d['category']?.toString().trim() ?? '')
          .where((c) => c.isNotEmpty)
          .toSet();

      try {
        for (final catName in dataCategories) {
          if (!existingCategories.contains(catName.toLowerCase())) {
            final newCategory = await categoryProvider.addCategory(
              catName,
              userId: user.uid,
              userName: user.name,
            );
            if (newCategory != null) {
              categoryMap[catName.toLowerCase()] = newCategory;
            }
          }
        }
      } catch (e) {
        throw Exception('Could not add the missing categories: $e');
      }

      final existingVendors = vendorMap.keys.toSet();
      final dataVendors = _parsedData!
          .map((d) => d['preferredVendor']?.toString().trim() ?? '')
          .where((v) => v.isNotEmpty)
          .toSet();
      final missingVendors =
          dataVendors
              .where((v) => !existingVendors.contains(v.toLowerCase()))
              .toList()
            ..sort();
      if (missingVendors.isNotEmpty) {
        // We will no longer block import for missing phone numbers.
        // Instead, the excel_service.dart will just auto-create them or import will proceed gracefully.
      }

      final warnings = <String>[];
      List<ProductModel> products;
      try {
        products = _excelService.convertToProducts(
          _parsedData!,
          categoryMap,
          vendorMap,
          fallbackLocations: settingsProvider.locations,
          lowStockDefault: settingsProvider.lowStockDefault,
          warnings: warnings,
        );
      } catch (e) {
        throw Exception('Could not read the products: $e');
      }

      if (warnings.isNotEmpty) {
        // Just show the first few warnings to avoid spamming the user
        final displayWarnings = warnings.take(3).join('\n');
        final suffix = warnings.length > 3
            ? '\n...and ${warnings.length - 3} more warnings.'
            : '';
        productProvider.setWarning('Import Warnings:\n$displayWarnings$suffix');
      }
      // Sync companies, locations, sub-categories from import to Settings so filters work
      final companies = products
          .map((p) => p.company)
          .where((c) => c.trim().isNotEmpty)
          .toSet()
          .toList();
      final locations = products
          .expand((p) => p.locationQuantities.keys)
          .where((l) => l.trim().isNotEmpty)
          .toSet()
          .toList();
      final sizes = products
          .map((p) => p.size)
          .where((s) => s.trim().isNotEmpty)
          .toSet()
          .toList();
      if (companies.isNotEmpty) {
        await settingsProvider.addCompaniesFromImport(companies);
      }
      if (locations.isNotEmpty) {
        await settingsProvider.addLocationsFromImport(locations);
      }
      if (sizes.isNotEmpty) await settingsProvider.addSizesFromImport(sizes);

      // Smart merge: match by barcode then composite key.
      //
      // Against allProducts this compared incoming rows to a single 200-item
      // page, so in a workspace past its first page an existing product simply
      // was not found and the row was inserted as new — an import that should
      // have updated silently duplicated the catalog.
      //
      // Forced fresh: a merge writes matched products whole, stock and units
      // included, so a cached copy from before a stock movement or a unit
      // conversion would put the old figures back.
      await productProvider.loadAnalytics(force: true);
      final existingProducts = productProvider.analyticsProducts;
      if (!mounted) return;
      final mergeResult = _excelService.matchExistingProducts(
        importedProducts: products,
        existingProducts: existingProducts,
      );

      // Abort rather than proceed when unmounted. The condition used to be
      // `updateCount > 0 && mounted`, so leaving the screen mid-import skipped
      // the confirmation and fell straight through to bulkUpdateProducts — an
      // unconfirmed bulk mutation of the catalogue.
      if (mergeResult.updateCount > 0) {
        if (!mounted) return;
        final proceed = await showConfirmDialog(
          context,
          title: 'Some are already in the app',
          message:
              '${mergeResult.updateCount == 1 ? '1 product is' : '${mergeResult.updateCount} products are'} '
              'already in the app and will be updated. '
              'Quantities are added and prices are replaced.\n'
              '${mergeResult.newCount == 1 ? '1 new product' : '${mergeResult.newCount} new products'} '
              'will be added.\n\nContinue?',
          confirmLabel: 'Import',
          iconColor: AppTheme.primaryColor,
          icon: Icons.merge_rounded,
        );
        if (!proceed) {
          if (mounted) setState(() => _isImporting = false);
          return;
        }
      }

      int updatedCount = 0;
      int createdCount = 0;

      // Update existing products
      if (mergeResult.updates.isNotEmpty) {
        try {
          final mergedProducts = mergeResult.updates
              .map((m) => m.merged)
              .toList();
          updatedCount = await productProvider.bulkUpdateProducts(
            mergedProducts,
            userId: user.uid,
            userName: user.name,
            // The whole point of a merge import is to change stock: the merged
            // quantity is existing + imported, computed in
            // matchExistingProducts.
            includeStock: true,
          );
        } catch (e) {
          throw Exception('Could not update existing products: $e');
        }
      }

      // Create new products
      if (mergeResult.newProducts.isNotEmpty) {
        try {
          // A new row that named no pack takes it from Settings › Unit
          // conversions, as the product form does.
          final rules = settingsProvider.unitConversions;
          createdCount = await productProvider.bulkAddProducts(
            [
              for (final p in mergeResult.newProducts)
                p.hasPackUnit ? p : withRulePack(p, rules),
            ],
            userId: user.uid,
            userName: user.name,
          );
        } catch (e) {
          throw Exception('Could not create new products: $e');
        }
      }

      if (!mounted) return;
      setState(() => _isImporting = false);

      final total = updatedCount + createdCount;
      if (total == 0) {
        throw Exception(
          productProvider.errorMessage ??
              'No products were imported. Try again.',
        );
      }

      if (mounted) {
        final parts = <String>[];
        if (updatedCount > 0) parts.add('$updatedCount updated');
        if (createdCount > 0) parts.add('$createdCount created');
        showSuccessOverlay(
          context,
          message: 'Import complete: ${parts.join(', ')}',
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceAll('Exception: ', '');
        _isImporting = false;
      });
    }
  }

  Future<void> _importParties() async {
    if (_parsedData == null || _parsedData!.isEmpty) return;

    setState(() => _isImporting = true);
    try {
      final user = context.read<AuthProvider>().currentUser;
      if (user == null) {
        setState(() => _isImporting = false);
        if (mounted) {
          showErrorSnackBar(context, 'You are signed out. Sign in again.');
        }
        return;
      }

      final canAddCustomers = user.hasPermission(AppPermissions.addCustomers);
      final canAddVendors = user.hasPermission(AppPermissions.addVendors);
      if (!canAddCustomers && !canAddVendors) {
        throw Exception(
          'You do not have permission to import customers or suppliers.',
        );
      }

      final db = DatabaseService();
      db.setCompanyId(user.companyId);
      final existingCustomers = await db.getCustomersOnce();
      final existingVendors = await db.getVendorsOnce();
      final customerNames = {
        for (final c in existingCustomers) c.name.trim().toLowerCase(),
      };
      final vendorNames = {
        for (final v in existingVendors) v.name.trim().toLowerCase(),
      };

      var createdCustomers = 0;
      var createdVendors = 0;
      var skipped = 0;
      var failed = 0;
      String? lastError;
      final now = DateTime.now();

      for (final row in _parsedData!) {
        final name = row['name']?.toString().trim() ?? '';
        if (name.isEmpty) {
          skipped++;
          continue;
        }
        final partyType = row['partyType']?.toString() ?? 'customer';
        final isSupplier = partyType == 'supplier';
        if (isSupplier && !canAddVendors) {
          skipped++;
          continue;
        }
        if (!isSupplier && !canAddCustomers) {
          skipped++;
          continue;
        }

        final key = name.toLowerCase();
        if (isSupplier
            ? vendorNames.contains(key)
            : customerNames.contains(key)) {
          skipped++;
          continue;
        }

        final gstin = row['gstin']?.toString().trim() ?? '';
        final stateCode = GstHelpers.stateCodeOf(gstin);
        final stateName = GstHelpers.stateCodes[stateCode] ?? '';
        final balance = (row['openingBalance'] is num)
            ? (row['openingBalance'] as num).toDouble()
            : double.tryParse(row['openingBalance']?.toString() ?? '') ?? 0;
        final notes = balance == 0
            ? ''
            : 'Opening balance: ${balance.toStringAsFixed(2)}';

        try {
          if (isSupplier) {
            await db.importVendor(
              VendorModel(
                id: '',
                name: name,
                phone: row['phone']?.toString() ?? '',
                email: row['email']?.toString() ?? '',
                address: row['address']?.toString() ?? '',
                gstin: gstin,
                state: stateName,
                notes: notes,
                createdAt: now,
                updatedAt: now,
                createdBy: user.uid,
                createdByName: user.name,
              ),
            );
            vendorNames.add(key);
            createdVendors++;
          } else {
            await db.importCustomer(
              CustomerModel(
                id: '',
                name: name,
                phone: row['phone']?.toString() ?? '',
                email: row['email']?.toString() ?? '',
                address: row['address']?.toString() ?? '',
                gstin: gstin,
                state: stateName,
                notes: notes,
                createdAt: now,
                updatedAt: now,
                createdBy: user.uid,
                createdByName: user.name,
              ),
            );
            customerNames.add(key);
            createdCustomers++;
          }
        } catch (e) {
          failed++;
          lastError = e.toString().replaceAll('Exception: ', '');
        }
      }

      if (!mounted) return;
      setState(() => _isImporting = false);

      final total = createdCustomers + createdVendors;
      if (total == 0) {
        if (failed > 0) {
          throw Exception(
            'Could not save $failed ${failed == 1 ? 'row' : 'rows'}'
            '${lastError != null && lastError.isNotEmpty ? ': $lastError' : '.'}'
            '${skipped > 0 ? ' ($skipped left out because they repeat or are not complete.)' : ''}',
          );
        }
        throw Exception(
          skipped > 0
              ? 'No new customers or suppliers were added. $skipped '
                    '${skipped == 1 ? 'row was' : 'rows were'} left out: '
                    'already in the app, or not complete.'
              : 'Nothing was imported. Try again.',
        );
      }

      if (mounted) {
        final parts = <String>[];
        if (createdCustomers > 0) {
          parts.add(
            createdCustomers == 1
                ? '1 customer'
                : '$createdCustomers customers',
          );
        }
        if (createdVendors > 0) {
          parts.add(
            createdVendors == 1 ? '1 supplier' : '$createdVendors suppliers',
          );
        }
        final skipNote = skipped > 0 ? ', $skipped skipped' : '';
        final failNote = failed > 0 ? ', $failed failed' : '';
        showSuccessOverlay(
          context,
          message: 'Import complete: ${parts.join(', ')}$skipNote$failNote',
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceAll('Exception: ', '');
        _isImporting = false;
      });
    }
  }

  void _clearFile() {
    setState(() {
      _parsedData = null;
      _fileName = null;
      _fileBytes = null;
      _rawSheet = null;
      _error = null;
      _columnOverrides.clear();
      _mappingCustomized = false;
      _presetChosenByUser = false;
      _preset = CompetitorImportPreset.smartShelfKart;
      _detection = null;
      _sheetKind = ImportSheetKind.products;
      _columnMap = {};
    });
  }

  Future<void> _onPullRefreshCatalog() async {
    final product = context.read<ProductProvider>();
    final cid = product.companyId;
    if (cid.isNotEmpty) {
      await product.refreshProducts();
      if (!mounted) return;
      context.read<CategoryProvider>().initialize(companyId: cid);
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.importData,
      featureName: 'Import Data',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: AppBarTitleRow(
          icon: Icons.file_upload_rounded,
          color: AppTheme.infoColor,
          title: 'Import from Excel',
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _onPullRefreshCatalog,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: Responsive.formMaxWidth(context),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FadeSlideIn(
                    index: 0,
                    child: _buildStepSection(
                      stepNumber: 1,
                      title: 'Get your file ready',
                      isCompleted: _currentStep > 1,
                      child: _buildStep1Content(),
                    ),
                  ),
                  FadeSlideIn(
                    index: 1,
                    child: _buildStepSection(
                      stepNumber: 2,
                      title: 'Choose the file',
                      isCompleted: _currentStep > 2,
                      child: _buildStep2Content(),
                    ),
                  ),
                  FadeSlideIn(
                    index: 2,
                    child: _buildStepSection(
                      stepNumber: 3,
                      title: 'Check it and import',
                      isCompleted: false,
                      child: _buildStep3Content(),
                    ),
                  ),
                  Align(
                    child: TextButton.icon(
                      onPressed: _isLoading || _isImporting
                          ? null
                          : () => _runSyncFromProducts(context),
                      icon: const Icon(Icons.sync_rounded, size: 18),
                      label: const Text('Fill my lists from my products'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStepSection({
    required int stepNumber,
    required String title,
    required bool isCompleted,
    required Widget child,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (isCompleted)
              const ToyBlock(
                icon: Icons.check_rounded,
                color: AppTheme.successColor,
                size: 34,
              )
            else
              LetterBlock('$stepNumber', size: 34, paint: AppTheme.peacock),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
          ],
        ),
        const SizedBox(height: 10),
        GlassPanel(
          padding: const EdgeInsets.all(16),
          useContentVariant: true,
          child: child,
        ),
      ],
    ),
  );

  TextStyle _quiet(BuildContext context) =>
      TextStyle(fontSize: 14, height: 1.45, color: AppTheme.textSec(context));

  Widget _buildStep1Content() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Excel (.xlsx) and CSV (.csv) files both work. You see everything '
          'before it goes into the app.',
          style: _quiet(context),
        ),
        const SizedBox(height: 14),
        _buildPresetSelector(),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _isDownloadingTemplate
              ? null
              : () async {
                  if (_isDownloadingTemplate) return;
                  setState(() => _isDownloadingTemplate = true);
                  try {
                    final result = await _excelService.generateImportTemplate();
                    await _excelService.saveAndShare(result);
                    if (mounted) {
                      showSuccessSnackBar(context, 'File downloaded.');
                    }
                  } catch (e) {
                    if (mounted) {
                      showErrorSnackBar(
                        context,
                        'Could not make the file: ${e.toString().replaceAll('Exception: ', '')}',
                      );
                    }
                  } finally {
                    if (mounted) {
                      setState(() => _isDownloadingTemplate = false);
                    }
                  }
                },
          icon: _isDownloadingTemplate
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.download_rounded, size: 20),
          label: Text(
            _isDownloadingTemplate ? 'Downloading…' : 'Get an empty file',
          ),
        ),
        const SizedBox(height: 4),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 4),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Text(
            'What goes in the file',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          children: [
            _buildColumnTable(),
            const SizedBox(height: 10),
            Text(
              'A file without column names also works. The app finds the '
              'columns.',
              style: _quiet(context),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _runSyncFromProducts(BuildContext context) async {
    final proceed = await showConfirmDialog(
      context,
      title: 'Fill my lists from my products?',
      message:
          'This adds companies, places and sub-categories from your products '
          'to Settings. Use it if you imported products long ago.\n\nIf you '
          'have many products, it can take some time.',
      confirmLabel: 'Fill',
      icon: Icons.sync_rounded,
      iconColor: AppTheme.primaryColor,
    );
    if (!proceed || !context.mounted) return;

    setState(() => _isLoading = true);
    try {
      final user = context.read<AuthProvider>().currentUser;
      if (user == null || user.companyId.isEmpty) {
        if (context.mounted) {
          showErrorSnackBar(context, 'Could not find your company. Try again.');
        }
        return;
      }

      final db = DatabaseService();
      db.setCompanyId(user.companyId);
      final products = await db.getAllProductsOnce();

      if (!context.mounted) return;
      final settingsProvider = context.read<SettingsProvider>();
      await settingsProvider.syncFromProductList(products);

      if (!context.mounted) return;
      showSuccessSnackBar(
        context,
        'Companies: ${settingsProvider.companies.length}, Locations: ${settingsProvider.locations.length}, Sub-Categories: ${settingsProvider.sizes.length}',
      );
    } catch (e) {
      if (context.mounted) {
        showErrorSnackBar(context, 'Could not fill the lists: ${e.toString()}');
      }
    } finally {
      if (context.mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildColumnTable() {
    // Order matches the download template and export format
    final columns = [
      ('Product Name', 'needed'),
      ('Category', ''),
      ('Company', ''),
      ('Size', ''),
      ('Barcode', 'finds the same product'),
      ('Locations', 'Shop, or Shop:12'),
      ('Quantity', ''),
      ('Unit', 'pcs if empty'),
      ('Cost Price', ''),
      ('Selling Price', ''),
      (
        'Low Stock Threshold',
        '${context.read<SettingsProvider>().lowStockDefault} if empty',
      ),
      ('Description', ''),
      ('Preferred Vendor', ''),
    ];

    return Column(
      children: [
        for (final (i, (name, note)) in columns.indexed) ...[
          if (i > 0) const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    note,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w400,
                      color: i == 0
                          ? AppTheme.danger(context)
                          : AppTheme.textSec(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStep2Content() {
    final pick = _isLoading || _isImporting ? null : _pickFile;
    final label = _fileName == null ? 'Choose a file' : 'Choose another file';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_fileName != null) ...[_buildFileRow(), const SizedBox(height: 12)],
        // Until there is something to import, a file is the next thing.
        if (_parsedData == null)
          ShimmerButton(
            label: label,
            icon: Icons.upload_file_rounded,
            onPressed: pick,
          )
        else
          OutlinedButton.icon(
            onPressed: pick,
            icon: const Icon(Icons.swap_horiz_rounded, size: 20),
            label: Text(label),
          ),
        if (_isLoading) ...[
          const SizedBox(height: 16),
          const ShimmerLoading(itemCount: 3, layout: ShimmerLayout.listTile),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          PosNotice(_error!, tone: PosTone.danger),
        ],
      ],
    );
  }

  Widget _buildFileRow() => Row(
    children: [
      const ToyBlock(
        icon: Icons.description_rounded,
        color: AppTheme.successColor,
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          _fileName!,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      IconButton(
        tooltip: 'Remove',
        onPressed: _isLoading || _isImporting ? null : _clearFile,
        icon: Icon(
          Icons.close_rounded,
          size: 20,
          color: AppTheme.iconMute(context),
        ),
      ),
    ],
  );

  Widget _buildStep3Content() {
    final rows = _parsedData;
    if (rows == null || rows.isEmpty) {
      return Text(
        'You will see what is in the file here. Nothing is added before you '
        'say so.',
        style: _quiet(context),
      );
    }

    final found = _isPartyImport
        ? '${rows.length} ${rows.length == 1 ? 'name' : 'names'}'
        : '${rows.length} ${rows.length == 1 ? 'product' : 'products'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('$found found', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          _isPartyImport
              ? 'This file adds customers and suppliers. Names already in the '
                    'app are left out. Opening balances are saved in notes.'
              : 'Products already in the app (same barcode, or same name, '
                    'category, company and size) will be updated. Quantities '
                    'are added and prices are replaced. Other rows become new '
                    'products.',
          style: _quiet(context),
        ),
        if (_skippedRows > 0) ...[
          const SizedBox(height: 12),
          PosNotice(
            '$_skippedRows ${_skippedRows == 1 ? 'row has' : 'rows have'} no '
            '${_isPartyImport ? '' : 'product '}name and will be left out.',
            tone: PosTone.warning,
          ),
        ],
        const SizedBox(height: 14),
        if (_isPartyImport)
          _buildPartyPreviewTable()
        else
          _buildProductPreviewTable(),
        _buildDetectionBanner(),
        _buildColumnMappingPanel(),
        const SizedBox(height: 16),
        ShimmerButton(
          label: _isImporting ? 'Importing…' : 'Import $found',
          icon: _isImporting ? null : Icons.check_rounded,
          onPressed: _isImporting ? null : _importData,
        ),
      ],
    );
  }

  Widget _buildPresetSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Where is the file from?',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in CompetitorImportPreset.values)
              ChoiceChip(
                label: Text(competitorPresetLabel(preset)),
                selected: _preset == preset,
                onSelected: _isLoading || _isImporting
                    ? null
                    : (_) => _onPresetSelected(preset),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildDetectionBanner() {
    final detection = _detection;
    if (detection == null) return const SizedBox.shrink();
    final detected = competitorPresetLabel(detection.preset);
    final applied = competitorPresetLabel(_preset);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Text(
        detection.isCompetitor
            ? 'This looks like a file from $detected: '
                  '${detection.matchCount} columns match. It is read as '
                  '$applied.'
            : 'It is read as a file from $applied.',
        style: _quiet(context),
      ),
    );
  }

  Widget _buildColumnMappingPanel() {
    final headers = _rawSheet?.headers ?? const <String>[];
    if (headers.isEmpty) return const SizedBox.shrink();
    final fields = _isPartyImport ? kPartyImportFields : kProductImportFields;
    final labels = _isPartyImport
        ? kPartyImportFieldLabels
        : kProductImportFieldLabels;

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        title: Text(
          'Something in the wrong place?',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        children: [
          _buildPresetSelector(),
          const SizedBox(height: 16),
          for (final field in fields)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 130,
                    child: Text(labels[field] ?? field, style: _quiet(context)),
                  ),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      key: ValueKey('$field-${_columnMap[field] ?? -1}'),
                      initialValue: _columnMap[field] ?? -1,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: -1,
                          child: Text('Not in file'),
                        ),
                        for (var i = 0; i < headers.length; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text(
                              headers[i].isEmpty
                                  ? 'Column ${i + 1}'
                                  : headers[i],
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _isImporting
                          ? null
                          : (value) => _onColumnMapped(
                              field,
                              value == null || value < 0 ? null : value,
                            ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildProductPreviewTable() {
    return Card(
      margin: EdgeInsets.zero,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 20,
          headingRowColor: WidgetStateProperty.all(
            AppTheme.primary(context).withValues(alpha: 0.04),
          ),
          columns: const [
            DataColumn(
              label: Text('#', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            DataColumn(
              label: Text(
                'Name',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Category',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Company',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Size',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Locations',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Quantity',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Unit',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Cost',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Sell',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text('HSN', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            DataColumn(
              label: Text(
                'Low stock limit',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Supplier',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
          rows: _parsedData!.asMap().entries.map((entry) {
            final index = entry.key;
            final item = entry.value;
            return DataRow(
              cells: [
                DataCell(Text('${index + 1}')),
                DataCell(Text(item['name']?.toString() ?? '')),
                DataCell(Text(item['category']?.toString() ?? '')),
                DataCell(Text(item['company']?.toString() ?? '')),
                DataCell(Text(item['size']?.toString() ?? '')),
                DataCell(Text(item['locations']?.toString() ?? '')),
                DataCell(Text(item['quantity']?.toString() ?? '0')),
                DataCell(Text(item['unit']?.toString() ?? 'pcs')),
                DataCell(Text(item['costPrice']?.toString() ?? '0')),
                DataCell(Text(item['sellingPrice']?.toString() ?? '0')),
                DataCell(Text(item['hsnCode']?.toString() ?? '')),
                DataCell(
                  Text(switch (item['lowStockThreshold']?.toString()) {
                    null || '0' =>
                      '${context.read<SettingsProvider>().lowStockDefault}',
                    final limit => limit,
                  }),
                ),
                DataCell(Text(item['preferredVendor']?.toString() ?? '')),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildPartyPreviewTable() {
    return Card(
      margin: EdgeInsets.zero,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 20,
          headingRowColor: WidgetStateProperty.all(
            AppTheme.primary(context).withValues(alpha: 0.04),
          ),
          columns: const [
            DataColumn(
              label: Text('#', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            DataColumn(
              label: Text(
                'Name',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Phone',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'GSTIN',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Balance',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Type',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
          rows: _parsedData!.asMap().entries.map((entry) {
            final index = entry.key;
            final item = entry.value;
            return DataRow(
              cells: [
                DataCell(Text('${index + 1}')),
                DataCell(Text(item['name']?.toString() ?? '')),
                DataCell(Text(item['phone']?.toString() ?? '')),
                DataCell(Text(item['gstin']?.toString() ?? '')),
                DataCell(Text(item['openingBalance']?.toString() ?? '0')),
                DataCell(
                  Text(
                    item['partyType']?.toString() == 'supplier'
                        ? 'Supplier'
                        : 'Customer',
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }
}
