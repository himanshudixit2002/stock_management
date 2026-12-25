import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../services/excel_service.dart';
import '../../services/database_service.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../config/theme.dart';
import '../../utils/dialogs.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/loading_widget.dart';
import '../../widgets/page_scaffold.dart';
import '../../utils/responsive.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/animations.dart';
import '../../widgets/success_overlay.dart';
import '../pos/widgets/pos_ui.dart';

class ExcelExportScreen extends StatefulWidget {
  const ExcelExportScreen({super.key});

  @override
  State<ExcelExportScreen> createState() => _ExcelExportScreenState();
}

class _ExcelExportScreenState extends State<ExcelExportScreen> {
  final ExcelService _excelService = ExcelService();
  final DatabaseService _databaseService = DatabaseService();

  bool _isExporting = false;
  ExportResult? _exportResult;
  String? _error;

  String _format = 'csv';
  String _reportType = 'products';

  Future<void> _export() async {
    setState(() {
      _isExporting = true;
      _error = null;
      _exportResult = null;
    });

    try {
      ExportResult result;

      switch (_reportType) {
        case 'products':
          result = await _exportProducts();
          break;
        case 'transactions':
          result = await _exportTransactions();
          break;
        case 'categories':
          result = await _exportCategories();
          break;
        case 'full':
          result = await _exportFull();
          break;
        default:
          throw Exception('Unknown report type');
      }

      if (!mounted) return;
      setState(() {
        _exportResult = result;
        _isExporting = false;
      });

      {
        HapticFeedback.mediumImpact();
        showSuccessOverlay(context, message: 'File ready!', popAfter: false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        final detail = e.toString().replaceAll('Exception: ', '');
        _error = detail.isNotEmpty
            ? 'Could not make the file: $detail'
            : 'Could not make the file. Try again, or choose the other kind.';
        _isExporting = false;
      });
    }
  }

  Future<ExportResult> _exportProducts() async {
    final categories = context.read<CategoryProvider>().categories;
    _databaseService.setCompanyId(
      context.read<AuthProvider>().currentUser!.companyId,
    );
    final products = await _databaseService.getAllProductsOnce();
    if (products.isEmpty) {
      throw Exception('No products to export. Products may still be loading.');
    }

    if (_format == 'csv') {
      return await _excelService.exportProductsToCsv(products);
    } else {
      return await _excelService.exportProducts(products, categories);
    }
  }

  Future<ExportResult> _exportTransactions() async {
    _databaseService.setCompanyId(
      context.read<AuthProvider>().currentUser!.companyId,
    );
    final transactions = await _databaseService.getAllTransactionsOnce();
    if (transactions.isEmpty) throw Exception('No transactions to export');
    return await _excelService.exportTransactionsToCsv(transactions);
  }

  Future<ExportResult> _exportCategories() async {
    final productProvider = context.read<ProductProvider>();
    return await _excelService.exportCategoryReportToCsv(
      productCount: productProvider.productCountByCategory,
      lowStock: productProvider.lowStockByCategory,
      outOfStock: productProvider.outOfStockByCategory,
    );
  }

  Future<ExportResult> _exportFull() async {
    final productProvider = context.read<ProductProvider>();
    _databaseService.setCompanyId(
      context.read<AuthProvider>().currentUser!.companyId,
    );
    final products = await _databaseService.getAllProductsOnce();
    if (products.isEmpty) {
      throw Exception('No products to export. Products may still be loading.');
    }
    final transactions = await _databaseService.getAllTransactionsOnce();

    if (_format == 'excel') {
      return await _excelService.exportFullReport(
        products: products,
        transactions: transactions,
        productCount: productProvider.productCountByCategory,
        lowStock: productProvider.lowStockByCategory,
        outOfStock: productProvider.outOfStockByCategory,
        totalProducts: productProvider.totalProducts,
        lowStockCount: productProvider.lowStockCount,
        outOfStockCount: productProvider.outOfStockCount,
        healthScore: productProvider.inventoryHealthScore,
      );
    }
    return await _excelService.exportFullReportToCsv(
      products: products,
      transactions: transactions,
      productCount: productProvider.productCountByCategory,
      lowStock: productProvider.lowStockByCategory,
      outOfStock: productProvider.outOfStockByCategory,
      totalProducts: productProvider.totalProducts,
      lowStockCount: productProvider.lowStockCount,
      outOfStockCount: productProvider.outOfStockCount,
    );
  }

  /// Another choice is another file, so the one that is ready goes: "Save or
  /// share it" would give the one from before.
  void _choose({String? report, String? format}) {
    if ((report ?? _reportType) == _reportType &&
        (format ?? _format) == _format) {
      return;
    }
    setState(() {
      _reportType = report ?? _reportType;
      _format = format ?? _format;
      _exportResult = null;
      _error = null;
    });
  }

