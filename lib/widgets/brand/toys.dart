import 'package:flutter/material.dart';

import '../../config/theme.dart';
import 'shelf_toys.dart';
import 'toy_pen.dart';

const _cream = AppTheme.cream;
const _shade = AppTheme.creamShade;
const _gold = AppTheme.marigold;
const _orange = AppTheme.marigoldDeep;
const _leaf = AppTheme.leaf;
const _rani = AppTheme.rani;
const _sky = AppTheme.sky;
const _ink = AppTheme.toyInk;
const _teal = AppTheme.peacockLit;

/// Things that stand on a shelf. The first seven are the ones on the website's
/// first page (seo/shop.mjs), the next stand for a kind of shop, and [shelfToys]
/// has the rest of what shops sell.
final Map<String, Toy> toys = {
  ...shelfToys,
  'chai': Toy(84, 118, (p) {
    p.path('M6 14h72v98a6 6 0 0 1-6 6H12a6 6 0 0 1-6-6z', _rani);
    p.path('M2 0h80l-4 16H6z', const Color(0xFFA9254A));
    p.dot(42, 66, 25, _cream);
    p.path('M42 84c-15-8-15-25 0-37 15 12 15 29 0 37z', _leaf);
    p.line('M42 82V58', _cream, 3);
  }),
  'biscuit': Toy(128, 54, (p) {
    p.path('M0 8l14 8v22L0 46zM128 8l-14 8v22l14 8z', const Color(0xFFD9690A));
    p.rect(12, 2, 104, 52, _orange, 10);
    p.dot(40, 28, 17, const Color(0xFFFFD9A0));
    p.dot(88, 28, 17, const Color(0xFFFFD9A0));
    p.dot(64, 28, 19, _cream);
    p.dot(58, 22, 2.4, const Color(0xFFC77A2B));
    p.dot(70, 22, 2.4, const Color(0xFFC77A2B));
    p.dot(64, 29, 2.4, const Color(0xFFC77A2B));
    p.dot(58, 36, 2.4, const Color(0xFFC77A2B));
    p.dot(70, 36, 2.4, const Color(0xFFC77A2B));
  }),
  'oil': Toy(70, 138, (p) {
    p.rect(22, 0, 26, 18, const Color(0xFFD9690A), 4);
    p.path(
      'M24 16h22v12c0 10 24 12 24 34v64a12 12 0 0 1-12 12H12a12 12 0 0 1-12-12V62c0-22 24-24 24-34z',
      const Color(0xFFFFC247),
    );
    p.rect(0, 70, 70, 44, _cream);
    p.path('M35 76c9 11 13 16 13 22a13 13 0 0 1-26 0c0-6 4-11 13-22z', _orange);
  }),
  'soap': Toy(98, 60, (p) {
    p.rect(0, 0, 98, 60, _leaf, 9);
    p.path(
      'M0 40h98v11a9 9 0 0 1-9 9H9a9 9 0 0 1-9-9z',
      const Color(0xFF157A52),
    );
    p.oval(49, 28, 31, 17, _cream);
    p.dot(41, 29, 6, const Color(0xFF9ADCC0));
    p.dot(54, 24, 4.5, const Color(0xFF9ADCC0));
    p.dot(59, 33, 3, const Color(0xFF9ADCC0));
  }),
  'atta': Toy(112, 128, (p) {
    p.path(
      'M10 14h92c6 34 10 60 10 104a10 10 0 0 1-10 10H10a10 10 0 0 1-10-10C0 74 4 48 10 14z',
      _cream,
    );
    p.path('M6 0h100l-4 18H10z', _shade);
    p.line('M17 9h6', const Color(0xFFC9AE77), 3);
    p.line('M30 9h6', const Color(0xFFC9AE77), 3);
    p.line('M43 9h6', const Color(0xFFC9AE77), 3);
    p.line('M56 9h6', const Color(0xFFC9AE77), 3);
    p.line('M69 9h6', const Color(0xFFC9AE77), 3);
    p.line('M82 9h6', const Color(0xFFC9AE77), 3);
    p.line('M95 9h6', const Color(0xFFC9AE77), 3);
    p.rect(1, 96, 110, 18, _rani);
    p.path('M54 88V40h4v48z', _orange);
    p.oval(56, 34, 6, 10, _orange);
    p.oval(45, 46, 5, 10, _orange, -0.593);
    p.oval(67, 46, 5, 10, _orange, 0.593);
    p.oval(45, 64, 5, 10, _orange, -0.593);
    p.oval(67, 64, 5, 10, _orange, 0.593);
  }),
  'milk': Toy(72, 116, (p) {
    p.path(
      'M14 0h44l14 28v78a10 10 0 0 1-10 10H10a10 10 0 0 1-10-10V28z',
      const Color(0xFFFFFFFF),
    );
    p.path('M14 0h44l3 7H11z', const Color(0xFFBFE3EE));
    p.line('M0 28h72', const Color(0xFFBFE3EE), 4);
    p.path(
      'M0 70c12-10 24-10 36 0s24 10 36 0v36a10 10 0 0 1-10 10H10a10 10 0 0 1-10-10z',
      _sky,
    );
  }),
  'achaar': Toy(88, 100, (p) {
    p.rect(8, 0, 72, 22, _leaf, 6);
    p.path(
      'M8 16h72v4c4 6 8 10 8 18v50a12 12 0 0 1-12 12H12A12 12 0 0 1 0 88V38c0-8 4-12 8-18z',
      const Color(0xFFE0532B),
    );
    p.rect(0, 44, 88, 38, _cream);
    p.path('M24 58c6 12 26 14 40 4-2 12-28 20-40-4z', _rani);
    p.line('M24 58c-2-4 0-7 4-8', _leaf, 4);
  }),
  'medicine': Toy(74, 108, (p) {
    p.rect(12, 0, 50, 24, _ink, 6);
    p.path(
      'M6 26h62a6 6 0 0 1 6 6v64a12 12 0 0 1-12 12H12a12 12 0 0 1-12-12V32a6 6 0 0 1 6-6z',
      _orange,
    );
    p.rect(0, 44, 74, 44, _cream);
    p.path('M31 50h12v10h10v12H43v10H31V72H21V60h10z', _rani);
  }),
  'hammer': Toy(92, 112, (p) {
    p.path('M38 34h16l4 70a8 8 0 0 1-8 8h-8a8 8 0 0 1-8-8z', _orange);
    p.path(
      'M8 6h58c14 0 24 8 26 20-10-6-18-6-26 0v8H8a8 8 0 0 1-8-8V14a8 8 0 0 1 8-8z',
      _teal,
    );
    p.rect(0, 6, 18, 28, _ink, 8);
  }),
  'bag': Toy(88, 108, (p) {
    p.line('M26 44V26a18 18 0 0 1 36 0v18', _ink, 7);
    p.path('M6 34h76l6 64a10 10 0 0 1-10 10H10a10 10 0 0 1-10-10z', _rani);
    p.path('M3 66h82l3 32a10 10 0 0 1-10 10H10a10 10 0 0 1-10-10z', _gold);
    p.dot(26, 46, 4.5, _cream);
    p.dot(62, 46, 4.5, _cream);
  }),
  'phone': Toy(62, 112, (p) {
    p.rect(0, 0, 62, 112, _ink, 13);
    p.rect(6, 8, 50, 96, _sky, 8);
    p.rect(22, 12, 18, 5, _ink, 2.5);
    p.rect(13, 34, 36, 26, _cream, 6);
    p.dot(23, 47, 7, _gold);
    p.rect(13, 68, 36, 9, _cream, 4.5);
    p.rect(13, 83, 22, 9, _cream, 4.5);
  }),
  'shirt': Toy(116, 102, (p) {
    p.path(
      'M38 0h40l38 24-14 28-14-8v52a6 6 0 0 1-6 6H34a6 6 0 0 1-6-6V44l-14 8L0 24z',
      _leaf,
    );
    p.path('M42 0h32c0 12-6 20-16 20S42 12 42 0z', _cream);
    p.line('M58 24v40', _cream, 4);
    p.dot(58, 36, 3, _ink);
    p.dot(58, 50, 3, _ink);
    p.rect(28, 80, 60, 9, _gold);
  }),
  'tiffin': Toy(82, 116, (p) {
    p.line('M12 34V16a10 10 0 0 1 10-10h38a10 10 0 0 1 10 10v18', _ink, 7);
    p.rect(4, 24, 74, 28, _sky, 8);
    p.rect(4, 56, 74, 28, _gold, 8);
    p.rect(4, 88, 74, 28, _rani, 8);
    p.rect(0, 49, 82, 7, _cream, 3.5);
    p.rect(0, 81, 82, 7, _cream, 3.5);
    p.rect(35, 92, 12, 18, _cream, 4);
  }),
  'cartons': Toy(116, 110, (p) {
    p.rect(26, 0, 60, 52, _gold, 6);
    p.rect(48, 0, 16, 20, _orange);
    p.rect(0, 56, 56, 54, _shade, 6);
    p.rect(20, 56, 16, 20, _orange);
    p.rect(60, 56, 56, 54, _cream, 6);
    p.rect(80, 56, 16, 20, _rani);
  }),
  'factory': Toy(116, 110, (p) {
    p.rect(12, 0, 18, 60, _rani, 4);
    p.rect(12, 12, 18, 8, _cream);
    p.path(
      'M0 52l36-18v18l36-18v18l36-18h2a6 6 0 0 1 6 6v64a6 6 0 0 1-6 6H6a6 6 0 0 1-6-6z',
      _teal,
    );
    p.rect(14, 66, 18, 16, _gold, 3);
    p.rect(44, 66, 18, 16, _gold, 3);
    p.rect(78, 66, 24, 44, _cream, 4);
  }),
  'tyre': Toy(108, 108, (p) {
    p.dot(54, 54, 54, _ink);
    p.dot(54, 54, 34, _cream);
    p.dot(54, 54, 12, _orange);
    p.line('M54 28v10M54 70v10M28 54h10M70 54h10', _teal, 7);
  }),
  'spanner': Toy(72, 114, (p) {
    p.path(
      'M18 2v26l18 10 18-10V2c12 6 18 16 18 28 0 16-10 26-22 30v46a8 8 0 0 1-8 8H30a8 8 0 0 1-8-8V60C10 56 0 46 0 30 0 18 6 8 18 2z',
      _sky,
    );
    p.dot(36, 98, 6, _ink);
  }),
  'lipstick': Toy(46, 116, (p) {
    p.path('M10 46V20C10 10 22 0 36 0v46z', _rani);
    p.rect(6, 42, 34, 22, _gold, 4);
    p.rect(0, 62, 46, 54, _ink, 7);
    p.rect(0, 78, 46, 8, _gold);
  }),
  'book': Toy(98, 108, (p) {
    p.rect(78, 8, 14, 84, _gold);
    p.path('M78 92h14l-7 16z', _shade);
    p.path('M78 8a7 7 0 0 1 14 0v8H78z', _rani);
    p.rect(0, 8, 70, 100, _teal, 8);
    p.rect(0, 8, 14, 100, _ink, 6);
    p.rect(24, 28, 36, 24, _cream, 4);
    p.rect(30, 36, 24, 6, _orange, 3);
  }),
  'sprout': Toy(92, 112, (p) {
    p.line('M46 76V36', _leaf, 8);
    p.path('M46 48C16 48 4 30 4 8c26 0 42 14 42 40z', _leaf);
    p.path(
      'M46 40c0-22 14-34 40-34 0 22-14 34-40 34z',
      const Color(0xFF6BC48F),
    );
    p.rect(10, 66, 72, 14, _orange, 5);
    p.path('M16 80h60l-6 24a10 10 0 0 1-10 8H32a10 10 0 0 1-10-8z', _rani);
  }),
  'ring': Toy(86, 112, (p) {
    p.path('M43 0l26 14-26 26L17 14z', _sky);
    p.path('M43 0l10 14-10 26-10-26z', _cream);
    p.path(
      'M43 34a39 39 0 1 0 0 78 39 39 0 1 0 0-78zM43 50a23 23 0 1 1 0 46 23 23 0 1 1 0-46z',
      _gold,
    );
  }),
  'chair': Toy(84, 114, (p) {
    p.rect(8, 0, 68, 58, _rani, 12);
    p.rect(20, 12, 44, 30, _gold, 8);
    p.rect(0, 58, 84, 18, _orange, 7);
    p.rect(8, 74, 12, 40, _ink, 4);
    p.rect(64, 74, 12, 40, _ink, 4);
  }),
  'racks': Toy(108, 112, (p) {
    p.rect(8, 14, 30, 32, _gold, 5);
    p.rect(44, 22, 24, 24, _rani, 5);
    p.rect(74, 8, 26, 38, _cream, 5);
    p.rect(10, 68, 40, 32, _sky, 5);
    p.rect(58, 62, 40, 38, _orange, 5);
    p.rect(0, 46, 108, 9, _teal, 4);
    p.rect(0, 100, 108, 9, _teal, 4);
    p.rect(0, 0, 8, 112, _ink, 4);
    p.rect(100, 0, 8, 112, _ink, 4);
  }),
  'parcel': Toy(104, 92, (p) {
    p.rect(0, 0, 104, 92, _gold, 9);
    p.rect(42, 0, 20, 92, _orange);
    p.rect(62, 50, 34, 28, _cream, 5);
    p.rect(68, 57, 22, 5, _ink, 2.5);
    p.rect(68, 66, 14, 5, _ink, 2.5);
  }),
  'box': Toy(96, 72, (p) {
    p.rect(0, 0, 96, 72, _cream, 10);
    p.path('M38 0h20v36l-10-8-10 8z', _orange);
  }),
};

