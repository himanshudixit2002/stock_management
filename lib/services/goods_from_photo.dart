import '../models/bill_scan_model.dart';
import '../models/goods_draft.dart';
import '../models/product_model.dart';
import '../models/vendor_model.dart';
import 'bill_scan_service.dart' show BillPage;
import 'goods_sums.dart';

/// Makes a product out of a name that is in no list yet.
typedef MakeNew = ProductModel Function(String name, {String unit, double mrp});

/// A photographed bill: what the server read, and the pages to look at.
class BillOnPhoto {
  const BillOnPhoto(this.scan, {this.pages = const []});

  final BillScanResult scan;
  final List<BillPage> pages;
}

/// What was read off the photo of a supplier's bill, as a list to look at. With
/// [makeNew] something that is like nothing in the shop becomes a new product, so
/// that the first bill of a new shop is no questionnaire.
///
/// [allHere] is false while this phone has only some of the shop's products.
///
/// Nothing in it is sure, so nothing of it goes into the stock by itself. The
/// total at the foot then says whether the lines were read right, as it does for
/// typed ones.
GoodsDraft goodsFromPhoto(
  BillScanResult scan, {
  required String id,
  required DateTime now,
  required String place,
  required List<ProductModel> products,
  required List<VendorModel> vendors,
  MakeNew? makeNew,
  bool seesPrices = true,
  bool allHere = true,
}) {
  final byId = {for (final p in products) p.id: p};
  final vendor = vendorNamed(scan.supplierName, vendors);
  return GoodsDraft(
    id: id,
    startedAt: now,
    place: place,
    vendorId: vendor?.id ?? '',
    vendorName: vendor?.name ?? scan.supplierName.trim(),
    total: scan.totalAmount > 0 ? GoodsSums.paise(scan.totalAmount) : null,
    billNumber: scan.billNumber.trim(),
    billDate: _dayOf(scan.billDate, now),
    // Without a name on it, it was still read off a photo.
    printedSupplier: scan.supplierName.trim().isEmpty
        ? '-'
        : scan.supplierName.trim(),
    lines: [
      for (final (i, line) in scan.lines.indexed)
        if (line.qty > 0 || line.rawName.trim().isNotEmpty)
          _lineOf(
            line,
            id: '$id-$i',
            byId: byId,
            makeNew: makeNew,
            seesPrices: seesPrices,
            allHere: allHere,
          ),
    ],
  );
}

DraftLine _lineOf(
  BillScanLine line, {
  required String id,
  required Map<String, ProductModel> byId,
  required MakeNew? makeNew,
  required bool seesPrices,
  required bool allHere,
}) {
  final name = line.rawName.trim();
  final matched = line.status == BillLineStatus.matched
      ? line.matchedProduct
      : null;
  final sure = byId[matched?.productId];
  final unit = line.newItem?.unit ?? line.unit;
  final isNew =
      sure == null &&
      makeNew != null &&
      name.isNotEmpty &&
      line.status == BillLineStatus.unmatched;
  final made = isNew
      ? makeNew(tidyName(name), unit: unit, mrp: line.mrp ?? 0)
      : null;
  final product = sure ?? made;
  // The server knows the whole shop. A product it names is there, also when this
  // phone has only some of them yet. With all of them here it was deleted.
  final known = product == null && !allHere && matched != null;
  final bare =
      (known
              ? DraftLine(
                  id: id,
                  productId: matched.productId,
                  name: matched.name,
                  unit: line.unit,
                )
              : product == null
              ? DraftLine(id: id, name: name, unit: unit)
              : DraftLine.of(product, id: id))
          .copyWith(
            said: name,
            newProduct: made?.toMap(),
            taxRate: line.gstPercent,
          );
  final counted = _withNumbers(
    bare,
    qty: line.qty,
    rate: line.buyRate,
    free: _freeOf(line, line.qty),
    printed: line.printedAmount,
  );
  return counted.copyWith(
    // "You paid 22 last time" is only for whoever may know what was paid.
    look: seesPrices && line.note.isNotEmpty
        ? line.note
        : line.lowConfidenceQty
        ? 'Is this number right?'
        : seesPrices && line.lowConfidenceRate
        ? 'Is this price right?'
        : '',
    couldBe: [
      for (final one in line.candidates)
        if (byId.containsKey(one.productId))
          if (_meant(
                line,
                qty: one.qty ?? line.qty,
                rate: one.buyRate ?? line.buyRate,
                productId: one.productId,
              )
              case final meant?)
            meant,
      ?_printed(line),
    ],
  );
}

Meant? _meant(
  BillScanLine line, {
  required double qty,
  required double rate,
  required String productId,
}) {
  if (qty <= 0 || qty != qty.roundToDouble()) return null;
  final free = _freeOf(line, qty);
  return Meant(
    productId: productId,
    pieces: qty.round() - free,
    free: free,
    amount: _amountOf(qty, rate, line.printedAmount),
  );
}

