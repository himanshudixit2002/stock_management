import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../models/category_model.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/success_overlay.dart';
import '../../config/theme.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../config/permissions.dart';
import '../../utils/debouncer.dart';

class CategoryScreen extends StatefulWidget {
  const CategoryScreen({super.key});

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  /// Few and short columns. Wider, a name and its figure are far apart.
  static const double _deskWidth = 1064;

  final _searchController = TextEditingController();
  String _searchQuery = '';
  final _searchDebounce = Debouncer();

  @override
  void dispose() {
    _searchController.dispose();
    _searchDebounce.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce.run(() {
      if (!mounted) return;
      setState(() => _searchQuery = value.trim().toLowerCase());
    });
  }

  @override
  Widget build(BuildContext context) {
    final categoryProvider = context.watch<CategoryProvider>();
    final productProvider = context.watch<ProductProvider>();
    final user = context.watch<AuthProvider>().currentUser;
    final canManageCategories =
        user?.hasPermission(AppPermissions.manageCategories) ?? false;
    final productCounts = productProvider.productCountByCategory;
    final categories = categoryProvider.categories;

    final filtered = _searchQuery.isEmpty
        ? categories
        : categories
              .where((c) => c.name.toLowerCase().contains(_searchQuery))
              .toList();
    final desk = Desk.of(context);
    final side = desk
        ? Responsive.horizontalPadding(context)
        : Responsive.sideInPage(context, 860);
    final search = TextField(
      controller: _searchController,
      onChanged: _onSearchChanged,
      decoration: InputDecoration(
        hintText: 'Search categories...',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.clear_rounded),
                onPressed: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
              )
            : null,
        isDense: desk,
        contentPadding: desk ? const EdgeInsets.symmetric(vertical: 12) : null,
      ),
    );

    return AppScreenScaffold(
      icon: Icons.category_rounded,
      title: 'Categories (${categories.length})',
      maxWidth: _deskWidth,
      shimmerLayout: ShimmerLayout.listTile,
      isLoading: categoryProvider.isLoading,
      isEmpty: categories.isEmpty,
      emptyState: EmptyStateWidget(
        icon: Icons.category_rounded,
        title: 'No categories yet',
        subtitle:
            'Put things of one kind together, like snacks or soap. They are '
            'easier to find then.',
        buttonText: canManageCategories ? 'Add category' : null,
        onButtonPressed: canManageCategories
            ? () => _showAddEditDialog(context)
            : null,
      ),
      floatingActionButton: canManageCategories && categories.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => _showAddEditDialog(context),
              tooltip: 'Add Category',
              icon: const Icon(Icons.add_rounded),
              label: Text(desk ? 'Add category' : 'Add'),
            )
          : null,
      body: Column(
        children: [
          if (desk)
            ListTools(search: search)
          else
            Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 8),
              child: search,
            ),
          Expanded(
            child: filtered.isEmpty
                ? NotFoundState(
                    title: 'Nothing found',
                    message: 'No category has "$_searchQuery" in its name.',
                  )
                : RefreshIndicator(
                    color: AppTheme.primary(context),
                    onRefresh: () async {
                      categoryProvider.initialize(
                        companyId: user?.companyId ?? '',
                      );
                      await Future.delayed(const Duration(milliseconds: 500));
                    },
                    child: desk
                        ? _table(filtered, productCounts, canManageCategories)
                        : ListView.builder(
                            padding: EdgeInsets.fromLTRB(side, 4, side, 96),
                            itemCount: filtered.length,
                            itemBuilder: (context, index) {
                              final cat = filtered[index];
                              return AnimatedListItem(
                                index: index,
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _CategoryCard(
                                    category: cat,
                                    products: productCounts[cat.name] ?? 0,
                                    onEdit: canManageCategories
                                        ? () => _showAddEditDialog(
                                            context,
                                            category: cat,
                                          )
                                        : null,
                                    onDelete: canManageCategories
                                        ? () => _confirmDelete(context, cat)
                                        : null,
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _table(
    List<CategoryModel> categories,
    Map<String, int> counts,
    bool canManage,
  ) {
    // Of the goods in each, how many are at their limit.
    final low = <String, int>{};
    for (final p in context.watch<ProductProvider>().analyticsProducts) {
      if (p.needsReorder) {
        low[p.categoryName] = (low[p.categoryName] ?? 0) + 1;
      }
    }
    return Records<CategoryModel>(
      top: 4,
      records: categories,
      idOf: (cat) => cat.id,
      onOpen: canManage
          ? (cat) => _showAddEditDialog(context, category: cat)
          : null,
      columns: [
        RecordColumn(
          'Category',
          flex: 2,
          by: (cat) => cat.name.toLowerCase(),
          cell: (context, cat) => NameCell(
            cat.name,
            picture: ProductAvatar(
              look: ProductLook.named(cat.name, category: cat.name),
              size: 36,
            ),
            line: Records.roomFor(context, 720) ? null : cat.description,
          ),
        ),
        if (categories.any((cat) => cat.description.isNotEmpty))
          RecordColumn(
            'What is in it',
            flex: 3,
            from: 720,
            cell: (_, cat) => TextCell(cat.description),
          ),
        RecordColumn(
          'Added on',
          width: 100,
          from: 900,
          by: (cat) => cat.createdAt,
          cell: (_, cat) => TextCell(AppDates.day.format(cat.createdAt)),
        ),
        RecordColumn(
          'Products',
          width: 76,
          end: true,
          by: (cat) => counts[cat.name] ?? 0,
          cell: (_, cat) => FigureCell('${counts[cat.name] ?? 0}'),
        ),
        if (low.isNotEmpty)
          RecordColumn(
            'Running low',
            width: 90,
            end: true,
            by: (cat) => low[cat.name] ?? 0,
            cell: (context, cat) => FigureCell(
              low[cat.name] == null ? null : '${low[cat.name]}',
              color: AppTheme.warning(context),
            ),
          ),
        if (canManage)
          RecordColumn(
            '',
            width: 40,
            cell: (_, cat) => _CategoryMenu(
              onEdit: () => _showAddEditDialog(context, category: cat),
              onDelete: () => _confirmDelete(context, cat),
            ),
          ),
      ],
      card: (_, cat) => _CategoryCard(
        category: cat,
        products: counts[cat.name] ?? 0,
        onEdit: canManage
            ? () => _showAddEditDialog(context, category: cat)
            : null,
        onDelete: canManage ? () => _confirmDelete(context, cat) : null,
      ),
    );
  }

  Future<void> _showAddEditDialog(
    BuildContext context, {
    CategoryModel? category,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _CategoryDialog(category: category),
    );
    if (saved != true || !context.mounted) return;
    unawaited(
      showSuccessOverlay(
        context,
        message: category == null ? 'Added!' : 'Updated!',
        popAfter: false,
      ),
    );
  }

  void _confirmDelete(BuildContext context, CategoryModel category) {
    final productProvider = context.read<ProductProvider>();
    final productsUsingCategory = productProvider.allProducts
        .where((p) => p.categoryId == category.id)
        .length;

    bool isDeleting = false;
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Delete "${category.name}"?'),
          content: Text(
            productsUsingCategory == 0
                ? 'No product is in it.'
                : productsUsingCategory == 1
                ? '1 product is in it. Put it in another category first, then '
                      'you can delete this one.'
                : '$productsUsingCategory products are in it. Put them in '
                      'another category first, then you can delete this one.',
            style: productsUsingCategory == 0
                ? null
                : TextStyle(color: AppTheme.danger(context)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: isDeleting
                  ? null
                  : () async {
                      setDialogState(() => isDeleting = true);
                      HapticFeedback.heavyImpact();
                      final success = await context
                          .read<CategoryProvider>()
                          .deleteCategory(category.id);

                      if (context.mounted) {
                        Navigator.pop(context);
                        if (success) {
                          showSuccessOverlay(
                            context,
                            message: 'Deleted!',
                            popAfter: false,
                          );
                        } else {
                          final provider = context.read<CategoryProvider>();
                          showErrorSnackBar(
                            context,
                            provider.errorMessage ?? 'Cannot delete',
                          );
                        }
                      }
                    },
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(88, 44),
                foregroundColor: AppTheme.danger(context),
              ),
              child: isDeleting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Delete'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The name of a category and what is in it. Gives back true when it is saved.
class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({this.category});

  /// Null for a new one.
  final CategoryModel? category;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.category?.name);
  late final _about = TextEditingController(text: widget.category?.description);
  bool _saving = false;

  /// Why it was not saved. Told here, where the person looks: the page behind
  /// is dark, and the keyboard covers its lower half.
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _problem = null;
    });

    final old = widget.category;
    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<CategoryProvider>();
    final products = context.read<ProductProvider>();
    final saved = old == null
        ? await provider.addCategory(
                _name.text.trim(),
                description: _about.text.trim(),
                userId: user?.uid ?? '',
                userName: user?.name ?? '',
              ) !=
              null
        : await provider.updateCategory(
            old.copyWith(
              name: _name.text.trim(),
              description: _about.text.trim(),
              updatedBy: user?.uid ?? '',
              updatedByName: user?.name ?? '',
              updatedAt: DateTime.now(),
            ),
          );

    // The products carry the name of their category.
    if (saved && old != null) unawaited(products.refreshProducts());
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _problem = provider.errorMessage ?? 'Could not save. Try again.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.category != null;
    return AlertDialog(
      scrollable: true,
      // Without the least width it was as narrow as its title.
      constraints: const BoxConstraints(minWidth: 320, maxWidth: 440),
      title: Text(isEditing ? 'Edit category' : 'Add category'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _name,
              autofocus: true,
              textInputAction: TextInputAction.next,
              scrollPadding: const EdgeInsets.only(bottom: 100),
              decoration: const InputDecoration(
                labelText: 'Name *',
                hintText: 'Like: Snacks',
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter a name'
                  : context.read<CategoryProvider>().validateCategoryName(
                      value,
                      excludeId: widget.category?.id,
                    ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _about,
              decoration: const InputDecoration(
                labelText: 'What is in it (optional)',
                alignLabelWithHint: true,
              ),
              maxLines: 2,
            ),
            if (_problem case final problem?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    problem,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.danger(context),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(minimumSize: const Size(88, 44)),
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(isEditing ? 'Save' : 'Add'),
        ),
      ],
    );
  }
}

/// One category: a toy of what is in it, and how many products that is.
class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.category,
    required this.products,
    this.onEdit,
    this.onDelete,
  });

  final CategoryModel category;
  final int products;

  /// Null for somebody who may not change categories.
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => RecordCard(
    leading: ProductAvatar(
      look: ProductLook.named(category.name, category: category.name),
      size: 50,
    ),
    title: category.name,
    subtitle: category.description,
    amount: '$products',
    note: products == 1 ? 'product' : 'products',
    trailing: onEdit == null
        ? null
        : _CategoryMenu(onEdit: onEdit, onDelete: onDelete),
  );
}

class _CategoryMenu extends StatelessWidget {
  const _CategoryMenu({required this.onEdit, required this.onDelete});

  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    onSelected: (value) {
      if (value == 'edit') {
        onEdit?.call();
      } else if (value == 'delete') {
        onDelete?.call();
      }
    },
    itemBuilder: (_) => [
      const PopupMenuItem(
        value: 'edit',
        child: Row(
          children: [
            Icon(Icons.edit_rounded, size: 18),
            SizedBox(width: 8),
            Text('Edit'),
          ],
        ),
      ),
      PopupMenuItem(
        value: 'delete',
        child: Row(
          children: [
            Icon(
              Icons.delete_rounded,
              size: 18,
              color: AppTheme.danger(context),
            ),
            const SizedBox(width: 8),
            Text('Delete', style: TextStyle(color: AppTheme.danger(context))),
          ],
        ),
      ),
    ],
  );
}
