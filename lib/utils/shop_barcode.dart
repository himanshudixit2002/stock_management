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

/// The kind of barcode that carries [code] so a scanner reads back exactly
/// [code], or null when no barcode can.
Barcode? barcodeFor(String code) {
  // The library says yes to letters its bars cannot carry, then draws others.
  if (!RegExp(r'^[\x20-\x7e]+$').hasMatch(code)) return null;
  if (isEan13(code)) return Barcode.ean13();
  final any = Barcode.code128();
  return any.isValid(code) ? any : null;
}
