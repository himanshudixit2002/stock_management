import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../models/product_model.dart';

/// The picture a product gets without anybody taking a photo: an icon picked
/// from its name, on a colour picked from its category.
///
/// A list of names all looks alike. A cup, a bottle and a biscuit can be told
/// apart before the words are read, also by somebody who reads slowly.
class ProductLook {
  const ProductLook(this.icon, this.letter, this._tone);

  factory ProductLook.of(ProductModel product) => ProductLook.named(
    product.name,
    category: product.categoryName,
    group: product.categoryId,
  );

  factory ProductLook.named(
    String name, {
    String category = '',
    String group = '',
  }) {
    final trimmed = name.trim();
    final key = group.isNotEmpty ? group : category.toLowerCase();
    return ProductLook(
      _iconFor(trimmed) ?? _iconFor(category),
      trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase(),
      key.isEmpty ? _toneOf(trimmed.toLowerCase()) : _toneOf(key),
    );
  }

  /// Null when no word was known: then [letter] is shown.
  final IconData? icon;
  final String letter;
  final int _tone;

  Color color(BuildContext context) {
    final ramp = AppTheme.chartRamp(context);
    return ramp[_tone % ramp.length];
  }

  /// The same for the same text on every device and every run, which
  /// [String.hashCode] does not promise.
  static int _toneOf(String text) =>
      text.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x3fffffff);

  static final Map<String, IconData?> _known = {};

  static IconData? _iconFor(String text) {
    final key = text.toLowerCase();
    if (key.isEmpty) return null;
    if (_known.containsKey(key)) return _known[key];
    if (_known.length > 5000) _known.clear();
    final words = key
        .split(RegExp(r'[^a-z\u0900-\u097f]+'))
        .where((w) => w.length > 1)
        .toSet();
    // The last word usually says what it is: "coconut hair oil" is an oil,
    // "tea biscuit" is a biscuit. So the later word wins.
    IconData? found;
    var at = -1;
    for (final (icon, names) in _words) {
      for (final name in names) {
        if (!words.contains(name) && !words.contains('${name}s')) continue;
        final position = key.lastIndexOf(name);
        if (position > at) {
          at = position;
          found = icon;
        }
      }
    }
    return _known[key] = found;
  }

  static const List<(IconData, List<String>)> _words = [
    // Food and drink
    (Icons.local_cafe_rounded, ['tea', 'chai', 'coffee', 'चाय', 'कॉफी']),
    (
      Icons.local_drink_rounded,
      [
        'drink',
        'juice',
        'cola',
        'soda',
        'coke',
        'pepsi',
        'sprite',
        'water',
        'sharbat',
        'lassi',
        'beverage',
        'beverages',
        'पानी',
        'milk',
        'doodh',
        'दूध',
        'buttermilk',
        'chaas',
      ],
    ),
    (
      Icons.cookie_rounded,
      [
        'biscuit',
        'cookie',
        'cookies',
        'rusk',
        'parle',
        'oreo',
        'toast',
        'wafer',
        'बिस्कुट',
      ],
    ),
    (
      Icons.fastfood_rounded,
      [
        'chips',
        'lays',
        'snacks',
        'namkeen',
        'snack',
        'bhujia',
        'kurkure',
        'papad',
        'mixture',
        'popcorn',
        'peanut',
        'chana',
        'नमकीन',
      ],
    ),
    (
      Icons.ramen_dining_rounded,
      ['noodle', 'maggi', 'pasta', 'macaroni', 'vermicelli', 'sewai', 'soup'],
    ),
    (
      Icons.rice_bowl_rounded,
      [
        'rice',
        'chawal',
        'poha',
        'dal',
        'daal',
        'rajma',
        'chole',
        'grain',
        'staple',
        'pulse',
        'चावल',
        'दाल',
      ],
    ),
    (
      Icons.bakery_dining_rounded,
      ['bread', 'pav', 'bun', 'bakery', 'cake', 'pastry', 'croissant'],
    ),
    (
      Icons.grass_rounded,
      [
        'atta',
        'staples',
        'flour',
        'maida',
        'wheat',
        'besan',
        'suji',
        'rava',
        'sooji',
        'seed',
        'fertilizer',
        'fertiliser',
        'आटा',
        'plant',
      ],
    ),
    (
      Icons.grain_rounded,
      ['sugar', 'salt', 'chini', 'namak', 'jaggery', 'gur', 'चीनी', 'नमक'],
    ),
    (
      Icons.local_fire_department_rounded,
      [
        'masala',
        'spice',
        'mirch',
        'chilli',
        'haldi',
        'turmeric',
        'jeera',
        'pepper',
        'agarbatti',
        'incense',
        'matchbox',
        'candle',
        'मसाला',
      ],
    ),
    (
      Icons.water_drop_rounded,
      ['oil', 'ghee', 'tel', 'honey', 'vinegar', 'syrup', 'तेल', 'घी'],
    ),
    (Icons.egg_rounded, ['egg', 'anda', 'अंडा']),
    (Icons.icecream_rounded, ['icecream', 'ice', 'kulfi']),
    (
      Icons.breakfast_dining_rounded,
      ['curd', 'dahi', 'cheese', 'butter', 'paneer', 'dairy'],
    ),
    (
      Icons.cake_rounded,
      ['chocolate', 'candy', 'toffee', 'sweet', 'mithai', 'laddu', 'cadbury'],
    ),
    (
      Icons.eco_rounded,
      [
        'vegetable',
        'fruit',
        'potato',
        'onion',
        'tomato',
        'mango',
        'apple',
        'banana',
        'sabzi',
        'kaju',
        'almond',
        'badam',
        'raisin',
        'dry',
      ],
    ),
    (Icons.set_meal_rounded, ['fish', 'meat', 'chicken', 'mutton']),
    // Home and care
    (
      Icons.soap_rounded,
      ['soap', 'sabun', 'handwash', 'wash', 'bodywash', 'साबुन'],
    ),
    (
      Icons.sanitizer_rounded,
      ['shampoo', 'conditioner', 'lotion', 'sanitizer', 'sanitiser', 'gel'],
    ),
    (
      Icons.cleaning_services_rounded,
      [
        'cleaner',
        'phenyl',
        'harpic',
        'lizol',
        'broom',
        'jhadu',
        'mop',
        'brush',
        'scrub',
        'dishwash',
        'vim',
        'household',
      ],
    ),
    (
      Icons.local_laundry_service_rounded,
      ['detergent', 'surf', 'washing', 'laundry', 'bleach'],
    ),
    (
      Icons.clean_hands_rounded,
      [
        'toothpaste',
        'colgate',
        'pepsodent',
        'toothbrush',
        'razor',
        'blade',
        'shaving',
      ],
    ),
    (
      Icons.spa_rounded,
      [
        'face',

        'talc',
        'perfume',
        'deo',
        'cosmetic',
        'lipstick',
        'kajal',
        'beauty',
        'care',
        'mehendi',
      ],
    ),
    (Icons.child_care_rounded, ['diaper', 'baby', 'cerelac']),
    (
      Icons.medication_rounded,
      [
        'tablet',
        'capsule',
        'medicine',
        'paracetamol',
        'dolo',
        'balm',
        'bandage',
        'pharma',
        'dawai',
        'दवा',
      ],
    ),
    // Clothes and things worn
    (
      Icons.checkroom_rounded,
      [
        'shirt',
        'tshirt',
        'kurta',
        'saree',
        'jeans',
        'pant',
        'trouser',
        'dress',
        'jacket',
        'sweater',
        'cloth',
        'fabric',
        'garment',
        'sock',
        'towel',
        'dupatta',
        'legging',
      ],
    ),
    (Icons.ice_skating_rounded, ['shoe', 'sandal', 'slipper', 'chappal']),
    (Icons.watch_rounded, ['watch', 'ghadi']),
    (
      Icons.diamond_rounded,
      ['gold', 'silver', 'ring', 'necklace', 'bangle', 'earring', 'jewel'],
    ),
    (Icons.backpack_rounded, ['bag', 'backpack', 'purse', 'wallet', 'belt']),
    // Electronics
    (Icons.smartphone_rounded, ['mobile', 'phone', 'smartphone', 'iphone']),
    (
      Icons.headphones_rounded,
      ['earphone', 'headphone', 'earbud', 'speaker', 'airpod'],
    ),
    (
      Icons.cable_rounded,
      ['charger', 'cable', 'adapter', 'wire', 'usb', 'extension', 'plug'],
    ),
    (Icons.battery_charging_full_rounded, ['battery', 'powerbank', 'cell']),
    (Icons.lightbulb_rounded, ['bulb', 'led', 'light', 'lamp', 'torch']),
    (Icons.laptop_rounded, ['laptop', 'computer', 'keyboard', 'mouse']),
    (Icons.tv_rounded, ['tv', 'monitor', 'television']),
    (Icons.mode_fan_off_rounded, ['fan', 'cooler', 'ac']),
    // Building and repair
    (
      Icons.hardware_rounded,
      [
        'hammer',
        'nail',
        'screw',
        'bolt',
        'nut',
        'drill',
        'spanner',
        'plier',
        'tool',
        'hinge',
        'lock',
      ],
    ),
    (Icons.plumbing_rounded, ['pipe', 'tap', 'valve', 'fitting', 'pvc']),
    (Icons.format_paint_rounded, ['paint', 'primer', 'putty', 'varnish']),
    (Icons.foundation_rounded, ['cement', 'brick', 'tile', 'sand', 'steel']),
    (
      Icons.build_rounded,
      ['brake', 'clutch', 'filter', 'bearing', 'spare', 'spark', 'gear'],
    ),
    (Icons.tire_repair_rounded, ['tyre', 'tire', 'tube', 'wheel']),
    (Icons.opacity_rounded, ['engine', 'lubricant', 'coolant', 'grease']),
    // Office, school, home
    (
      Icons.menu_book_rounded,
      ['book', 'notebook', 'copy', 'register', 'diary', 'paper'],
    ),
    (
      Icons.edit_rounded,
      ['pen', 'pencil', 'marker', 'eraser', 'crayon', 'sharpener'],
    ),
    (Icons.toys_rounded, ['toy', 'doll', 'game', 'puzzle', 'ball']),
    (Icons.sports_cricket_rounded, ['bat', 'cricket', 'sport']),
    (
      Icons.chair_rounded,
      ['chair', 'table', 'sofa', 'furniture', 'stool', 'almirah'],
    ),
    (Icons.bed_rounded, ['bed', 'mattress', 'pillow', 'bedsheet', 'blanket']),
    (
      Icons.kitchen_rounded,
      [
        'cooker',
        'kadai',
        'pan',
        'tawa',
        'utensil',
        'plate',
        'spoon',
        'glass',
        'bottle',
        'tiffin',
        'mixer',
        'fridge',
        'bucket',
        'container',
      ],
    ),
    (Icons.card_giftcard_rounded, ['gift', 'hamper']),
    (Icons.local_florist_rounded, ['flower', 'bouquet', 'garland']),
    (Icons.pets_rounded, ['pet', 'dog', 'cat', 'pedigree']),
    (Icons.smoking_rooms_rounded, ['cigarette', 'bidi', 'tobacco', 'gutkha']),
    (Icons.inventory_rounded, ['packing', 'tape', 'carton']),
  ];
}