/// The toy that stands for a kind of shop, by [ShopTypePreset.id].
String toyForShopType(String id) => switch (id) {
  'kirana' => 'atta',
  'pharmacy' => 'medicine',
  'hardware' => 'hammer',
  'general_retail' => 'bag',
  'electronics' => 'phone',
  'garments' => 'shirt',
  'food' => 'tiffin',
  'wholesale' => 'cartons',
  'manufacturing' => 'factory',
  'auto_parts' => 'tyre',
  'repair_service' => 'spanner',
  'beauty' => 'lipstick',
  'stationery' => 'book',
  'agri' => 'sprout',
  'jewellery' => 'ring',
  'furniture' => 'chair',
  'warehouse' => 'racks',
  'online' => 'parcel',
  _ => 'box',
};

/// What a shop of this kind has on its shelf in the setup scene.
List<String> goodsForShopType(String id) => switch (id) {
  'kirana' => const ['chai', 'atta', 'oil', 'biscuit'],
  'pharmacy' => const ['medicine', 'soap', 'medicine', 'box'],
  'food' => const ['tiffin', 'achaar', 'milk', 'chai'],
  _ => [toyForShopType(id), 'box', toyForShopType(id), 'parcel'],
};

/// A toy, [height] tall, on the bottom of its box. Decoration only.
class ToyView extends StatelessWidget {
  const ToyView(this.id, {super.key, required this.height});

  final String id;
  final double height;

  @override
  Widget build(BuildContext context) {
    final toy = toys[id]!;
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(toy.width * height / toy.height, height),
        painter: _ToyPainter(toy),
      ),
    );
  }
}

/// A toy at the scale all toys share, so a sack is bigger than a bar of soap.
class ToyOnShelf extends StatelessWidget {
  const ToyOnShelf(this.id, {super.key, this.scale = 1});

  final String id;
  final double scale;

  @override
  Widget build(BuildContext context) =>
      ToyView(id, height: toys[id]!.height * scale);
}

class _ToyPainter extends CustomPainter {
  const _ToyPainter(this.toy);

  final Toy toy;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.height / toy.height);
    toy.draw(ToyPen(canvas));
  }

  @override
  bool shouldRepaint(_ToyPainter old) => old.toy != toy;
}
