import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import '../../services/excel_service.dart';
import '../../services/database_service.dart';
import '../../services/file_helper.dart' as file_helper;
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
import '../../widgets/glass_panel.dart';
import '../../utils/responsive.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/animations.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/success_overlay.dart';

class ExcelImportScreen extends StatefulWidget {
  const ExcelImportScreen({super.key});

  @override
  State<ExcelImportScreen> createState() => _ExcelImportScreenState();
}

class _ExcelImportScreenState extends State<ExcelImportScreen> {
  final ExcelService _excelService = ExcelService();

  String? _filePath;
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
      final result = await FilePicker.platform.pickFiles(
        type: kIsWeb ? FileType.any : FileType.custom,
        allowedExtensions: kIsWeb ? null : ['xlsx', 'csv'],
        withData: kIsWeb,
      );

      if (result != null && result.files.single.name.isNotEmpty) {
        final pickedName = result.files.single.name.toLowerCase();
        if (!pickedName.endsWith('.xlsx') && !pickedName.endsWith('.csv')) {
          setState(() {
            _error =
                'Unsupported file type. Please select an .xlsx or .csv file.';
          });
          return;
        }

        setState(() {
          _fileName = result.files.single.name;
          _filePath = kIsWeb ? null : result.files.single.path;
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
          late final Uint8List bytes;
          if (kIsWeb) {
            final picked = result.files.single.bytes;
            if (picked == null) {
              throw Exception(
                'Could not read file bytes on web. Please try again.',
              );
            }
            bytes = picked;
          } else {
            if (_filePath == null) throw Exception('No file path available');
            bytes = await file_helper.readFileBytes(_filePath!);
          }

          _isCsv = isCsv;
          _fileBytes = bytes;
          await _applySpreadsheet(bytes, isCsv: isCsv, autoDetect: true);
        } catch (e) {
          setState(() {
            _error =
                'Could not read the file: ${e.toString().replaceAll('Exception: ', '')}';
            _isLoading = false;
          });
        }
      }
    } catch (e) {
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
            ? 'No parties found in the file. Make sure the file has data rows.'
            : 'No products found in the file. Make sure the file has data rows.';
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
          showErrorSnackBar(context, 'Session expired. Please log in again.');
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
        throw Exception('Failed to create missing categories: $e');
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
          warnings: warnings,
        );
      } catch (e) {
        throw Exception('Failed to process product data: $e');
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
          title: 'Smart Merge',
          message:
              '${mergeResult.updateCount} product(s) match existing products and will be updated (quantities add up, prices overwrite).\n'
              '${mergeResult.newCount} new product(s) will be created.\n\n'
              'Continue?',
          confirmLabel: 'Import & Merge',
          iconColor: AppTheme.infoColor,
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
          throw Exception('Failed to update existing products: $e');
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
          throw Exception('Failed to create new products: $e');
        }
      }

      if (!mounted) return;
      setState(() => _isImporting = false);

      final total = updatedCount + createdCount;
      if (total == 0) {
        throw Exception(
          productProvider.errorMessage ??
              'No products were imported. Please try again.',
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
          showErrorSnackBar(context, 'Session expired. Please log in again.');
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
            'Could not save $failed party row(s)'
            '${lastError != null && lastError.isNotEmpty ? ': $lastError' : '.'}'
            '${skipped > 0 ? ' ($skipped skipped as duplicates or incomplete.)' : ''}',
          );
        }
        throw Exception(
          skipped > 0
              ? 'No new parties were imported. $skipped row(s) were skipped as duplicates or incomplete.'
              : 'No parties were imported. Please try again.',
        );
      }

      if (mounted) {
        final parts = <String>[];
        if (createdCustomers > 0) {
          parts.add('$createdCustomers customer(s)');
        }
        if (createdVendors > 0) parts.add('$createdVendors supplier(s)');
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
      _filePath = null;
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
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: AppBarTitleRow(
          icon: Icons.file_upload_rounded,
          color: AppTheme.infoColor,
          title: 'Import Data',
        ),
      ),
      body: AnimatedGradientBackground(
        colors: AppTheme.scaffoldGrad(context).colors,
        child: RefreshIndicator(
          onRefresh: _onPullRefreshCatalog,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.all(Responsive.horizontalPadding(context)),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: Responsive.contentMaxWidth(context),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FadeSlideIn(
                      index: 0,
                      child: _buildStepSection(
                        stepNumber: 1,
                        title: 'Prepare Your File',
                        isActive: true,
                        isCompleted: _currentStep > 1,
                        hasConnector: true,
                        child: _buildStep1Content(),
                      ),
                    ),
                    FadeSlideIn(
                      index: 1,
                      child: _buildStepSection(
                        stepNumber: 2,
                        title: 'Select & Upload File',
                        isActive: _currentStep >= 2,
                        isCompleted: _currentStep > 2,
                        hasConnector: true,
                        child: _buildStep2Content(),
                      ),
                    ),
                    FadeSlideIn(
                      index: 2,
                      child: _buildStepSection(
                        stepNumber: 3,
                        title: 'Preview & Import',
                        isActive: _currentStep >= 3,
                        isCompleted: false,
                        hasConnector: false,
                        child: _buildStep3Content(),
                      ),
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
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
    required bool isActive,
    required bool isCompleted,
    required bool hasConnector,
    required Widget child,
  }) {
    final circleColor = isCompleted
        ? AppTheme.successColor
        : isActive
        ? AppTheme.primaryColor
        : AppTheme.textSec(context).withValues(alpha: 0.3);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: circleColor,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: isCompleted
                    ? Icon(
                        Icons.check_rounded,
                        color: AppTheme.surface(context),
                        size: 18,
                      )
                    : Text(
                        '$stepNumber',
                        style: TextStyle(
                          color: isActive
                              ? AppTheme.surface(context)
                              : AppTheme.textSec(context),
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
              ),
            ),
            if (hasConnector)
              Container(
                width: 2,
                height: 24,
                color: isCompleted
                    ? AppTheme.successColor.withValues(alpha: 0.4)
                    : AppTheme.dividerC(context),
              ),
          ],
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: isActive
                        ? AppTheme.textPri(context)
                        : AppTheme.textSec(context),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              AnimatedOpacity(
                opacity: isActive ? 1.0 : 0.5,
                duration: const Duration(milliseconds: 200),
                child: GlassPanel(
                  borderRadius: 16,
                  padding: const EdgeInsets.all(16),
                  useContentVariant: true,
                  child: child,
                ),
              ),
              if (hasConnector) const SizedBox(height: 8),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep1Content() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.description_rounded,
                size: 18,
                color: AppTheme.infoColor,
              ),
              const SizedBox(width: 6),
              const Text(
                'Supported formats: .xlsx, .csv',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Use the SmartShelfKart template, or upload a Vyapar, myBillBook, TallyPrime, or Khatabook item/party export. Columns can be remapped before import.',
            style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
          ),
          const SizedBox(height: 10),
          _buildPresetSelector(),
          const SizedBox(height: 12),
          Text(
            'SmartShelfKart template columns (with or without headers):',
            style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
          ),
          const SizedBox(height: 10),
          _buildColumnTable(),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.infoColor.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppTheme.infoColor.withValues(alpha: 0.15),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.auto_fix_high_rounded,
                  size: 16,
                  color: AppTheme.infoColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Files without headers are also supported \u2014 columns will be auto-detected.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.infoColor.withValues(alpha: 0.9),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _isDownloadingTemplate
                  ? null
                  : () async {
                      if (_isDownloadingTemplate) return;
                      setState(() => _isDownloadingTemplate = true);
                      try {
                        final result = await _excelService
                            .generateImportTemplate();
                        await _excelService.saveAndShare(result);
                        if (mounted) {
                          showSuccessSnackBar(
                            context,
                            'Template downloaded successfully.',
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          showErrorSnackBar(
                            context,
                            'Could not generate template: ${e.toString().replaceAll('Exception: ', '')}',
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
                  : const Icon(Icons.download_rounded, size: 18),
              label: Text(
                _isDownloadingTemplate ? 'Downloading...' : 'Download Template',
              ),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => _runSyncFromProducts(context),
            icon: const Icon(Icons.sync_rounded, size: 18),
            label: const Text('Sync Settings from existing products'),
          ),
        ],
      ),
    );
  }

  Future<void> _runSyncFromProducts(BuildContext context) async {
    final proceed = await showConfirmDialog(
      context,
      title: 'Sync Settings from existing products',
      message:
          'Add companies, locations, and sub-categories from your existing products to Settings. '
          'Use this if you imported products before this sync was available.\n\n'
          'This will read all products. For large inventories it may take a moment.',
      confirmLabel: 'Sync',
      icon: Icons.sync_rounded,
      iconColor: AppTheme.primaryColor,
    );
    if (!proceed || !context.mounted) return;

    setState(() => _isLoading = true);
    try {
      final user = context.read<AuthProvider>().currentUser;
      if (user == null || user.companyId.isEmpty) {
        if (context.mounted) {
          showErrorSnackBar(
            context,
            'Could not determine company. Please try again.',
          );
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
        showErrorSnackBar(context, 'Sync failed: ${e.toString()}');
      }
    } finally {
      if (context.mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildColumnTable() {
    // Order matches the download template and export format
    const columns = [
      ['Product Name', 'required'],
      ['Category', ''],
      ['Company', ''],
      ['Size', ''],
      ['Barcode', 'for matching'],
      ['Locations', 'pos1 or pos1:123'],
      ['Quantity', ''],
      ['Unit', 'default: pcs'],
      ['Cost Price', ''],
      ['Selling Price', ''],
      ['Low Stock Threshold', 'default: 10'],
      ['Description', ''],
      ['Preferred Vendor', ''],
    ];

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.dividerC(context)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Table(
          columnWidths: const {0: FlexColumnWidth(3), 1: FlexColumnWidth(2)},
          children: [
            TableRow(
              decoration: BoxDecoration(
                color: AppTheme.primaryColor.withValues(alpha: 0.06),
              ),
              children: const [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Text(
                    'Column',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Text(
                    'Note',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                  ),
                ),
              ],
            ),
            ...columns.map(
              (col) => TableRow(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: AppTheme.dividerC(context),
                      width: 0.5,
                    ),
                  ),
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Text(col[0], style: const TextStyle(fontSize: 12)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Text(
                      col[1],
                      style: TextStyle(
                        fontSize: 12,
                        color: col[1] == 'required'
                            ? AppTheme.dangerColor
                            : AppTheme.textSec(context),
                        fontWeight: col[1] == 'required'
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep2Content() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_fileName != null && _parsedData == null && !_isLoading) ...[
          _buildFileChip(),
          const SizedBox(height: 8),
        ],
        OutlinedButton.icon(
          onPressed: _isLoading || _isImporting ? null : _pickFile,
          icon: Icon(
            _fileName != null
                ? Icons.swap_horiz_rounded
                : Icons.upload_file_rounded,
          ),
          label: Text(
            _fileName != null ? 'Change File' : 'Select File (.xlsx / .csv)',
          ),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 56),
          ),
        ),
        if (_fileName != null) ...[
          const SizedBox(height: 12),
          _buildPresetSelector(),
        ],
        if (_isLoading) ...[
          const SizedBox(height: 16),
          const ShimmerLoading(itemCount: 3, layout: ShimmerLayout.listTile),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.dangerColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppTheme.dangerColor.withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: AppTheme.dangerColor,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: AppTheme.dangerColor,
                      fontSize: 13,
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

  Widget _buildFileChip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.successColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.successColor.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.file_present_rounded,
            size: 18,
            color: AppTheme.successColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _fileName!,
              style: const TextStyle(
                color: AppTheme.successColor,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          InkWell(
            onTap: _clearFile,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                Icons.close_rounded,
                size: 16,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep3Content() {
    if (_parsedData == null || _parsedData!.isEmpty) {
      return const EmptyStateWidget(
        icon: Icons.table_chart_outlined,
        title: 'No preview yet',
        subtitle: 'Data preview will appear here after you select a file.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_fileName != null) ...[
          _buildFileChip(),
          const SizedBox(height: 12),
        ],
        _buildPresetSelector(),
        const SizedBox(height: 10),
        _buildDetectionBanner(),
        const SizedBox(height: 10),
        _buildColumnMappingPanel(),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.preview_rounded,
                  size: 18,
                  color: AppTheme.primaryColor,
                ),
                const SizedBox(width: 6),
                Text(
                  _isPartyImport
                      ? '${_parsedData!.length} parties found'
                      : '${_parsedData!.length} products found',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
            TextButton.icon(
              onPressed: _isImporting ? null : _clearFile,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Clear'),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_skippedRows > 0) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.infoColor.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppTheme.infoColor.withValues(alpha: 0.15),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 20,
                  color: AppTheme.infoColor,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _isPartyImport
                        ? '$_skippedRows rows were skipped because they were missing a party name.'
                        : '$_skippedRows rows were skipped because they were missing a product name.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.infoColor.withValues(alpha: 0.9),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (!_isPartyImport) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.infoColor.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppTheme.infoColor.withValues(alpha: 0.15),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.merge_rounded, size: 20, color: AppTheme.infoColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Smart merge: Existing products (matched by barcode or name+category+company+size) will be updated. Quantities add up, prices overwrite. Unmatched rows become new products.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.infoColor.withValues(alpha: 0.9),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _buildProductPreviewTable(),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.infoColor.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppTheme.infoColor.withValues(alpha: 0.15),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.groups_rounded, size: 20, color: AppTheme.infoColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Party list: customers and suppliers are created from this file. Existing names are skipped. Opening balances are saved in notes.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.infoColor.withValues(alpha: 0.9),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _buildPartyPreviewTable(),
        ],
        const SizedBox(height: 20),
        ElevatedButton.icon(
          onPressed: _isImporting ? null : _importData,
          icon: _isImporting
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.surface(context),
                  ),
                )
              : const Icon(Icons.cloud_upload_rounded),
          label: Text(
            _isImporting
                ? 'Importing...'
                : _isPartyImport
                ? 'Import ${_parsedData!.length} Parties'
                : 'Import ${_parsedData!.length} Products',
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.successColor,
            minimumSize: const Size(double.infinity, 52),
          ),
        ),
      ],
    );
  }

  Widget _buildPresetSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Import format',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppTheme.textSec(context),
          ),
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
    final kind = _isPartyImport ? 'party list' : 'item list';
    final message = detection.isCompetitor
        ? 'Detected $detected $kind (${detection.matchCount} matching columns). Using $applied mapping.'
        : 'Using $applied mapping for this $kind.';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.infoColor.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.infoColor.withValues(alpha: 0.15)),
      ),
      child: Row(
        children: [
          Icon(Icons.auto_awesome_rounded, size: 18, color: AppTheme.infoColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12,
                color: AppTheme.infoColor.withValues(alpha: 0.9),
              ),
            ),
          ),
        ],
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
        title: const Text(
          'Column mapping',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          'Adjust any column before import',
          style: TextStyle(fontSize: 12, color: AppTheme.textSec(context)),
        ),
        children: [
          for (final field in fields)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 130,
                    child: Text(
                      labels[field] ?? field,
                      style: const TextStyle(fontSize: 12),
                    ),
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
            AppTheme.primaryColor.withValues(alpha: 0.04),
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
              label: Text('Qty', style: TextStyle(fontWeight: FontWeight.w700)),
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
                'Threshold',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            DataColumn(
              label: Text(
                'Vendor',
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
                  Text(
                    item['lowStockThreshold']?.toString() == '0'
                        ? '10'
                        : (item['lowStockThreshold']?.toString() ?? '10'),
                  ),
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
            AppTheme.primaryColor.withValues(alpha: 0.04),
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
                DataCell(Text(item['partyType']?.toString() ?? 'customer')),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }
}
