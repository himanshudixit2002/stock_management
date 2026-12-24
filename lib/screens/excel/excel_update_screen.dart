import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import '../../services/excel_service.dart';
import '../../providers/product_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../providers/settings_provider.dart';
import '../../models/product_model.dart';
import '../../config/theme.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';
import '../../config/permissions.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/animations.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/success_overlay.dart';
import '../pos/widgets/pos_ui.dart';

class ExcelUpdateScreen extends StatefulWidget {
  const ExcelUpdateScreen({super.key});

  @override
  State<ExcelUpdateScreen> createState() => _ExcelUpdateScreenState();
}

class _ExcelUpdateScreenState extends State<ExcelUpdateScreen> {
  final ExcelService _excelService = ExcelService();

  @override
  void initState() {
    super.initState();
    // So the "N products" count on step 1 is the catalog and not a page, and
    // so the download below has the whole set ready.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<ProductProvider>().loadAnalytics();
    });
  }

  bool _isExporting = false;
  bool _isParsing = false;
  bool _isApplying = false;
  String? _error;

  /// The file was fetched on this visit, so choosing it is what comes next.
  bool _hasFile = false;

  String? _fileName;
  List<ProductUpdateDiff>? _diffs;
  List<Map<String, dynamic>>? _parsedData;

  int get _modifiedCount =>
      _diffs?.where((d) => d.status == UpdateStatus.modified).length ?? 0;
  int get _newCount =>
      _diffs?.where((d) => d.status == UpdateStatus.newProduct).length ?? 0;
  int get _unchangedCount =>
      _diffs?.where((d) => d.status == UpdateStatus.unchanged).length ?? 0;
  int get _errorCount =>
      _diffs?.where((d) => d.status == UpdateStatus.error).length ?? 0;

  static String _count(int n, String thing) =>
      n == 1 ? '1 $thing' : '$n ${thing}s';

  int get _currentStep {
    if (_diffs != null) return 3;
    if (_fileName != null) return 2;
    return 1;
  }

  Future<void> _downloadForUpdate() async {
    setState(() {
      _isExporting = true;
      _error = null;
    });
    try {
      // The whole catalog, not the loaded page: this spreadsheet is what the
      // user edits and uploads back, so a partial download silently scoped the
      // whole update to the first 200 products.
      final products = await context.read<ProductProvider>().fullCatalog();
      if (!mounted) return;
      if (products.isEmpty) {
        setState(() {
          _error = 'No products to export. Add products first.';
          _isExporting = false;
        });
        return;
      }
      final result = await _excelService.exportProductsForUpdate(products);
      await _excelService.saveAndShare(result);
      if (mounted) {
        HapticFeedback.mediumImpact();
        setState(() => _hasFile = true);
        showSuccessSnackBar(
          context,
          'The file has your ${_count(products.length, 'product')}.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error =
              'Could not make the file: ${e.toString().replaceAll('Exception: ', '')}';
        });
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _pickAndParse() async {
    try {
      final picked = await FilePicker.pickFile(
        type: kIsWeb ? FileType.any : FileType.custom,
        allowedExtensions: kIsWeb ? null : ['xlsx'],
      );

      if (!mounted || picked == null || picked.name.isEmpty) return;

      final pickedName = picked.name.toLowerCase();
      if (!pickedName.endsWith('.xlsx')) {
        setState(() {
          _error = 'Choose an .xlsx file, the one you got from here.';
        });
        return;
      }

      setState(() {
        _fileName = picked.name;
        _isParsing = true;
        _error = null;
        _diffs = null;
        _parsedData = null;
      });

      try {
        final bytes = await picked.readAsBytes();
        if (!mounted) return;

        final parseResult = _excelService.parseForUpdate(bytes);
        if (parseResult.data.isEmpty) {
          setState(() {
            _error = 'No products found in the file.';
            _isParsing = false;
          });
          return;
        }

        _parsedData = parseResult.data;

        if (!mounted) return;
        final categoryProvider = context.read<CategoryProvider>();
        final vendorProvider = context.read<VendorProvider>();
        final productProvider = context.read<ProductProvider>();

        final categoryMap = categoryProvider.getCategoryNameMap();
        final vendorMap = vendorProvider.getVendorNameMap();

        // A row whose product was not in the loaded page read as "new", so
        // re-uploading an unchanged export proposed adding everything past
        // product 200 all over again.
        final catalog = await productProvider.fullCatalog();
        if (!mounted) return;
        final diffs = _excelService.diffProducts(
          parseResult.data,
          catalog,
          categoryMap,
          vendorMap,
        );

        setState(() {
          _diffs = diffs;
          _isParsing = false;
        });
      } catch (e) {
        if (mounted) {
          setState(() {
            _error =
                'Could not read the file: ${e.toString().replaceAll('Exception: ', '')}';
            _isParsing = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not open file picker: ${e.toString()}';
        });
      }
    }
  }

  Future<void> _applyChanges() async {
    if (_diffs == null || _parsedData == null) return;

    final modified = _diffs!
        .where((d) => d.status == UpdateStatus.modified)
        .toList();
    final newProducts = _diffs!
        .where((d) => d.status == UpdateStatus.newProduct)
        .toList();

    if (modified.isEmpty && newProducts.isEmpty) {
      showInfoSnackBar(context, 'No changes to apply.');
      return;
    }

    setState(() {
      _isApplying = true;
      _error = null;
    });

    try {
      final user = context.read<AuthProvider>().currentUser;
      if (user == null) {
        setState(() => _isApplying = false);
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

      // Create missing categories and vendors
      final allParsedData = [
        ...modified,
        ...newProducts,
      ].map((d) => d.parsedData);
      final dataCategories = allParsedData
          .map((d) => d['category']?.toString().trim() ?? '')
          .where((c) => c.isNotEmpty)
          .toSet();

      for (final catName in dataCategories) {
        if (!categoryMap.keys.contains(catName.toLowerCase())) {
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

      final dataVendors = allParsedData
          .map((d) => d['preferredVendor']?.toString().trim() ?? '')
          .where((v) => v.isNotEmpty)
          .toSet();
      final existingVendors = vendorMap.keys.toSet();
      final missingVendors =
          dataVendors
              .where((v) => !existingVendors.contains(v.toLowerCase()))
              .toList()
            ..sort();
      if (missingVendors.isNotEmpty) {
        final preview = missingVendors.take(5).join(', ');
        final suffix = missingVendors.length > 5 ? ' and more' : '';
        throw Exception(
          'These suppliers have no phone number: $preview$suffix. Add them with a '
          'phone number in Manage Suppliers, then try again.',
        );
      }

      int updatedCount = 0;
      int addedCount = 0;

      // Bulk update modified products
      if (modified.isNotEmpty) {
        final existingProducts = await productProvider.fullCatalog();
        if (!mounted) return;
        final existingMap = <String, ProductModel>{};
        for (final p in existingProducts) {
          existingMap[p.id] = p;
        }

        final productsToUpdate = <ProductModel>[];
        for (final diff in modified) {
          final existing = existingMap[diff.productId];
          if (existing == null) continue;

          final data = diff.parsedData;
          final catName = data['category']?.toString().trim() ?? '';
          final category = categoryMap[catName.toLowerCase()];
          final vendorName = data['preferredVendor']?.toString().trim() ?? '';
          final vendor = vendorName.isNotEmpty
              ? vendorMap[vendorName.toLowerCase()]
              : null;

          final locStr = data['locations']?.toString().trim() ?? '';
          var locQuantities = _excelService.parseLocationString(locStr);
          var quantity = _excelService.parseIntValue(data['quantity']);

          if (locQuantities.isNotEmpty) {
            final locSum = locQuantities.values.fold<int>(0, (a, b) => a + b);
            quantity = locSum;
            if (locSum == 0 && quantity > 0) {
              final keys = locQuantities.keys.toList();
              if (keys.length == 1) {
                locQuantities = {keys.single: quantity};
              }
            }
          } else {
            locQuantities = existing.locationQuantities;
            if (quantity != existing.quantity &&
                existing.locationQuantities.length == 1) {
              final loc = existing.locationQuantities.keys.first;
              locQuantities = {loc: quantity};
            } else {
              quantity = existing.quantity;
            }
          }

          int threshold = _excelService.parseIntValue(
            data['lowStockThreshold'],
          );
          if (threshold <= 0) threshold = existing.lowStockThreshold;

          final unitVal = data['unit']?.toString().trim() ?? '';

          productsToUpdate.add(
            existing.copyWith(
              name: data['name']?.toString().trim() ?? existing.name,
              categoryId: category?.id ?? existing.categoryId,
              categoryName: category?.name ?? catName,
              company: data['company']?.toString().trim() ?? existing.company,
              size: data['size']?.toString().trim() ?? existing.size,
              quantity: quantity,
              unit: unitVal.isNotEmpty ? unitVal : existing.unit,
              locationQuantities: locQuantities,
              description:
                  data['description']?.toString().trim() ??
                  existing.description,
              lowStockThreshold: threshold,
              costPrice: _excelService.parseDoubleValue(data['costPrice']),
              sellingPrice: _excelService.parseDoubleValue(
                data['sellingPrice'],
              ),
              preferredVendorId: vendor?.id ?? existing.preferredVendorId,
              preferredVendorName: vendor?.name ?? vendorName,
            ),
          );
        }

        if (productsToUpdate.isNotEmpty) {
          updatedCount = await productProvider.bulkUpdateProducts(
            productsToUpdate,
            userId: user.uid,
            userName: user.name,
            // This screen exists to overwrite quantities and locations from the
            // sheet, so the stock fields are the intended payload here.
            includeStock: true,
          );
        }
      }

      // Bulk add new products
      if (newProducts.isNotEmpty) {
        final newParsedData = newProducts.map((d) => d.parsedData).toList();
        final products = _excelService.convertToProducts(
          newParsedData,
          categoryMap,
          vendorMap,
          fallbackLocations: settingsProvider.locations,
          lowStockDefault: settingsProvider.lowStockDefault,
        );

        if (products.isNotEmpty) {
          addedCount = await productProvider.bulkAddProducts(
            products,
            userId: user.uid,
            userName: user.name,
          );
        }
      }

      // Sync settings
      // Syncing the company/size/location lists from one page would drop every
      // value used only by products further down the catalog.
      await settingsProvider.syncFromProductList(
        await productProvider.fullCatalog(),
      );

      await productProvider.refreshProducts();

      if (mounted) {
        HapticFeedback.mediumImpact();
        final parts = <String>[];
        if (updatedCount > 0) parts.add('$updatedCount updated');
        if (addedCount > 0) parts.add('$addedCount added');
        showSuccessOverlay(
          context,
          message: 'Done! ${parts.join(', ')}',
          popAfter: false,
        );
        setState(() {
          _diffs = null;
          _parsedData = null;
          _fileName = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error =
              'Could not save the changes: ${e.toString().replaceAll('Exception: ', '')}';
        });
      }
    } finally {
      if (mounted) setState(() => _isApplying = false);
    }
  }

  void _reset() {
    setState(() {
      _fileName = null;
      _diffs = null;
      _parsedData = null;
      _error = null;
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
      featureName: 'Update from Excel',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);
    final startOver = _isApplying ? null : _reset;
    // Its words leave no room for the title on a small phone.
    final tight =
        MediaQuery.sizeOf(context).width <
        MediaQuery.textScalerOf(context).scale(420);

    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('Update from Excel'),
        ),
        actions: [
          if (_currentStep > 1)
            if (tight)
              IconButton(
                tooltip: 'Start over',
                onPressed: startOver,
                icon: const Icon(Icons.restart_alt_rounded),
              )
            else
              TextButton.icon(
                onPressed: startOver,
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: const Text('Start over'),
              ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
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
                    if (_error != null) ...[
                      PosNotice(
                        _error!,
                        tone: PosTone.danger,
                        actionLabel: 'OK',
                        onAction: () => setState(() => _error = null),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_currentStep == 1) _buildStart(),
                    if (_currentStep == 2) _buildReading(),
                    if (_currentStep == 3) _buildReview(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStart() {
    final products = context.watch<ProductProvider>().analyticsProducts.length;
    final getFile = _isExporting ? null : _downloadForUpdate;
    final getLabel = _isExporting ? 'Making the file…' : 'Get the file';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassPanel(
          useContentVariant: true,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Change many products at once',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              _Step(
                '1',
                'Get the file',
                products == 0
                    ? 'It has all your products in it.'
                    : 'It has your ${_count(products, 'product')} in it.',
              ),
              const SizedBox(height: 16),
              const _Step(
                '2',
                'Change it in Excel or Google Sheets',
                'Names, categories, prices, stock. Leave the first column, ID, '
                    'as it is.',
              ),
              const SizedBox(height: 16),
              const _Step(
                '3',
                'Save it and choose it here',
                'You see every change before it goes into the app.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (_hasFile) ...[
          ShimmerButton(
            label: 'Choose the changed file',
            icon: Icons.upload_file_rounded,
            onPressed: _pickAndParse,
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: getFile,
            icon: const Icon(Icons.download_rounded, size: 20),
            label: Text(_isExporting ? getLabel : 'Get the file again'),
          ),
        ] else ...[
          ShimmerButton(
            label: getLabel,
            icon: _isExporting ? null : Icons.download_rounded,
            onPressed: getFile,
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _pickAndParse,
            icon: const Icon(Icons.upload_file_rounded, size: 20),
            label: const Text('I have the changed file'),
          ),
        ],
      ],
    );
  }

  Widget _buildReading() => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _isParsing ? 'Looking for changes…' : 'Your file',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 2),
        Text(
          _fileName ?? '',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
        ),
        const SizedBox(height: 14),
        if (_isParsing)
          const ShimmerLoading(itemCount: 3, layout: ShimmerLayout.listTile)
        else
          OutlinedButton.icon(
            onPressed: _pickAndParse,
            icon: const Icon(Icons.upload_file_rounded, size: 20),
            label: const Text('Choose another file'),
          ),
      ],
    ),
  );

  Widget _buildReview() {
    final diffs = _diffs;
    if (diffs == null) return const SizedBox.shrink();

    if (_modifiedCount == 0 && _newCount == 0 && _errorCount == 0) {
      return const EmptyStateWidget(
        icon: Icons.check_rounded,
        title: 'Nothing has changed',
        subtitle: 'The file says the same as the app.',
      );
    }

    final toSave = [
      if (_modifiedCount > 0) _count(_modifiedCount, 'change'),
      if (_newCount > 0) '$_newCount new',
    ].join(' and ');

    List<ProductUpdateDiff> withStatus(UpdateStatus status) => [
      for (final diff in diffs)
        if (diff.status == status) diff,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Counts([
          MetricCard(
            label: 'Changed',
            value: '$_modifiedCount',
            icon: Icons.edit_rounded,
            color: AppTheme.primaryColor,
            dense: true,
          ),
          MetricCard(
            label: 'New',
            value: '$_newCount',
            icon: Icons.add_rounded,
            color: AppTheme.successColor,
            dense: true,
            index: 1,
          ),
          if (_errorCount > 0)
            MetricCard(
              label: 'Wrong',
              value: '$_errorCount',
              icon: Icons.warning_amber_rounded,
              color: AppTheme.dangerColor,
              dense: true,
              index: 2,
            ),
        ]),
        if (_unchangedCount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '${_count(_unchangedCount, 'product')} '
              '${_unchangedCount == 1 ? 'is' : 'are'} the same as before.',
              style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
            ),
          ),
        if (_errorCount > 0)
          ..._list(
            'These rows have a mistake',
            withStatus(UpdateStatus.error),
            _ErrorCard.new,
          ),
        if (_modifiedCount > 0)
          ..._list(
            'What changes',
            withStatus(UpdateStatus.modified),
            _ModifiedProductCard.new,
          ),
        if (_newCount > 0)
          ..._list(
            'New products',
            withStatus(UpdateStatus.newProduct),
            _NewProductCard.new,
          ),
        const SizedBox(height: 20),
        if (_modifiedCount > 0 || _newCount > 0) ...[
          ShimmerButton(
            label: _isApplying ? 'Saving…' : 'Save $toSave',
            icon: _isApplying ? null : Icons.check_rounded,
            onPressed: _isApplying ? null : _applyChanges,
          ),
          const SizedBox(height: 10),
          // While it saves there is nothing to take back any more.
          OutlinedButton(
            onPressed: _isApplying ? null : _reset,
            child: const Text('Cancel'),
          ),
        ],
      ],
    );
  }

  /// A heading and a card for each of [diffs]. The first ones arrive one after
  /// the other, the rest are simply there.
  List<Widget> _list(
    String title,
    List<ProductUpdateDiff> diffs,
    Widget Function(ProductUpdateDiff diff) card,
  ) => [
    const SizedBox(height: 22),
    Text(title, style: Theme.of(context).textTheme.titleLarge),
    const SizedBox(height: 10),
    for (final (i, diff) in diffs.indexed)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: i < 15
            ? AnimatedListItem(index: i, child: card(diff))
            : card(diff),
      ),
  ];
}

/// The counts side by side, or two in a row where three would cut their names.
class _Counts extends StatelessWidget {
  const _Counts(this.cards);

  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 10.0;
      final room = MediaQuery.textScalerOf(context).scale(112);
      final across = box.maxWidth >= room * cards.length ? cards.length : 2;
      final width = (box.maxWidth - gap * (across - 1)) / across;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final card in cards)
            SizedBox(width: width.floorToDouble(), child: card),
        ],
      );
    },
  );
}