/// "2 BOX", as it stands on the paper. For whoever picks a product by hand.
Meant? _printed(BillScanLine line) {
  final said = line.saidQty ?? line.newItem?.qty ?? 0;
  if (said <= 0 || said != said.roundToDouble() || line.looseQty > 0) {
    return null;
  }
  return Meant(
    pieces: said.round(),
    free: line.freeQty == line.freeQty.roundToDouble()
        ? line.freeQty.round()
        : 0,
    amount: _amountOf(line.qty, line.buyRate, line.printedAmount),
    unit: line.saidUnit.isNotEmpty ? line.saidUnit : line.newItem?.unit ?? '',
  );
}

/// The server counts the free ones with the rest: 20 and 2 free are 22 that go into
/// the stock. How many of [qty] those are, or 0 when it does not come out even.
int _freeOf(BillScanLine line, double qty) {
  final said = line.saidQty ?? 0;
  if (line.freeQty <= 0 || line.looseQty > 0 || said <= 0) return 0;
  final free = qty * line.freeQty / (said + line.freeQty);
  return (free - free.roundToDouble()).abs() < 1e-6 ? free.round() : 0;
}

/// What the row comes to. The price of one was rounded, so the sum the paper has
/// itself is taken when it is the same one.
double? _amountOf(double qty, double rate, double? printed) {
  final amount = qty * rate;
  if (amount <= 0) return null;
  final same = printed != null && (printed / amount - 1).abs() < 0.01;
  return GoodsSums.paise(same ? printed : amount);
}

DraftLine _withNumbers(
  DraftLine bare, {
  required double qty,
  required double rate,
  required int free,
  required double? printed,
}) {
  // Two and a half of something that is counted in whole ones is a question.
  if (qty <= 0 || qty != qty.roundToDouble()) return bare;
  final counted = bare.copyWith(
    paid: Count.of(qty.round() - free, inBox: bare.inBox),
    free: Count.of(free, inBox: bare.inBox),
  );
  final amount = _amountOf(qty, rate, printed);
  return amount == null ? counted : counted.comingTo(amount);
}

/// The supplier of this name. "SHARMA TRADERS PVT LTD" on the paper is the "Sharma
/// Traders" of the shop, when no other one is.
VendorModel? vendorNamed(String name, List<VendorModel> vendors) {
  Set<String> words(String text) => {
    for (final word in text.toLowerCase().split(
      RegExp(r'[^\p{L}\p{M}\d]+', unicode: true),
    ))
      if (word.length > 1 && !_firm.contains(word)) word,
  };
  final wanted = words(name);
  if (wanted.isEmpty) return null;
  final found = [
    for (final v in vendors)
      if (words(v.name) case final theirs
          when theirs.isNotEmpty &&
              (theirs.containsAll(wanted) || wanted.containsAll(theirs)))
        v,
  ];
  return found.length == 1 ? found.single : null;
}

const _firm = {'pvt', 'ltd', 'llp', 'private', 'limited', 'and', 'the', 'ms'};

/// "2026-12-24", or as a paper has it: "24/12/26".
DateTime? _dayOf(String text, DateTime now) {
  final iso = DateTime.tryParse(text.trim());
  DateTime? day = iso;
  if (day == null) {
    final m = RegExp(
      r'^(\d{1,2})[-/. ](\d{1,2})[-/. ](\d{2,4})$',
    ).firstMatch(text.trim());
    if (m == null) return null;
    final year = int.parse(m[3]!);
    day = DateTime(
      year < 100 ? 2000 + year : year,
      int.parse(m[2]!),
      int.parse(m[1]!),
    );
  }
  // A day that was read wrong is worse than none.
  final ago = now.difference(day).inDays;
  return ago < 0 || ago > 400 ? null : DateTime(day.year, day.month, day.day);
}

/// "VIM BAR 200G" is "Vim Bar 200g": bills shout, and the list of the shop does
/// not. "blue soap", typed in a hurry, gets its first capital. A name that was
/// written with care stays as it is.
String tidyName(String printed) {
  if (printed == printed.toLowerCase() && printed.isNotEmpty) {
    return printed[0].toUpperCase() + printed.substring(1);
  }
  if (printed != printed.toUpperCase()) return printed;
  return printed
      .split(' ')
      .map((word) {
        if (word.isEmpty) return word;
        // "200G", "1LTR". A litre alone is written big.
        final size = RegExp(r'^([\d.]+)([A-Z]+)$').firstMatch(word);
        if (size != null) {
          return size[2] == 'L' ? word : '${size[1]}${size[2]!.toLowerCase()}';
        }
        // Without a vowel it is no word but letters: "KCP".
        return RegExp('[AEIOUY]').hasMatch(word)
            ? word[0] + word.substring(1).toLowerCase()
            : word;
      })
      .join(' ');
}
