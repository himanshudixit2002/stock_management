import 'dart:async';
import 'package:flutter/material.dart';
import '../models/category_model.dart';
import '../services/database_service.dart';
import '../services/unsent_changes.dart';
import '../utils/category_tree.dart';
import '../utils/error_helpers.dart';
import '../utils/name_order.dart';
import '../utils/same_name.dart';

class CategoryProvider extends ChangeNotifier {
  CategoryProvider({DatabaseService? databaseService})
    : _databaseService = databaseService ?? DatabaseService();

  final DatabaseService _databaseService;

  List<CategoryModel> _categories = [];
  bool _isLoading = false;
  String? _errorMessage;

  StreamSubscription? _categoriesSubscription;

  List<CategoryModel> get categories => _categories;
  bool get isLoading => _isLoading;

  /// The ids there are. Null while nobody can say that one is missing: they are
  /// loading, or did not load, or there are none at all.
  Set<String>? get idsIfLoaded => _isLoading || categories.isEmpty
      ? null
      : {for (final c in categories) c.id};
  String? get errorMessage => _errorMessage;

  /// The database puts all capitals first, and "biscuits" behind "Zandu".
  static List<CategoryModel> _inOrder(List<CategoryModel> categories) =>
      [...categories]..sort((a, b) => compareNames(a.name, b.name));

  void _take(List<CategoryModel> categories) {
    _categories = _inOrder(categories);
    CategoryTree.now = CategoryTree(_categories);
  }

  void reset() {
    _categoriesSubscription?.cancel();
    _categoriesSubscription = null;
    _take(const []);
    _isLoading = false;
    _errorMessage = null;
    notifyListeners();
  }

  void initialize({required String companyId}) {
    _databaseService.setCompanyId(companyId);
    _categoriesSubscription?.cancel();
    _isLoading = true;
    notifyListeners();

    _categoriesSubscription = _databaseService.getCategories().listen(
      (categories) {
        _take(categories);
        _errorMessage = null;
        _isLoading = false;
        notifyListeners();
      },
      onError: (error) {
        _errorMessage = friendlyError(
          error,
          fallback: 'Could not load categories.',
        );
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  /// A new category, with its id, before anything is saved.
  CategoryModel fresh(
    String name, {
    String description = '',
    String userId = '',
    String userName = '',
  }) {
    final now = DateTime.now();
    return CategoryModel(
      id: _databaseService.newCategoryId(),
      name: name.trim(),
      description: description,
      createdAt: now,
      updatedAt: now,
      createdBy: userId,
      createdByName: userName,
      updatedBy: userId,
      updatedByName: userName,
    );
  }

  /// The category called [name]: a new one, or the one that is there already in
  /// other letters. The product form, a file and Nova each made "biscuits"
  /// beside "Biscuits".
  Future<CategoryModel?> addCategory(
    String name, {
    String description = '',
    String userId = '',
    String userName = '',
  }) async {
    _errorMessage = null;
    final there = _categories
        .where((c) => sameLetters(c.name, name))
        .firstOrNull;
    if (there != null) return there;
    Object? refused;
    try {
      final category = fresh(
        name,
        description: description,
        userId: userId,
        userName: userName,
      );
      final saved = await UnsentChanges.instance.keep(
        _databaseService.putCategory(category).then((_) => true).catchError((
          Object error,
        ) {
          refused = error;
          return false;
        }),
      );
      if (saved) return category;
    } catch (e) {
      refused = e;
    }
    _errorMessage = friendlyError(
      refused ?? '',
      fallback: 'Could not save the category.',
    );
    notifyListeners();
    return null;
  }

  Future<bool> updateCategory(CategoryModel category) async {
    try {
      _errorMessage = null;
      await _databaseService.updateCategory(
        category,
        renamed: getCategoryById(category.id)?.name != category.name,
      );
      return true;
    } catch (e) {
      _errorMessage = friendlyError(
        e,
        fallback: 'Could not save the category.',
      );
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteCategory(String categoryId) async {
    try {
      _errorMessage = null;
      await _databaseService.deleteCategory(categoryId);
      return true;
    } catch (e) {
      _errorMessage = friendlyError(
        e,
        fallback: 'Could not save the category.',
      );
      notifyListeners();
      return false;
    }
  }

  CategoryModel? getCategoryById(String id) {
    for (final c in _categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Returns an error string if a category with the same name already exists,
  /// or null if the name is available. [excludeId] skips self when editing.
  String? validateCategoryName(String name, {String? excludeId}) {
    final there = _categories
        .where((c) => c.id != excludeId && sameLetters(c.name, name))
        .firstOrNull;
    return there == null ? null : 'You have "${there.name}" already.';
  }

  Map<String, CategoryModel> getCategoryNameMap() {
    final map = <String, CategoryModel>{};
    for (var category in _categories) {
      map[category.name.toLowerCase()] = category;
    }
    return map;
  }

  /// One-shot Firestore read to refresh categories. Useful after bulk writes
  /// where the stream listener may not have fired yet.
  Future<Map<String, CategoryModel>> fetchCategoryNameMap() async {
    final categories = await _databaseService.getCategoriesOnce();
    _take(categories);
    notifyListeners();
    final map = <String, CategoryModel>{};
    for (var category in categories) {
      map[category.name.toLowerCase()] = category;
    }
    return map;
  }

  @override
  void dispose() {
    _categoriesSubscription?.cancel();
    super.dispose();
  }
}
