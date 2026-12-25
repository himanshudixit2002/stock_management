import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../models/product_model.dart';

/// The picture a product gets without anybody taking a photo: a painted toy
/// picked from its name, or its first letter on a block when the name says
/// nothing.
///
/// A list of names all looks alike. A cup, a bottle and a biscuit can be told
/// apart before the words are read, also by somebody who reads slowly.
class ProductLook {
  const ProductLook(this.icon, this.toy, this.letter, this._tone);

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
    final kind = _kindOf(trimmed) ?? _kindOf(category);
    return ProductLook(
      kind?.$1,
      kind?.$2,
      trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase(),
      key.isEmpty ? _toneOf(trimmed.toLowerCase()) : _toneOf(key),
    );
  }

  /// For a person or a firm: always the letter. "Suraj Home Appliances" is not
  /// a plug.
  factory ProductLook.letterOf(String name) {
    final trimmed = name.trim();
    return ProductLook(
      null,
      null,
      trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase(),
      _toneOf(trimmed.toLowerCase()),
    );
  }

  /// Null when no word was known: then [letter] is shown.
  final IconData? icon;

  /// Its toy, by the ids in `lib/widgets/brand/toys.dart`. Null with [icon].
  final String? toy;
  final String letter;
  final int _tone;

  /// The paint of the letter's block, the same by day and by night.
  Color get paint =>
      AppTheme.chartRampLight[_tone % AppTheme.chartRampLight.length];

  /// Every toy a product can get, for a test to check that each is drawn.
  @visibleForTesting
  static Set<String> get toysUsed => {for (final (_, toy, _) in _words) toy};

  /// The same for the same text on every device and every run, which
  /// [String.hashCode] does not promise.
  static int _toneOf(String text) =>
      text.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x3fffffff);

  static final Map<String, (IconData, String)?> _known = {};

  static (IconData, String)? _kindOf(String text) {
    final key = text.toLowerCase();
    if (key.isEmpty) return null;
    if (_known.containsKey(key)) return _known[key];
    if (_known.length > 5000) _known.clear();
    for (final MapEntry(key: toy, value: names) in _wholeNames.entries) {
      if (!names.any((name) => ' $key '.contains(' $name '))) continue;
      final (icon, _, _) = _words.firstWhere((w) => w.$2 == toy);
      return _known[key] = (icon, toy);
    }
    final words = key
        .split(RegExp(r'[^a-z\u0900-\u097f]+'))
        .where((w) => w.length > 1)
        .toSet();
    // The last word usually says what it is: "coconut hair oil" is an oil,
    // "tea biscuit" is a biscuit. So the later word wins.
    (IconData, String)? found;
    var at = -1;
    for (final (icon, toy, names) in _words) {
      for (final name in names) {
        if (!words.contains(name) && !words.contains('${name}s')) continue;
        final position = key.lastIndexOf(name);
        if (position > at) {
          at = position;
          found = (icon, toy);
        }
      }
    }
    return _known[key] = found;
  }

  /// Names that say something else than their words: there is no gold in Marie
  /// Gold and no fruit in Good Day Cashew.
  static const Map<String, List<String>> _wholeNames = {
    'biscuit': [
      'marie gold',
      'good day',
      'hide & seek',
      'hide and seek',
      'milk bikis',
      'little hearts',
      'parle g',
      'parle-g',
      'jim jam',
      'dark fantasy',
      'krack jack',
      'nutri choice',
    ],
    'shampoo': ['clinic plus', 'head & shoulders', 'head and shoulders'],
    'toothpaste': ['close up', 'dabur red', 'oral b'],
    'detergent': ['surf excel', 'tide plus', 'active wheel'],
    'noodles': ['top ramen', 'yippee'],
    'chai': ['red label', 'taj mahal', 'wagh bakri', 'tata gold'],
  };

  /// Words for things, never for how they are packed: "box", "pack" and "cream"
  /// are in the names of too many other things, and the last word wins.
  static const List<(IconData, String, List<String>)> _words = [
    // Food and drink
    (Icons.local_cafe_rounded, 'chai', ['tea', 'chai', 'चाय']),
    (
      Icons.local_cafe_rounded,
      'coffee',
      ['coffee', 'cocoa', 'horlicks', 'bournvita', 'कॉफी'],
    ),
    (
      Icons.local_drink_rounded,
      'drink',
      [
        'drink',
        'juice',
        'cola',
        'soda',
        'coke',
        'pepsi',
        'sprite',
        'sharbat',
        'squash',
        'beverage',
        'beverages',
      ],
    ),
    (Icons.local_drink_rounded, 'water', ['water', 'bisleri', 'पानी']),
    (
      Icons.local_drink_rounded,
      'milk',
      ['milk', 'doodh', 'दूध', 'buttermilk', 'chaas', 'lassi'],
    ),
    (
      Icons.cookie_rounded,
      'biscuit',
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
      'chips',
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
      'noodles',
      ['noodle', 'maggi', 'pasta', 'macaroni', 'vermicelli', 'sewai', 'soup'],
    ),
    (
      Icons.rice_bowl_rounded,
      'dal',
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
      'bread',
      ['bread', 'pav', 'bun', 'bakery', 'cake', 'pastry', 'croissant'],
    ),
    (
      Icons.grass_rounded,
      'atta',
      [
        'grocery',
        'kirana',
        'atta',
        'staples',
        'flour',
        'maida',
        'wheat',
        'besan',
        'suji',
        'rava',
        'sooji',
        'आटा',
      ],
    ),
    (
      Icons.grass_rounded,
      'sprout',
      ['seed', 'fertilizer', 'fertiliser', 'plant', 'khad', 'pesticide'],
    ),
    (
      Icons.grain_rounded,
      'salt',
      ['sugar', 'salt', 'chini', 'namak', 'jaggery', 'gur', 'चीनी', 'नमक'],
    ),
    (
      Icons.local_fire_department_rounded,
      'masala',
      [
        'ajwain',
        'elaichi',
        'garam',
        'masala',
        'spice',
        'mirch',
        'chilli',
        'haldi',
        'turmeric',
        'jeera',
        'pepper',
        'मसाला',
      ],
    ),
    (
      Icons.local_fire_department_rounded,
      'candle',
      [
        'pooja',
        'puja',
        'camphor',
        'kapoor',
        'agarbatti',
        'incense',
        'matchbox',
        'matches',
        'candle',
        'diya',
        'dhoop',
      ],
    ),
    (
      Icons.water_drop_rounded,
      'oil',
      ['oil', 'tel', 'vinegar', 'syrup', 'तेल'],
    ),
    (
      Icons.water_drop_rounded,
      'ghee',
      ['ghee', 'honey', 'shahad', 'jam', 'घी'],
    ),
    (
      Icons.water_drop_rounded,
      'achaar',
      ['achaar', 'achar', 'pickle', 'sauce', 'ketchup', 'chutney', 'अचार'],
    ),
    (Icons.egg_rounded, 'eggs', ['egg', 'anda', 'अंडा']),
    (Icons.icecream_rounded, 'icecream', ['icecream', 'ice', 'kulfi']),
    (
      Icons.breakfast_dining_rounded,
      'cheese',
      ['curd', 'dahi', 'cheese', 'butter', 'paneer', 'dairy'],
    ),
    (
      Icons.cake_rounded,
      'laddu',
      ['sweet', 'mithai', 'laddu', 'ladoo', 'barfi', 'halwa'],
    ),
    (
      Icons.cake_rounded,
      'lolly',
      ['chocolate', 'candy', 'toffee', 'cadbury', 'lollipop', 'chewing'],
    ),
    (
      Icons.eco_rounded,
      'veg',
      ['vegetable', 'potato', 'onion', 'tomato', 'sabzi'],
    ),
    (
      Icons.eco_rounded,
      'fruit',
      [
        'cashew',
        'dates',
        'anjeer',
        'kishmish',
        'fruit',
        'mango',
        'apple',
        'banana',
        'kaju',
        'almond',
        'badam',
        'raisin',
        'dry',
      ],
    ),
    (Icons.set_meal_rounded, 'fish', ['fish', 'meat', 'chicken', 'mutton']),
    // Home and care
    (Icons.soap_rounded, 'soap', ['soap', 'sabun', 'साबुन']),
    (Icons.soap_rounded, 'pump', ['handwash', 'wash', 'bodywash', 'facewash']),
    (Icons.sanitizer_rounded, 'shampoo', ['shampoo', 'conditioner', 'gel']),
    (
      Icons.sanitizer_rounded,
      'pump',
      ['lotion', 'sanitizer', 'sanitiser', 'moisturizer', 'moisturiser'],
    ),
    (
      Icons.cleaning_services_rounded,
      'spray',
      [
        'cleaner',
        'cleaning',
        'phenyl',
        'harpic',
        'lizol',
        'dishwash',
        'vim',
        'household',
      ],
    ),
    (
      Icons.cleaning_services_rounded,
      'broom',
      ['broom', 'jhadu', 'mop', 'brush', 'scrub'],
    ),
    (
      Icons.local_laundry_service_rounded,
      'detergent',
      ['detergent', 'surf', 'washing', 'laundry', 'bleach'],
    ),
    (
      Icons.clean_hands_rounded,
      'toothpaste',
      ['toothpaste', 'colgate', 'pepsodent', 'toothbrush'],
    ),
    (Icons.clean_hands_rounded, 'razor', ['razor', 'blade', 'shaving']),
    (
      Icons.spa_rounded,
      'lipstick',
      [
        'perfume',
        'deo',
        'cosmetic',
        'lipstick',
        'kajal',
        'beauty',
        'mehendi',
        'makeup',
      ],
    ),
    (Icons.spa_rounded, 'pump', ['face', 'talc', 'care']),
    (Icons.child_care_rounded, 'babybottle', ['diaper', 'baby', 'cerelac']),
    (
      Icons.medication_rounded,
      'medicine',
      [
        'medical',
        'ointment',
        'vitamin',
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
      'shirt',
      [
        'clothing',
        'clothes',
        'apparel',
        'fashion',
        'sari',
        'kurti',
        'frock',
        'shirt',
        'tshirt',
        'kurta',
        'jeans',
        'pant',
        'trouser',
        'dress',
        'jacket',
        'sweater',
        'garment',
        'sock',
        'legging',
      ],
    ),
    (
      Icons.checkroom_rounded,
      'cloth',
      ['saree', 'cloth', 'fabric', 'towel', 'dupatta', 'lungi', 'dhoti'],
    ),
    (
      Icons.ice_skating_rounded,
      'shoe',
      [
        'boot',
        'sneaker',
        'shoe',
        'sandals',
        'floaters',
        'slipper',
        'chappal',
        'footwear',
      ],
    ),
    (Icons.watch_rounded, 'watch', ['watch', 'watches', 'ghadi']),
    (
      Icons.diamond_rounded,
      'ring',
      ['gold', 'silver', 'ring', 'necklace', 'bangle', 'earring', 'jewel'],
    ),
    (
      Icons.backpack_rounded,
      'bag',
      ['bag', 'backpack', 'purse', 'wallet', 'belt'],
    ),
    // Electronics
    (
      Icons.smartphone_rounded,
      'phone',
      ['mobile', 'phone', 'smartphone', 'iphone'],
    ),
    (
      Icons.headphones_rounded,
      'headphones',
      ['earphone', 'headphone', 'earbud', 'speaker', 'airpod'],
    ),
    (
      Icons.cable_rounded,
      'plug',
      [
        'electrical',
        'electric',
        'electronics',
        'appliance',
        'charger',
        'cable',
        'adapter',
        'wire',
        'usb',
        'extension',
        'plug',
        'switch',
        'socket',
      ],
    ),
    (
      Icons.battery_charging_full_rounded,
      'battery',
      ['inverter', 'battery', 'powerbank', 'cell'],
    ),
    (
      Icons.lightbulb_rounded,
      'bulb',
      ['bulb', 'led', 'light', 'lamp', 'torch'],
    ),
    (
      Icons.laptop_rounded,
      'laptop',
      ['laptop', 'computer', 'keyboard', 'mouse'],
    ),
    (Icons.tv_rounded, 'tv', ['tv', 'monitor', 'television']),
    (Icons.mode_fan_off_rounded, 'fan', ['fan', 'cooler', 'ac']),
    // Building and repair
    (
      Icons.hardware_rounded,
      'hammer',
      [
        'hardware',
        'hammer',
        'nail',
        'screw',
        'bolt',
        'nut',
        'drill',
        'tool',
        'hinge',
      ],
    ),
    (Icons.hardware_rounded, 'spanner', ['spanner', 'plier', 'wrench']),
    (Icons.hardware_rounded, 'lock', ['lock', 'tala', 'key']),
    (Icons.plumbing_rounded, 'tap', ['pipe', 'tap', 'valve', 'fitting', 'pvc']),
    (
      Icons.format_paint_rounded,
      'paint',
      ['paint', 'primer', 'putty', 'varnish'],
    ),
    (
      Icons.foundation_rounded,
      'bricks',
      ['cement', 'brick', 'tile', 'sand', 'steel'],
    ),
    (
      Icons.build_rounded,
      'spanner',
      ['brake', 'clutch', 'filter', 'bearing', 'spare', 'spark', 'gear'],
    ),
    (Icons.tire_repair_rounded, 'tyre', ['tyre', 'tire', 'tube', 'wheel']),
    (
      Icons.opacity_rounded,
      'can',
      ['engine', 'lubricant', 'coolant', 'grease'],
    ),
    // Office, school, home
    (
      Icons.menu_book_rounded,
      'book',
      ['book', 'notebook', 'copy', 'register', 'diary', 'paper'],
    ),
    (
      Icons.edit_rounded,
      'pencils',
      [
        'office',
        'pen',
        'pencil',
        'marker',
        'eraser',
        'crayon',
        'sharpener',
        'stationery',
      ],
    ),
    (
      Icons.toys_rounded,
      'lattu',
      ['toys', 'toy', 'doll', 'game', 'puzzle', 'ball'],
    ),
    (Icons.sports_cricket_rounded, 'bat', ['bat', 'cricket', 'sport']),
    (
      Icons.chair_rounded,
      'chair',
      ['chair', 'table', 'sofa', 'furniture', 'stool', 'almirah'],
    ),
    (
      Icons.bed_rounded,
      'bed',
      [
        'bed',
        'mattress',
        'mattresses',
        'bedroom',
        'pillow',
        'bedsheet',
        'blanket',
      ],
    ),
    (
      Icons.kitchen_rounded,
      'cooker',
      [
        'kitchen',
        'kettle',
        'grinder',
        'cookware',
        'kadhai',
        'oven',
        'stove',
        'gas',
        'cooker',
        'kadai',
        'pan',
        'tawa',
        'utensil',
        'mixer',
        'fridge',
        'vessel',
      ],
    ),
    (
      Icons.kitchen_rounded,
      'tiffin',
      [
        'jar',
        'lunchbox',
        'mug',
        'cup',
        'thermos',
        'tiffin',
        'plate',
        'spoon',
        'glass',
        'bottle',
        'bucket',
        'container',
        'dabba',
      ],
    ),
    (Icons.card_giftcard_rounded, 'gift', ['gift', 'hamper']),
    (Icons.local_florist_rounded, 'flower', ['flower', 'bouquet', 'garland']),
    (Icons.pets_rounded, 'petbowl', ['pet', 'dog', 'cat', 'pedigree']),
    (
      Icons.smoking_rooms_rounded,
      'box',
      ['cigarette', 'bidi', 'tobacco', 'gutkha'],
    ),
    (Icons.inventory_rounded, 'parcel', ['packing', 'tape', 'carton']),
  ];
}