/// One of the three things to do, with its number on a painted block.
class _Step extends StatelessWidget {
  const _Step(this.number, this.title, this.text);

  final String number;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      LetterBlock(number, size: 36, paint: AppTheme.peacock),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 2),
            Text(
              text,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _ModifiedProductCard extends StatefulWidget {
  final ProductUpdateDiff diff;
  const _ModifiedProductCard(this.diff);

  @override
  State<_ModifiedProductCard> createState() => _ModifiedProductCardState();
}

class _ModifiedProductCardState extends State<_ModifiedProductCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final changes = widget.diff.fieldChanges;
    return RecordCard(
      leading: ProductAvatar(look: ProductLook.named(widget.diff.productName)),
      title: widget.diff.productName,
      // What changed is said right away: nobody opens fifty cards to find out.
      subtitle: changes.map((c) => c.field).join(', '),
      trailing: Padding(
        padding: const EdgeInsets.all(10),
        child: Icon(
          _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
          color: AppTheme.iconMute(context),
        ),
      ),
      onTap: () => setState(() => _expanded = !_expanded),
      footer: !_expanded
          ? null
          : Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Column(
                children: [
                  for (final change in changes) ...[
                    const Divider(),
                    _ChangeRow(change),
                  ],
                ],
              ),
            ),
    );
  }
}