  Future<void> _shareFile() async {
    if (_exportResult != null) {
      try {
        await _excelService.saveAndShare(_exportResult!);
      } catch (e) {
        if (mounted) {
          showErrorSnackBar(context, 'Could not share the file. Try again.');
        }
      }
    }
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
      permission: AppPermissions.exportData,
      featureName: 'Export Data',
      child: Builder(builder: _buildContent),
    );
  }

  /// What can be saved, in the order it is offered.
  static const _reports = [
    (
      id: 'products',
      title: 'Products',
      about: 'Every product with its stock and prices',
      icon: Icons.inventory_2_rounded,
      color: AppTheme.primaryColor,
    ),
    (
      id: 'transactions',
      title: 'Stock changes',
      about: 'What came in, went out and was damaged',
      icon: Icons.swap_vert_rounded,
      color: AppTheme.successColor,
    ),
    (
      id: 'categories',
      title: 'Categories',
      about: 'How many products each has, and how many are low',
      icon: Icons.category_rounded,
      color: AppTheme.indigoColor,
    ),
    (
      id: 'full',
      title: 'Everything',
      about: 'All of these in one file',
      icon: Icons.summarize_rounded,
      color: AppTheme.warningColor,
    ),
  ];

  Widget _buildContent(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);
    final heading = Theme.of(context).textTheme.titleLarge;
    final excelWorks = _reportType == 'products' || _reportType == 'full';

    final reports = RowPanel(
      children: [
        for (final (i, report) in _reports.indexed)
          MergeSemantics(
            child: Semantics(
              inMutuallyExclusiveGroup: true,
              checked: _reportType == report.id,
              child: AppListRow(
                index: i,
                icon: report.icon,
                accent: report.color,
                title: report.title,
                subtitle: report.about,
                trailing: _Chosen(_reportType == report.id),
                onTap: _isExporting ? null : () => _choose(report: report.id),
              ),
            ),
          ),
      ],
    );
    final kinds = [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceChip(
            label: const Text('CSV file'),
            selected: _format == 'csv',
            onSelected: _isExporting ? null : (_) => _choose(format: 'csv'),
          ),
          ChoiceChip(
            label: const Text('Excel file'),
            selected: _format == 'excel',
            onSelected: excelWorks && !_isExporting
                ? (_) => _choose(format: 'excel')
                : null,
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        _format == 'csv'
            ? 'Opens in Excel, Google Sheets and most other apps.'
            : excelWorks
            ? 'Opens in Excel and Google Sheets.'
            : 'Only "Products" and "Everything" can be an Excel '
                  'file. This one is saved as CSV.',
        style: TextStyle(
          fontSize: 13,
          color: _format == 'excel' && !excelWorks
              ? AppTheme.warning(context)
              : AppTheme.textSec(context),
        ),
      ),
    ];
    final makeIt = [
      if (_error != null) ...[
        PosNotice(_error!, tone: PosTone.danger),
        const SizedBox(height: 14),
      ],
      if (_isExporting)
        const LoadingWidget(message: 'Making your file...')
      else if (_exportResult case final file?) ...[
        _ReadyFile(file.fileName),
        const SizedBox(height: 14),
        ShimmerButton(
          label: 'Save or share it',
          icon: Icons.share_rounded,
          onPressed: _shareFile,
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: _export,
          child: const Text('Make another file'),
        ),
      ] else
        ShimmerButton(
          label: 'Make the file',
          icon: Icons.download_rounded,
          onPressed: _export,
        ),
    ];

    return PageScaffold(
      maxWidth: _deskWidth,
      appBar: AppBar(
        title: AppBarTitleRow(
          icon: Icons.file_download_rounded,
          color: AppTheme.successColor,
          title: 'Export to Excel',
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _onPullRefreshCatalog,
        child: FormSides.fitsIn(context)
            // What is chosen, and beside it the kind of file with the button.
            ? FormSides(
                maxWidth: _deskWidth,
                main: [
                  Text('What do you want in the file?', style: heading),
                  const SizedBox(height: 10),
                  reports,
                ],
                side: [
                  Text('Which kind of file?', style: heading),
                  const SizedBox(height: 10),
                  GlassPanel(
                    useContentVariant: true,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: kinds,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ...makeIt,
                ],
              )
            : SingleChildScrollView(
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
                        Text('What do you want in the file?', style: heading),
                        const SizedBox(height: 10),
                        reports,
                        const SizedBox(height: 22),
                        Text('Which kind of file?', style: heading),
                        const SizedBox(height: 10),
                        ...kinds,
                        const SizedBox(height: 24),
                        ...makeIt,
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  /// Four choices and a button need no more on a computer.
  static const double _deskWidth = 1040;
}

/// Says which one of a few is chosen.
class _Chosen extends StatelessWidget {
  const _Chosen(this.chosen);

  final bool chosen;

  @override
  Widget build(BuildContext context) => Icon(
    chosen ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
    size: 24,
    color: chosen ? AppTheme.primary(context) : AppTheme.iconMute(context),
  );
}

class _ReadyFile extends StatelessWidget {
  const _ReadyFile(this.fileName);

  final String fileName;

  @override
  Widget build(BuildContext context) => FadeSlideIn(
    child: GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          const ToyBlock(
            icon: Icons.check_rounded,
            color: AppTheme.successColor,
            size: 44,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your file is ready',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 2),
                Text(
                  fileName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: AppTheme.textSec(context),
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
