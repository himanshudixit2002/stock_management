import 'dart:math';

import 'package:barcode/barcode.dart';

/// Makes a barcode for something that has none.
///
/// Starts with 2, the range kept free for a shop's own use. Any other number
/// may already belong to a company's product.
String newShopBarcode({Random? random}) {
  final r = random ?? Random();
  final digits = [2, for (var i = 0; i < 11; i++) r.nextInt(10)];
  return '${digits.join()}${ean13CheckDigit(digits)}';
}

/// The last digit of an EAN-13, from the first twelve.
int ean13CheckDigit(List<int> twelve) {
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    sum += twelve[i] * (i.isEven ? 1 : 3);
  }
  return (10 - sum % 10) % 10;
}

/// Whether [code] is a complete EAN-13, check digit and all.
bool isEan13(String code) {
  if (!RegExp(r'^\d{13}$').hasMatch(code)) return false;
  final digits = [for (final c in code.split('')) int.parse(c)];
  return ean13CheckDigit(digits.sublist(0, 12)) == digits.last;
}

/// The code of the pack inside, when [code] is that of a whole carton.
///
/// A carton has fourteen digits: one from 1 to 8 for how it is packed, the twelve of
/// the pack, and a last one of its own. A long code on a carton begins with 01 and has
/// the same fourteen after that. Null for everything else.
String? packInCarton(String code) {
  final text = code.trim();
  final found =
      RegExp(r'^[1-8]\d{13}$').firstMatch(text)?[0] ??
      RegExp(r'^(?:\]C1)?(?:\(01\)|01)([1-8]\d{13})').firstMatch(text)?[1];
  if (found == null) return null;
  final digits = [for (final c in found.split('')) int.parse(c)];
  var sum = 0;
  for (var i = 0; i < 13; i++) {
    sum += digits[i] * (i.isEven ? 3 : 1);
  }
  if ((10 - sum % 10) % 10 != digits.last) return null;
  final twelve = digits.sublist(1, 13);
  return '${twelve.join()}${ean13CheckDigit(twelve)}';
}

/// The kind of barcode that carries [code] so a scanner reads back exactly
/// [code], or null when no barcode can.
Barcode? barcodeFor(String code) {
  // The library says yes to letters its bars cannot carry, then draws others.
  if (!RegExp(r'^[\x20-\x7e]+$').hasMatch(code)) return null;
  if (isEan13(code)) return Barcode.ean13();
  final any = Barcode.code128();
  return any.isValid(code) ? any : null;
}