/// One column of the file: what the app has now, and what it will have.
class _ChangeRow extends StatelessWidget {
  const _ChangeRow(this.change);

  final FieldChange change;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 100,
          child: Text(
            change.field,
            style: TextStyle(fontSize: 13, color: AppTheme.textTer(context)),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                change.oldValue.isEmpty ? 'Empty' : change.oldValue,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textTer(context),
                  decoration: TextDecoration.lineThrough,
                ),
              ),
              Text(
                change.newValue.isEmpty ? 'Empty' : change.newValue,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _NewProductCard extends StatelessWidget {
  final ProductUpdateDiff diff;
  const _NewProductCard(this.diff);

  @override
  Widget build(BuildContext context) {
    final data = diff.parsedData;
    final name = data['name']?.toString() ?? 'Unnamed';
    return RecordCard(
      leading: ProductAvatar(
        look: ProductLook.named(
          name,
          category: data['category']?.toString() ?? '',
        ),
      ),
      title: name,
      subtitle: [
        data['category'],
        data['company'],
        data['size'],
      ].where((v) => v != null && v.toString().isNotEmpty).join(', '),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final ProductUpdateDiff diff;
  const _ErrorCard(this.diff);

  @override
  Widget build(BuildContext context) {
    final name = diff.productName.isEmpty
        ? 'Unknown product'
        : diff.productName;
    return RecordCard(
      leading: ProductAvatar(look: ProductLook.named(name)),
      title: name,
      footer: diff.errorMessage == null
          ? null
          : Text(
              diff.errorMessage!,
              style: TextStyle(fontSize: 13, color: AppTheme.danger(context)),
            ),
    );
  }
}
