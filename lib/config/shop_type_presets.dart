import 'package:flutter/material.dart';

/// Day-1 shop types offered on the one-screen onboarding picker.
///
/// Each preset seeds categories, units, a default location, and optional
/// sub-categories into the existing company settings / category collections.
/// Unknown or missing `settings.shopType` values are ignored so older
/// workspaces keep loading unchanged.
enum ShopType {
  kirana,
  pharmacy,
  hardware,
  generalRetail,
}

class ShopTypePreset {
  final ShopType type;
  final String id;
  final String label;
  final String subtitle;
  final IconData icon;
  final String defaultLocation;
  final List<String> categories;
  final List<String> units;
  final List<String> sizes;

  const ShopTypePreset({
    required this.type,
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.defaultLocation,
    required this.categories,
    required this.units,
    this.sizes = const [],
  });
}

const List<ShopTypePreset> kShopTypePresets = [
  ShopTypePreset(
    type: ShopType.kirana,
    id: 'kirana',
    label: 'Kirana / Grocery',
    subtitle: 'Daily staples, snacks, and household goods',
    icon: Icons.local_grocery_store_outlined,
    defaultLocation: 'Shop Floor',
    categories: [
      'Staples',
      'Snacks',
      'Beverages',
      'Dairy',
      'Personal Care',
      'Household',
    ],
    units: ['pcs', 'kg', 'g', 'ltr', 'ml', 'pack', 'dozen'],
    sizes: ['Small', 'Medium', 'Large'],
  ),
  ShopTypePreset(
    type: ShopType.pharmacy,
    id: 'pharmacy',
    label: 'Pharmacy / Medical',
    subtitle: 'Medicines, OTC, and healthcare products',
    icon: Icons.local_pharmacy_outlined,
    defaultLocation: 'Dispensary',
    categories: [
      'Tablets',
      'Syrups',
      'OTC',
      'Surgical',
      'Personal Care',
      'Baby Care',
    ],
    units: ['pcs', 'strip', 'bottle', 'tube', 'box', 'vial'],
    sizes: ['Strip', 'Bottle', 'Tube'],
  ),
  ShopTypePreset(
    type: ShopType.hardware,
    id: 'hardware',
    label: 'Hardware / Spare Parts',
    subtitle: 'Tools, fittings, electricals, and spares',
    icon: Icons.handyman_outlined,
    defaultLocation: 'Main Store',
    categories: [
      'Tools',
      'Electrical',
      'Plumbing',
      'Fasteners',
      'Paint',
      'Spare Parts',
    ],
    units: ['pcs', 'kg', 'meter', 'ft', 'set', 'box', 'pack'],
    sizes: ['Small', 'Medium', 'Large'],
  ),
  ShopTypePreset(
    type: ShopType.generalRetail,
    id: 'general_retail',
    label: 'General Retail',
    subtitle: 'Mixed catalog for a typical retail counter',
    icon: Icons.storefront_outlined,
    defaultLocation: 'Main',
    categories: [
      'General',
      'Electronics',
      'Apparel',
      'Home',
      'Accessories',
    ],
    units: ['pcs', 'kg', 'ltr', 'box', 'pack', 'dozen', 'set'],
    sizes: ['S', 'M', 'L', 'XL'],
  ),
];

ShopTypePreset? shopTypePresetById(String? id) {
  final trimmed = id?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  for (final preset in kShopTypePresets) {
    if (preset.id == trimmed) return preset;
  }
  return null;
}
