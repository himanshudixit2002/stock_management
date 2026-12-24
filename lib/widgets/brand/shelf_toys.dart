import 'package:flutter/painting.dart';

import '../../config/theme.dart';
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
const _white = Color(0xFFFFFFFF);
const _ice = Color(0xFFBFE3EE);
const _butter = Color(0xFFFFC247);
const _peach = Color(0xFFFFD9A0);
const _rust = Color(0xFFD9690A);
const _brown = Color(0xFF9A5A1C);
const _tomato = Color(0xFFE0532B);
const _wine = Color(0xFFA9254A);

/// The rest of the shelf: a toy for each kind of thing Indian shops sell, drawn
/// like the first ones in `toys.dart`. `ProductLook` picks one by the name of
/// the product.
///
/// Each stands on the bottom edge of its box. Keep them to a few flat shapes: in
/// a list they are 34 pixels tall.
final Map<String, Toy> shelfToys = {
  // Food and drink
  'coffee': Toy(78, 106, (p) {
    p.rect(6, 0, 66, 22, _ink, 6);
    p.path(
      'M8 20h62c5 5 8 10 8 18v56a12 12 0 0 1-12 12H12A12 12 0 0 1 0 94V38c0-8 3-13 8-18z',
      _brown,
    );
    p.rect(0, 42, 78, 42, _cream);
    p.oval(39, 63, 11, 16, _brown, .55);
    p.line('M34 72c8-4 2-12 10-18', _cream, 3);
  }),
  'drink': Toy(58, 134, (p) {
    p.rect(19, 0, 20, 14, _leaf, 4);
    p.path(
      'M21 12h16v14c0 8 21 14 21 34v60a14 14 0 0 1-14 14H14a14 14 0 0 1-14-14V60c0-20 21-26 21-34z',
      _orange,
    );
    p.rect(0, 66, 58, 38, _cream);
    p.dot(29, 86, 13, _gold);
    p.path('M29 74c3-7 9-9 15-8-1 7-7 11-15 8z', _leaf);
  }),
  'water': Toy(52, 132, (p) {
    p.rect(15, 0, 22, 13, _teal, 4);
    p.path(
      'M18 12h16v10c0 7 18 11 18 26v70a14 14 0 0 1-14 14H14a14 14 0 0 1-14-14V48c0-15 18-19 18-26z',
      _sky,
    );
    p.rect(0, 58, 52, 40, _white);
    p.path('M26 64c8 10 11 13 11 18a11 11 0 0 1-22 0c0-5 3-8 11-18z', _teal);
  }),
  'chips': Toy(92, 118, (p) {
    p.path('M8 8c4 34-3 68 0 102h76c3-34-4-68 0-102z', _gold);
    p.rect(3, 0, 86, 13, _orange, 3);
    p.rect(3, 105, 86, 13, _orange, 3);
    p.oval(46, 58, 32, 27, _rani);
    p.oval(38, 53, 16, 10, _butter, -.4);
    p.oval(55, 64, 16, 10, _peach, .35);
  }),
  'noodles': Toy(116, 96, (p) {
    p.line('M62 44L92 5', _brown, 6);
    p.line('M76 44L111 11', _brown, 6);
    p.path('M14 48c0-22 16-32 36-32s40 10 40 32z', _butter);
    p.line('M28 46c0-10 9-10 9-20', _orange, 4);
    p.line('M45 46c0-12 9-12 9-24', _orange, 4);
    p.line('M62 46c0-10 9-10 9-18', _orange, 4);
    p.path('M2 46h112c0 28-16 46-36 46H38C18 92 2 74 2 46z', _rani);
    p.rect(36, 88, 44, 8, _wine, 4);
    p.line('M12 62h92', _cream, 6);
  }),
  'dal': Toy(108, 114, (p) {
    p.path('M20 38C24 12 40 2 54 2s30 10 34 36z', _gold);
    for (final (x, y) in const [
      (44.0, 22.0),
      (58.0, 14.0),
      (56.0, 28.0),
      (70.0, 25.0),
      (34.0, 32.0),
    ]) {
      p.dot(x, y, 3.6, _rust);
    }
    p.path(
      'M14 42h80c8 22 14 42 13 60a13 13 0 0 1-13 12H14a13 13 0 0 1-13-12C0 84 6 64 14 42z',
      _cream,
    );
    p.rect(8, 32, 92, 15, _shade, 7);
    p.rect(35, 62, 38, 32, _leaf, 7);
    p.oval(54, 78, 9, 7, _cream);
  }),
  'bread': Toy(118, 86, (p) {
    p.path(
      'M18 34C2 32-2 14 8 6c6-5 14-6 22-6h58c8 0 16 1 22 6 10 8 6 26-10 28v42a10 10 0 0 1-10 10H28a10 10 0 0 1-10-10z',
      _orange,
    );
    p.path(
      'M28 32c-14 0-18-12-11-18 4-4 10-5 16-5h52c6 0 12 1 16 5 7 6 3 18-11 18v38a7 7 0 0 1-7 7H35a7 7 0 0 1-7-7z',
      _cream,
    );
    p.dot(48, 40, 3.4, _shade);
    p.dot(68, 48, 3.4, _shade);
    p.dot(54, 60, 3.4, _shade);
  }),
  'salt': Toy(64, 112, (p) {
    p.path('M10 40h44l10 60a11 11 0 0 1-11 12H11a11 11 0 0 1-11-12z', _sky);
    p.path('M8 38V24a24 24 0 0 1 48 0v14z', _ink);
    p.dot(22, 20, 3.2, _cream);
    p.dot(32, 13, 3.2, _cream);
    p.dot(42, 20, 3.2, _cream);
    p.rect(6, 34, 52, 9, _cream, 4);
    p.rect(14, 60, 36, 34, _cream, 7);
    p.line('M24 77h16', _teal, 6);
  }),
  'masala': Toy(84, 112, (p) {
    p.rect(0, 8, 84, 104, _tomato, 8);
    p.path('M7 0h70l7 16H0z', _wine);
    p.rect(0, 36, 84, 52, _cream);
    p.path('M22 48c4 22 22 30 42 23 3-1 5 3 2 5C44 90 14 76 14 50z', _rani);
    p.line('M18 50c-3-6 1-10 8-10', _leaf, 5);
  }),
  'candle': Toy(68, 116, (p) {
    p.path('M34 0c11 13 14 18 14 26a14 14 0 0 1-28 0c0-8 3-13 14-26z', _gold);
    p.path('M34 15c5 7 7 9 7 13a7 7 0 0 1-14 0c0-4 2-6 7-13z', _cream);
    p.line('M34 38v8', _ink, 4);
    p.rect(19, 45, 30, 52, _rani, 7);
    p.path(
      'M19 56h30v9a5 5 0 0 1-10 0v-1a5 5 0 0 0-10 0v8a5 5 0 0 1-10 0z',
      _peach,
    );
    p.path('M0 92h68l-7 18a10 10 0 0 1-9 6H16a10 10 0 0 1-9-6z', _teal);
  }),
  'ghee': Toy(88, 98, (p) {
    p.rect(6, 0, 76, 21, _rani, 6);
    p.path(
      'M10 19h68c6 6 10 12 10 21v46a12 12 0 0 1-12 12H12A12 12 0 0 1 0 86V40c0-9 4-15 10-21z',
      _gold,
    );
    p.rect(0, 43, 88, 36, _cream);
    p.path('M44 47c8 10 11 13 11 18a11 11 0 0 1-22 0c0-5 3-8 11-18z', _orange);
  }),
  'eggs': Toy(120, 66, (p) {
    p.oval(26, 28, 17, 25, _cream);
    p.oval(60, 25, 17, 25, _peach);
    p.oval(94, 28, 17, 25, _cream);
    p.path('M0 36h120l-8 23a10 10 0 0 1-9 7H17a10 10 0 0 1-9-7z', _teal);
    p.line('M43 40v22M77 40v22', _ink, 5);
  }),
  'icecream': Toy(76, 126, (p) {
    p.path('M8 58h60L43 122a5 5 0 0 1-10 0z', _gold);
    p.line('M24 66l20 44M52 66L32 110', _rust, 4);
    p.dot(22, 46, 20, _cream);
    p.dot(54, 46, 20, _sky);
    p.dot(38, 24, 22, _rani);
    p.rect(3, 52, 70, 13, _orange, 6);
  }),
  'cheese': Toy(118, 82, (p) {
    p.path('M0 42L86 2c4-2 8-2 11 1 13 9 21 22 21 39z', _butter);
    p.path('M0 40h118v32a10 10 0 0 1-10 10H10A10 10 0 0 1 0 72z', _gold);
    p.dot(28, 62, 8, _rust);
    p.dot(60, 55, 5.5, _rust);
    p.dot(90, 64, 9, _rust);
    p.oval(84, 24, 9, 6, _gold);
  }),
  'laddu': Toy(120, 92, (p) {
    p.dot(36, 48, 23, _orange);
    p.dot(84, 48, 23, _orange);
    p.dot(60, 24, 24, _gold);
    for (final (x, y) in const [
      (52.0, 18.0),
      (66.0, 14.0),
      (62.0, 30.0),
      (30.0, 42.0),
      (88.0, 40.0),
    ]) {
      p.dot(x, y, 3.2, _cream);
    }
    p.path('M0 62h120c-5 18-18 30-36 30H36C18 92 5 80 0 62z', _rani);
    p.line('M22 75h76', _cream, 5);
  }),
  'lolly': Toy(76, 128, (p) {
    p.rect(33, 62, 10, 66, _cream, 5);
    p.dot(38, 38, 38, _rani);
    p.line(
      'M38 40c-6-8 6-15 12-7 8 10-4 25-18 21C15 49 15 22 35 17c18-4 33 11 31 27',
      _cream,
      6,
    );
  }),
  'fruit': Toy(94, 108, (p) {
    p.path(
      'M47 32c12-11 47-11 47 26 0 26-17 50-33 50-7 0-9-4-14-4s-7 4-14 4C17 108 0 84 0 58c0-37 35-37 47-26z',
      _rani,
    );
    p.line('M47 32c0-12 2-18 7-24', _brown, 6);
    p.path('M54 19C58 5 71 0 86 3 83 17 71 25 54 19z', _leaf);
    p.oval(20, 58, 6, 13, const Color(0xFFF08BA2), .25);
  }),
  'veg': Toy(120, 106, (p) {
    p.path('M70 56L77 14h15l9 42z', _orange);
    p.line('M84 14V4M84 16l-10-9M85 16l11-9', _leaf, 6);
    p.dot(38, 42, 23, _tomato);
    p.path(
      'M38 24c-7-7-14-6-18-3 5 6 12 7 18 3 6 4 13 3 18-3-4-3-11-4-18 3z',
      _leaf,
    );
    p.path('M2 52h116l-13 46a11 11 0 0 1-10 8H25a11 11 0 0 1-10-8z', _shade);
    p.line('M12 70h96M17 87h86', _brown, 4);
    p.rect(0, 46, 120, 12, _brown, 6);
  }),
  'fish': Toy(126, 72, (p) {
    p.path('M52 8C60-1 72-1 80 4l-4 12z', _teal);
    p.path(
      'M0 38C16 14 42 4 66 8c18 3 28 13 36 22l22-17c-5 16-5 34 0 50l-22-17c-8 10-18 20-36 23C42 74 16 62 0 38z',
      _sky,
    );
    p.dot(25, 33, 5, _ink);
    p.line('M44 20c8 12 8 24 0 36', _teal, 5);
    p.line('M64 28v20M80 32v12', _white, 5);
  }),
  // Home and care
  'pump': Toy(66, 126, (p) {
    p.path('M14 0h38a7 7 0 0 1 7 7v8H40v15H26V14H14a7 7 0 0 1 0-14z', _ink);
    p.rect(17, 27, 32, 12, _cream, 4);
    p.path(
      'M12 38h42a12 12 0 0 1 12 12v62a14 14 0 0 1-14 14H14a14 14 0 0 1-14-14V50a12 12 0 0 1 12-12z',
      _leaf,
    );
    p.rect(0, 62, 66, 42, _cream);
    p.path('M33 67c8 10 11 13 11 18a11 11 0 0 1-22 0c0-5 3-8 11-18z', _sky);
  }),
  'shampoo': Toy(62, 128, (p) {
    p.rect(10, 0, 42, 24, _ink, 7);
    p.path(
      'M8 22h46c5 24 8 46 8 90a16 16 0 0 1-16 16H16a16 16 0 0 1-16-16c0-44 3-66 8-90z',
      _rani,
    );
    p.oval(31, 76, 21, 28, _cream);
    p.dot(26, 72, 7.5, _sky);
    p.dot(38, 84, 5.5, _sky);
    p.dot(38, 66, 3.8, _sky);
  }),
  'spray': Toy(78, 130, (p) {
    p.path(
      'M14 0h38c7 0 10 4 11 9l15 5v9H14a7 7 0 0 1-7-7V7a7 7 0 0 1 7-7z',
      _rani,
    );
    p.line('M58 24c1 9-3 14-10 18', _ink, 7);
    p.rect(17, 22, 24, 18, _cream, 3);
    p.path(
      'M16 38h26c10 8 24 14 24 34v44a14 14 0 0 1-14 14H15a14 14 0 0 1-14-14V60c0-10 7-16 15-22z',
      _sky,
    );
    p.rect(1, 76, 65, 34, _cream);
    p.line('M12 95c7-9 14-9 21 0s14 9 21 0', _teal, 6);
  }),
  'broom': Toy(80, 132, (p) {
    p.rect(34, 0, 12, 62, _rani, 6);
    p.path('M26 62h28c10 20 21 42 26 70H0c5-28 16-50 26-70z', _gold);
    p.line('M30 78L18 128M40 78v50M50 78l12 50', _rust, 4);
    p.rect(22, 54, 36, 17, _ink, 6);
  }),
  'detergent': Toy(98, 116, (p) {
    p.rect(0, 0, 98, 116, _teal, 9);
    p.path('M0 24h98v-14A10 10 0 0 0 88 0H10A10 10 0 0 0 0 10z', _ink);
    p.dot(49, 70, 33, _cream);
    p.line('M29 74c6-15 15-15 20-3s14 12 20-3', _rani, 9);
    p.dot(20, 36, 5, _ice);
    p.dot(80, 34, 3.6, _ice);
  }),
  'toothpaste': Toy(58, 130, (p) {
    p.path('M4 10h50l-9 92H13z', _white);
    p.path('M6 32h46l-4 40H10z', _rani);
    p.line('M18 52c5-7 9-7 13 0s7 6 10 1', _cream, 5);
    p.rect(1, 0, 56, 14, _teal, 3);
    p.rect(12, 100, 34, 30, _teal, 6);
    p.line('M22 108v14M36 108v14', _ink, 3.5);
  }),
  'razor': Toy(70, 124, (p) {
    p.rect(28, 22, 14, 102, _rani, 7);
    p.line('M31 66h8M31 78h8M31 90h8', _cream, 4);
    p.rect(0, 0, 70, 28, _sky, 8);
    p.line('M10 11h50M10 19h50', _ink, 3.5);
  }),
  'babybottle': Toy(64, 132, (p) {
    p.path(
      'M32 0c8 0 9 7 9 12 0 8 9 8 12 20H11c3-12 12-12 12-20 0-5 1-12 9-12z',
      _peach,
    );
    p.rect(4, 44, 56, 88, _sky, 15);
    p.path('M4 80h56v37a15 15 0 0 1-15 15H19a15 15 0 0 1-15-15z', _cream);
    p.line('M42 64h11M42 82h11M42 100h11', _teal, 5);
    p.rect(5, 30, 54, 17, _rani, 5);
  }),
  // Things worn and carried
  'cloth': Toy(122, 90, (p) {
    p.rect(0, 60, 122, 30, _teal, 11);
    p.rect(5, 30, 112, 31, _rani, 11);
    p.rect(0, 0, 122, 31, _gold, 11);
    for (var i = 0; i < 5; i++) {
      p.dot(20.0 + i * 15, 16, 3.6, _cream);
      p.dot(24.0 + i * 15, 46, 3.6, _cream);
      p.dot(20.0 + i * 15, 75, 3.6, _cream);
    }
    p.line('M96 0v31M96 30v31M96 60v30', _ink, 3);
  }),
  'shoe': Toy(130, 78, (p) {
    p.path(
      'M8 2h34c5 18 20 24 44 28 24 4 42 10 42 30v4H0V12A10 10 0 0 1 8 2z',
      _rani,
    );
    p.path('M0 26h20v38H0z', _wine);
    p.line('M50 22l13-9M64 29l12-10', _cream, 6);
    p.rect(0, 60, 130, 18, _cream, 8);
    p.line('M10 70h110', _shade, 4);
  }),
  'watch': Toy(76, 130, (p) {
    p.rect(20, 0, 36, 130, _rani, 9);
    p.line('M38 12v10M38 108v10', _cream, 5);
    p.rect(70, 58, 6, 14, _ink, 3);
    p.dot(38, 65, 36, _gold);
    p.dot(38, 65, 26, _cream);
    p.line('M38 65V48M38 65l12 7', _ink, 6);
  }),
  // Machines
  'headphones': Toy(114, 106, (p) {
    p.line('M15 66V54a42 42 0 0 1 84 0v12', _ink, 12);
    p.rect(22, 62, 13, 38, _ink, 5);
    p.rect(79, 62, 13, 38, _ink, 5);
    p.rect(0, 56, 29, 50, _rani, 11);
    p.rect(85, 56, 29, 50, _rani, 11);
  }),
  'plug': Toy(72, 122, (p) {
    p.rect(16, 0, 11, 30, _ink, 4);
    p.rect(45, 0, 11, 30, _ink, 4);
    p.line('M36 88v8c0 12 20 6 20 20', _ink, 10);
    p.path('M4 26h64v32c0 20-12 34-32 34S4 78 4 58z', _orange);
    p.path('M40 34L22 60h12l-4 20 20-28H37z', _cream);
  }),
  'battery': Toy(60, 118, (p) {
    p.rect(19, 0, 22, 14, _ink, 4);
    p.rect(0, 10, 60, 108, _ink, 10);
    p.rect(0, 32, 60, 56, _gold);
    p.path('M35 38L16 63h12l-4 20 20-27H31z', _ink);
  }),
  'bulb': Toy(80, 122, (p) {
    p.path(
      'M40 0a40 40 0 0 1 23 72c-6 5-7 9-7 16H24c0-7-1-11-7-16A40 40 0 0 1 40 0z',
      _butter,
    );
    p.line('M28 46l12 12 12-12M40 58v28', _rust, 5);
    p.rect(22, 86, 36, 11, _ink, 5);
    p.rect(24, 99, 32, 10, _sky, 5);
    p.rect(30, 110, 20, 12, _ink, 5);
  }),
  'laptop': Toy(130, 88, (p) {
    p.rect(14, 0, 102, 74, _ink, 9);
    p.rect(21, 7, 88, 58, _sky, 5);
    p.rect(32, 20, 36, 10, _cream, 5);
    p.rect(32, 38, 54, 10, _cream, 5);
    p.path('M0 70h130l-6 13a9 9 0 0 1-8 5H14a9 9 0 0 1-8-5z', _orange);
  }),
  'tv': Toy(126, 108, (p) {
    p.line('M56 22L38 4M70 22L88 4', _ink, 6);
    p.line('M30 92l-7 12M96 92l7 12', _ink, 8);
    p.rect(0, 20, 126, 76, _orange, 13);
    p.rect(11, 31, 78, 54, _ink, 10);
    p.path('M22 72l16-20 12 12 10-9 18 17z', _sky);
    p.dot(107, 45, 7, _cream);
    p.dot(107, 68, 7, _cream);
  }),
  'fan': Toy(98, 128, (p) {
    p.rect(42, 90, 14, 26, _ink);
    p.path('M16 128c0-9 6-15 14-15h38c8 0 14 6 14 15z', _ink);
    p.dot(49, 48, 48, _teal);
    p.dot(49, 48, 40, _ice);
    p.oval(49, 28, 11, 18, _rani);
    p.oval(32, 58, 11, 18, _rani, 1.05);
    p.oval(66, 58, 11, 18, _rani, -1.05);
    p.dot(49, 48, 9, _gold);
  }),
  // Building and repair
  'tap': Toy(106, 104, (p) {
    p.rect(36, 0, 50, 13, _rani, 6);
    p.rect(55, 10, 12, 20, _ink);
    p.path('M6 28h60a32 32 0 0 1 32 32v10H72v-6a12 12 0 0 0-12-12H6z', _sky);
    p.rect(0, 18, 15, 46, _teal, 5);
    p.path('M85 76c8 10 10 12 10 17a10 10 0 0 1-20 0c0-5 2-7 10-17z', _teal);
  }),
  'paint': Toy(100, 112, (p) {
    p.line('M12 34a38 30 0 0 1 76 0', _ink, 6);
    p.path('M4 32h92v68a12 12 0 0 1-12 12H16a12 12 0 0 1-12-12z', _teal);
    p.path(
      'M4 36h92v16a9 9 0 0 1-18 0 8 8 0 0 0-16 0v24a10 10 0 0 1-20 0V52a8 8 0 0 0-16 0v8a11 11 0 0 1-22 0z',
      _rani,
    );
    p.rect(0, 24, 100, 16, _shade, 6);
  }),
  'bricks': Toy(120, 90, (p) {
    p.rect(0, 62, 58, 28, _tomato, 5);
    p.rect(62, 62, 58, 28, _orange, 5);
    p.rect(0, 31, 27, 28, _orange, 5);
    p.rect(31, 31, 58, 28, _tomato, 5);
    p.rect(93, 31, 27, 28, _tomato, 5);
    p.rect(31, 0, 58, 28, _orange, 5);
  }),
  'can': Toy(96, 118, (p) {
    p.rect(9, 0, 26, 18, _ink, 5);
    p.path(
      'M10 16h40l38 26a12 12 0 0 1 8 11v53a12 12 0 0 1-12 12H12a12 12 0 0 1-12-12V26a10 10 0 0 1 10-10z',
      _rani,
    );
    p.path('M54 32l24 17v9H54z', _wine);
    p.rect(12, 66, 72, 36, _cream, 7);
    p.path('M48 69c8 10 11 12 11 17a11 11 0 0 1-22 0c0-5 3-7 11-17z', _ink);
  }),
  // Paper, play, home
  'pencils': Toy(76, 126, (p) {
    p.path('M14 22l8-20 8 20z', _peach);
    p.path('M19 10l3-8 3 8z', _ink);
    p.rect(14, 22, 16, 54, _gold);
    p.rect(38, 10, 14, 66, _rani, 5);
    p.rect(38, 10, 14, 14, _ink, 5);
    p.path('M56 28h13v48H56z', _sky);
    p.line('M57 36h5M57 46h8M57 56h5', _ink, 3);
    p.path('M2 66h72l-5 50a11 11 0 0 1-11 10H18a11 11 0 0 1-11-10z', _teal);
    p.path('M4 82h68l-1.5 16h-65z', _cream);
  }),
  'lattu': Toy(100, 116, (p) {
    p.rect(43, 0, 14, 24, _brown, 6);
    p.path(
      'M0 48c0-20 20-30 50-30s50 10 50 30c0 24-32 40-43 56H43C32 88 0 72 0 48z',
      _rani,
    );
    p.path('M1 42h98a30 30 0 0 1-1 13H2a30 30 0 0 1-1-13z', _gold);
    p.path('M13 68h74l-9 9H22z', _cream);
    p.path('M43 102h14l-7 14z', _ink);
  }),
  'bat': Toy(84, 134, (p) {
    p.rect(18, 0, 14, 50, _rani, 7);
    p.line('M20 12h10M20 24h10', _cream, 4);
    p.path(
      'M7 54c0-9 6-12 9-14h18c3 2 9 5 9 14v70a10 10 0 0 1-10 10H17a10 10 0 0 1-10-10z',
      _butter,
    );
    p.path('M22 48h6v72h-6z', _gold);
    p.dot(65, 115, 19, _tomato);
    p.line('M57 102c7 8 7 18 0 26', _cream, 4);
  }),
  'bed': Toy(130, 86, (p) {
    p.rect(108, 58, 14, 28, _ink, 5);
    p.rect(8, 60, 118, 13, _teal, 5);
    p.rect(12, 42, 112, 22, _cream, 8);
    p.rect(20, 28, 36, 20, _sky, 9);
    p.path('M56 36h56a14 14 0 0 1 14 14v14H56z', _rani);
    p.line('M72 50h38', _gold, 6);
    p.rect(0, 0, 15, 86, _teal, 6);
  }),
  'cooker': Toy(126, 104, (p) {
    p.rect(50, 0, 14, 18, _ink, 5);
    p.path('M14 36a43 21 0 0 1 86 0z', _sky);
    p.path('M10 44h94v42a18 18 0 0 1-18 18H28a18 18 0 0 1-18-18z', _sky);
    p.rect(10, 64, 94, 12, _rani);
    p.rect(4, 33, 106, 13, _ink, 6);
    p.rect(98, 34, 28, 15, _ink, 7);
  }),
  'gift': Toy(104, 108, (p) {
    p.oval(36, 16, 18, 11, _gold, .5);
    p.oval(68, 16, 18, 11, _gold, -.5);
    p.rect(6, 46, 92, 62, _rani, 7);
    p.rect(0, 26, 104, 25, _wine, 7);
    p.rect(43, 26, 18, 82, _gold);
    p.dot(52, 22, 8, _orange);
  }),
  'flower': Toy(84, 124, (p) {
    p.line('M42 44v44', _leaf, 8);
    p.path('M42 76C28 78 18 70 14 58c14-2 26 4 28 18z', _leaf);
    for (final (x, y) in const [
      (42.0, 12.0),
      (56.0, 18.0),
      (62.0, 32.0),
      (56.0, 46.0),
      (42.0, 52.0),
      (28.0, 46.0),
      (22.0, 32.0),
      (28.0, 18.0),
    ]) {
      p.dot(x, y, 12, _gold);
    }
    p.dot(42, 32, 14, _orange);
    p.path('M14 92h56l-6 24a11 11 0 0 1-11 8H31a11 11 0 0 1-11-8z', _tomato);
    p.rect(7, 82, 70, 15, _rust, 6);
  }),
  'petbowl': Toy(120, 80, (p) {
    for (final (x, y) in const [
      (30.0, 10.0),
      (30.0, 24.0),
      (90.0, 10.0),
      (90.0, 24.0),
    ]) {
      p.dot(x, y, 10, _cream);
    }
    p.rect(30, 8, 60, 18, _cream);
    p.path('M10 34h100l10 34a10 10 0 0 1-10 12H10A10 10 0 0 1 0 68z', _rani);
    p.oval(60, 64, 11, 8, _cream);
    p.dot(46, 52, 5, _cream);
    p.dot(55, 46, 5, _cream);
    p.dot(66, 46, 5, _cream);
    p.dot(75, 52, 5, _cream);
  }),
  'lock': Toy(84, 108, (p) {
    p.line('M20 52V32a22 22 0 0 1 44 0v20', _ink, 11);
    p.rect(0, 46, 84, 62, _gold, 12);
    p.dot(42, 71, 9, _ink);
    p.path('M38 72h8l4 22H34z', _ink);
  }),
};
