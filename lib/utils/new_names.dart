import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../config/permissions.dart';
import '../models/category_model.dart';
import '../providers/auth_provider.dart';
import '../providers/category_provider.dart';
import '../providers/settings_provider.dart';
import 'dialogs.dart';
import 'validators.dart';

/// Who may put a new name on a list, and the question that asks for one. Every
/// page that lets a person choose from a list asks here.

bool _may(BuildContext context, List<String> any) =>
    context.read<AuthProvider>().currentUser?.hasAnyPermission(any) ?? false;

/// A place is said by whoever runs the shop.
bool mayAddPlace(BuildContext context) =>
    _may(context, const [AppPermissions.manageCompanySettings]);

/// A company or a size by whoever writes the products down.
bool mayAddMakerOrSize(BuildContext context) => _may(context, const [
  AppPermissions.manageCompanySettings,
  AppPermissions.addProducts,
  AppPermissions.editProducts,
]);

bool mayAddCategory(BuildContext context) =>
    _may(context, const [AppPermissions.manageCategories]);

/// The place to go on with, or null when it was closed.
Future<String?> askNewPlace(BuildContext context) {
  final settings = context.read<SettingsProvider>();
  return showAddNameDialog(
    context,
    title: 'A new place',
    labelText: 'What do you call it?',
    hint: 'Godown, Shop No. 2',
    validator: validateLocationName,
    names: settings.locations,
    onAdd: settings.addLocation,
    whyNot: () => settings.errorMessage,
  );
}

Future<String?> askNewCompany(BuildContext context) {
  final settings = context.read<SettingsProvider>();
  return showAddNameDialog(
    context,
    title: 'A new company',
    labelText: 'Who makes it?',
    hint: 'Tata, Parle',
    names: settings.companies,
    onAdd: settings.addCompany,
    whyNot: () => settings.errorMessage,
  );
}

Future<String?> askNewSize(BuildContext context) {
  final settings = context.read<SettingsProvider>();
  return showAddNameDialog(
    context,
    title: 'A new size or type',
    labelText: 'Size or type',
    hint: 'XL, 500 g, red',
    names: settings.sizes,
    onAdd: settings.addSize,
    whyNot: () => settings.errorMessage,
  );
}

/// The category to go on with: a new one, or the one that was there.
Future<CategoryModel?> askNewCategory(BuildContext context) async {
  final categories = context.read<CategoryProvider>();
  final user = context.read<AuthProvider>().currentUser;
  CategoryModel? made;
  final name = await showAddNameDialog(
    context,
    title: 'A new category',
    labelText: 'What is in it?',
    hint: 'Biscuits, Soap',
    names: [for (final c in categories.categories) c.name],
    goods: true,
    onAdd: (name) async {
      made = await categories.addCategory(
        name,
        userId: user?.uid ?? '',
        userName: user?.name ?? '',
      );
      return made != null;
    },
    whyNot: () => categories.errorMessage,
  );
  if (name == null) return null;
  return made ?? categories.categories.where((c) => c.name == name).firstOrNull;
}
