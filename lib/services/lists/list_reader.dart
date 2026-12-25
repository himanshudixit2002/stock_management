/// Makes goods, or people, out of the cells of a file.
///
/// It looks for the row of headings, which is seldom the first one. A heading
/// proposes what a column is and the cells under it decide: a price is a number,
/// a place is a word, and a column of GST rates holds only rates there are. What
/// stays open is left for the person to say, with a real product before them.
library;

import 'dart:math' as math;

import '../shop_scan/spoken_value.dart' show latinDigits;
import 'list_cells.dart';
import 'list_words.dart';
import 'sheet_file.dart';
import 'typed_list.dart';
import 'typed_people.dart' show isOverKhata;

enum ListKind { goods, people }

/// One column of the file and what it was taken for.
class ListColumn {
  const ListColumn(this.index, this.heading, this.field, {this.place = ''});

  final int index;

  /// As it stands in the file, or empty.
  final String heading;

  /// Null when nothing is brought from it.
  final ListField? field;

  /// Set when the column holds the stock of one place.
  final String place;
}

/// One thing on a shelf, as the list has it. Null and empty mean that the list
/// says nothing, never that it is 0.
class ListGoods {
  const ListGoods({
    this.source,
    this.sheet = '',
    this.row = 0,
    required this.name,
    this.category = '',
    this.company = '',
    this.size = '',
    this.sizeGuessed = false,
    this.barcode = '',
    this.barcodeCut = false,
    this.hsn = '',
    this.gst,
    this.gstInside,
    this.mrp,
    this.sell,
    this.cost,
    this.stock,
    this.loose = 0,
    this.unit = '',
    this.places = const {},
    this.place = '',
    this.stockBefore,
    this.newStock = const {},
    this.placesBefore = const {},
    this.changed,
    this.packUnit = '',
    this.inPack = 0,
    this.low,
    this.supplier = '',
    this.note = '',
    this.id = '',
    this.strange = const {},
  });

  /// The row it came from, to show its cells.
  final SheetRow? source;
  final String sheet;

  /// Its number in the file.
  final int row;

  final String name;
  final String category;
  final String company;
  final String size;

  /// Excel had made a date of the size.
  final bool sizeGuessed;
  final String barcode;

  /// The barcode was there, but Excel had cut it short.
  final bool barcodeCut;
  final String hsn;
  final double? gst;

  /// Whether the GST is in [sell], where the list says it for each thing.
  final bool? gstInside;
  final double? mrp;
  final double? sell;
  final double? cost;

  /// As written, so 12.5 is still 12.5.
  final double? stock;

  /// 5 in "2 box 5 pcs", where [stock] is 2.
  final int loose;

  /// What [stock] is counted in, as written.
  final String unit;

  /// The stock by place, where the list has it so.
  final Map<String, double> places;

  /// Where all of [stock] is, or where the thing lies.
  final String place;

  /// In our own file: the stock at the moment it was made, and by place.
  final double? stockBefore;
  final Map<String, double> placesBefore;

  /// In our own file: what somebody wrote into the yellow column, by place. Under
  /// an empty name where the column is for all of it.
  final Map<String, double> newStock;

  /// In our own file: the cells a person has changed. Null when nobody can tell,
  /// because the file has no copy of how it was.
  final Set<ListField>? changed;
  final String packUnit;
  final int inPack;
  final int? low;
  final String supplier;
  final String note;
  final String id;

  /// Cells that have something in them nobody could read: {sell: "10-12"}.
  final Map<ListField, String> strange;

  ListGoods copyWith({
    String? name,
    String? category,
    String? size,
    double? mrp,
    double? sell,
    double? cost,
    double? stock,
    String? unit,
    double? gst,
  }) => ListGoods(
    source: source,
    sheet: sheet,
    row: row,
    name: name ?? this.name,
    category: category ?? this.category,
    company: company,
    size: size ?? this.size,
    sizeGuessed: sizeGuessed && size == null,
    barcode: barcode,
    barcodeCut: barcodeCut,
    hsn: hsn,
    gst: gst ?? this.gst,
    gstInside: gstInside,
    mrp: mrp ?? this.mrp,
    sell: sell ?? this.sell,
    cost: cost ?? this.cost,
    stock: stock ?? this.stock,
    loose: loose,
    unit: unit ?? this.unit,
    places: places,
    place: place,
    stockBefore: stockBefore,
    newStock: newStock,
    placesBefore: placesBefore,
    changed: changed,
    packUnit: packUnit,
    inPack: inPack,
    low: low,
    supplier: supplier,
    note: note,
    id: id,
    strange: strange,
  );

  /// Held against [was], the same thing as it stood in the file when it was made.
  ListGoods against(ListGoods was) {
    bool same(double? a, double? b) => (a ?? 0) == (b ?? 0);
    bool samePlaces() =>
        places.length == was.places.length &&
        places.entries.every((e) => was.places[e.key] == e.value);
    return _with(
      placesBefore: was.places,
      stockBefore: stockBefore ?? was.stockBefore ?? was.stock,
      changed: {
        if (name != was.name) ListField.name,
        if (category != was.category) ListField.category,
        if (company != was.company) ListField.company,
        if (size != was.size) ListField.size,
        if (barcode != was.barcode) ListField.barcode,
        if (hsn != was.hsn) ListField.hsn,
        if (gst != was.gst) ListField.gst,
        if (!same(mrp, was.mrp)) ListField.mrp,
        if (!same(sell, was.sell)) ListField.sell,
        if (!same(cost, was.cost)) ListField.cost,
        if (!same(stock, was.stock)) ListField.stock,
        if (!samePlaces() || place != was.place) ListField.places,
        if (newStock.isNotEmpty) ListField.newStock,
        if (unit != was.unit) ListField.unit,
        if (packUnit != was.packUnit || inPack != was.inPack) ListField.inPack,
        if (low != was.low) ListField.low,
        if (supplier != was.supplier) ListField.supplier,
        if (note != was.note) ListField.note,
      },
    );
  }

  /// Only what a person has changed, for a thing the shop has. What stands there
  /// unchanged says nothing: it is older than what the shop knows.
  ListGoods get onlyChanged {
    final changed = this.changed;
    if (changed == null) return this;
    bool has(ListField field) => changed.contains(field);
    return ListGoods(
      source: source,
      sheet: sheet,
      row: row,
      name: name,
      category: has(ListField.category) ? category : '',
      company: has(ListField.company) ? company : '',
      size: has(ListField.size) ? size : '',
      sizeGuessed: sizeGuessed && has(ListField.size),
      barcode: has(ListField.barcode) ? barcode : '',
      barcodeCut: barcodeCut && has(ListField.barcode),
      hsn: has(ListField.hsn) ? hsn : '',
      gst: has(ListField.gst) ? gst : null,
      mrp: has(ListField.mrp) ? mrp : null,
      sell: has(ListField.sell) ? sell : null,
      cost: has(ListField.cost) ? cost : null,
      stock: has(ListField.stock) ? stock : null,
      loose: loose,
      unit: has(ListField.unit) ? unit : '',
      places: has(ListField.places) ? places : const {},
      place: has(ListField.places) ? place : '',
      stockBefore: stockBefore,
      newStock: newStock,
      placesBefore: placesBefore,
      changed: changed,
      packUnit: has(ListField.inPack) ? packUnit : '',
      inPack: has(ListField.inPack) ? inPack : 0,
      low: has(ListField.low) ? low : null,
      supplier: has(ListField.supplier) ? supplier : '',
      note: has(ListField.note) ? note : '',
      id: id,
      strange: strange,
    );
  }

  /// A row that was copied to make another product out of it. The id and the
  /// barcode are of the first one, and so is a count nobody has touched.
  ListGoods copiedFrom(ListGoods first) => _with(
    id: '',
    barcode: barcode == first.barcode ? '' : barcode,
    withoutStock:
        stock == first.stock &&
        places.entries.every((e) => first.places[e.key] == e.value),
    isCopy: true,
  );

  ListGoods _with({
    double? stockBefore,
    Map<String, double>? placesBefore,
    Set<ListField>? changed,
    String? id,
    String? barcode,
    bool withoutStock = false,
    bool isCopy = false,
  }) => ListGoods(
    source: source,
    sheet: sheet,
    row: row,
    name: name,
    category: category,
    company: company,
    size: size,
    sizeGuessed: sizeGuessed,
    barcode: barcode ?? this.barcode,
    barcodeCut: barcodeCut,
    hsn: hsn,
    gst: gst,
    gstInside: gstInside,
    mrp: mrp,
    sell: sell,
    cost: cost,
    stock: withoutStock ? null : stock,
    loose: loose,
    unit: unit,
    places: withoutStock ? const {} : places,
    place: place,
    stockBefore: isCopy ? null : stockBefore ?? this.stockBefore,
    newStock: newStock,
    placesBefore: placesBefore ?? this.placesBefore,
    changed: changed ?? (isCopy ? null : this.changed),
    packUnit: packUnit,
    inPack: inPack,
    low: low,
    supplier: supplier,
    note: note,
    id: id ?? this.id,
    strange: strange,
  );
}

/// Somebody the shop sells to or buys from.
class ListPerson {
  const ListPerson({
    this.source,
    this.row = 0,
    required this.name,
    this.phone = '',
    this.email = '',
    this.gstin = '',
    this.address = '',
    this.balance = 0,
    this.theyOwe,
    this.stillOpen = false,
    this.minus = false,
    this.supplier,
    this.id = '',
    this.note = '',
    this.changed,
    this.sumTyped = false,
  });

  final SheetRow? source;
  final int row;
  final String name;
  final String phone;
  final String email;
  final String gstin;
  final String address;

  /// Never below 0. [theyOwe] says which way, and is null when the list does
  /// not.
  final double balance;
  final bool? theyOwe;

  /// "450 baki": open in the usual way, a customer owes it and to a supplier the
  /// shop does.
  final bool stillOpen;

  /// The amount is below nought: the other way round than the plain ones.
  final bool minus;

  /// True for somebody the shop buys from. Null when the list does not say.
  final bool? supplier;

  /// In our own file: who it is, and what the shop has noted about them.
  final String id;
  final String note;

  /// In our own file: the cells somebody has changed. Null when nobody can tell.
  final Set<ListField>? changed;

  /// In our own file: another amount was typed over what is open. It is worked
  /// out from bills and the khata, so a file cannot change it.
  final bool sumTyped;

  ListPerson _with({
    String? id,
    Set<ListField>? changed,
    bool sumTyped = false,
    bool withoutSum = false,
  }) => ListPerson(
    source: source,
    row: row,
    name: name,
    phone: phone,
    email: email,
    gstin: gstin,
    address: address,
    balance: withoutSum ? 0 : balance,
    theyOwe: withoutSum ? null : theyOwe,
    stillOpen: stillOpen && !withoutSum,
    minus: minus,
    supplier: supplier,
    id: id ?? this.id,
    note: note,
    changed: changed,
    sumTyped: sumTyped,
  );

  /// Held against [was], the same one as they stood in the file when it was made.
  ListPerson against(ListPerson was) => _with(
    sumTyped: balance != was.balance || theyOwe != was.theyOwe,
    changed: {
      if (name != was.name) ListField.name,
      if (phone != was.phone) ListField.phone,
      if (email != was.email) ListField.email,
      if (gstin != was.gstin) ListField.gstin,
      if (address != was.address) ListField.address,
      if (note != was.note) ListField.note,
    },
  );

  /// A row that was copied to write somebody else into it. What is open is theirs
  /// only when it was typed over.
  ListPerson copiedFrom(ListPerson first) =>
      _with(id: '', withoutSum: balance == first.balance);
}

/// Why a row was not used.
enum LeftWhy { noName, note }

typedef LeftRow = ({int row, String text, LeftWhy why});

/// A file, understood.
class ReadList {
  const ReadList({
    required this.kind,
    required this.kindSure,
    required this.columns,
    this.goods = const [],
    this.people = const [],
    this.left = const [],
    this.shelves = const [],
    this.headings = true,
    this.ours = false,
    this.supplierLikely = false,
    this.askOwner = false,
    this.costHasGst,
    this.sellHasGst,
    this.isStillOpen = false,
    this.unsure = const {},
    this.sheet = '',
    this.otherSheets = const [],
    this.typed = false,
    this.knowsChanges = false,
    this.gone = const [],
  });

  final ListKind kind;

  /// Whether the list says itself if it is about goods or about people.
  final bool kindSure;
  final List<ListColumn> columns;
  final List<ListGoods> goods;
  final List<ListPerson> people;
  final List<LeftRow> left;

  /// Lines like "BISCUITS" that were taken for the name of a shelf.
  final List<String> shelves;

  /// False when no row says what the columns are.
  final bool headings;

  /// Written by this app.
  final bool ours;

  /// It looks like the rate list of a wholesaler.
  final bool supplierLikely;

  /// "Rate" can be what the shop takes or what it pays, and nothing tells.
  final bool askOwner;

  /// Whether GST is in the price the shop pays, where the list says so: "Rate
  /// (excl. GST)", or "GST extra" above it.
  final bool? costHasGst;

  /// Whether the GST is in the prices customers pay, as far as the list says it.
  final bool? sellHasGst;

  /// The heading over the amounts says that they are still to be paid: "Udhar",
  /// "Pending". "Balance" does not say who owes whom.
  final bool isStillOpen;

  /// What could not be told from the headings and the cells.
  final Set<ListField> unsure;
  final String sheet;

  /// Sheets that were not read, because they are about something else.
  final List<String> otherSheets;

  /// Somebody typed it, so there are no columns.
  final bool typed;

  /// A file of ours that has a copy of how it was: only what a person changed in
  /// it counts.
  final bool knowsChanges;

  /// Names in that copy whose rows were deleted. Nothing happens to them.
  final List<String> gone;

  bool get isEmpty => goods.isEmpty && people.isEmpty;

  ListColumn? column(ListField field) =>
      columns.where((c) => c.field == field).firstOrNull;

  bool has(ListField field) => column(field) != null;

  /// The list brings stock.
  bool get hasStock =>
      typed && goods.any((g) => g.stock != null) ||
      has(ListField.stock) ||
      has(ListField.newStock) ||
      has(ListField.places) ||
      columns.any((c) => c.place.isNotEmpty);
}

/// Reads [sheets].
///
/// [chosen] is what a person said about a column, by field; null for "none of
/// them". [learned] are headings this shop has explained before. [places] are
/// the names of the shop's places, for a list with a column for each.
ReadList readSheets(
  List<SheetTable> sheets, {
  Map<ListField, int?> chosen = const {},
  bool? fromSupplier,
  ListKind? kind,
  String? sheet,
  Map<String, ListField> learned = const {},
  Iterable<String> places = const [],
  Iterable<String> shopNames = const [],
}) {
  // The copies of how our own file was are no lists of their own.
  final ending = ', ${asItWas.toLowerCase()}';
  final copies = {
    for (final table in sheets)
      if (table.name == asItWas)
        'Products': table
      else if (table.name.endsWith(ending))
        table.name.substring(0, table.name.length - ending.length): table,
  };
  final shown = [
    for (final table in sheets)
      if (!copies.containsValue(table)) table,
  ];
  if (shown.isEmpty) return _readShown(sheets, places: places);
  final list = _readShown(
    shown,
    chosen: chosen,
    fromSupplier: fromSupplier,
    kind: kind,
    sheet: sheet,
    learned: learned,
    places: places,
    shopNames: shopNames,
    ours: copies.isNotEmpty,
  );
  if (!list.ours) return list;
  // Somebody may have given the sheet another name.
  final copy =
      copies[list.sheet] ?? (copies.length == 1 ? copies.values.single : null);
  final was = copy == null
      ? null
      : _readShown([copy], kind: list.kind, places: places, ours: true);
  return list.kind == ListKind.people
      ? _asChanged(
          list,
          was?.people,
          id: (p) => p.id,
          called: (p) => p.name,
          withId: (p, id) => p._with(id: id),
          against: (p, was) => p.against(was),
          copied: (p, first) => p.copiedFrom(first),
        )
      : _asChanged(
          list,
          was?.goods,
          id: (g) => g.id,
          called: (g) => '${g.name}|${g.size}',
          withId: (g, id) => g._with(id: id),
          against: (g, was) => g.against(was),
          copied: (g, first) => g.copiedFrom(first),
        );
}

/// What to say about a file of ours that is only for reading, because bills and
/// stock changes cannot come back. Null for every other file.
String? onlyForReading(List<SheetTable> sheets) {
  final headings = {
    for (final cell
        in sheets.firstOrNull?.rows.firstOrNull?.filled ?? const <SheetCell>[])
      plainHeading(cell.text),
  };
  if (headings.containsAll(const {'bill number', 'before tax', 'total'})) {
    return 'These are the bills of a shop, for reading. They cannot be brought '
        'in. To correct a bill, open it in the app.';
  }
  if (headings.containsAll(const {'stock went by', 'how many'})) {
    return 'These are the stock changes of a shop, for reading. To write new '
        'counts, take out the file with your products.';
  }
  return null;
}

/// Our own file held against the copy of how it [was], if it still has one.
ReadList _asChanged<T extends Object>(
  ReadList list,
  List<T>? was, {
  required String Function(T) id,
  required String Function(T) called,
  required T Function(T, String id) withId,
  required T Function(T, T was) against,
  required T Function(T, T first) copied,
}) {
  final before = {
    for (final one in was ?? const [])
      if (id(one).isNotEmpty) id(one): one,
  };
  // The column with the ids looks like rubbish, so somebody may have deleted it.
  final byName = <String, T?>{};
  for (final one in before.values) {
    byName.update(called(one), (_) => null, ifAbsent: () => one);
  }
  final all = list.kind == ListKind.people ? list.people : list.goods;
  final rows = [
    for (final one in all.cast<T>())
      if (byName[called(one)] case final own? when id(one).isEmpty)
        withId(one, id(own))
      else
        one,
  ];
  // Whoever wants one more copies a row and writes another name into it. Then two
  // have the same id, and the old one is still called as before.
  final first = <String, T>{};
  for (final one in rows) {
    if (id(one).isEmpty) continue;
    final had = first[id(one)];
    final old = before[id(one)];
    if (had == null ||
        old != null &&
            called(had) != called(old) &&
            called(one) == called(old)) {
      first[id(one)] = one;
    }
  }
  final now = [
    for (final one in rows)
      if (first[id(one)] case final own?)
        if (called(one) != called(own))
          copied(one, own)
        else if (before[id(one)] case final old?)
          against(one, old)
        else
          one
      else
        one,
  ];
  return ReadList(
    kind: list.kind,
    kindSure: list.kindSure,
    columns: list.columns,
    goods: list.kind == ListKind.people ? const [] : now.cast<ListGoods>(),
    people: list.kind == ListKind.people ? now.cast<ListPerson>() : const [],
    left: list.left,
    shelves: list.shelves,
    headings: list.headings,
    ours: true,
    sheet: list.sheet,
    otherSheets: list.otherSheets,
    knowsChanges: before.isNotEmpty,
    gone: [
      for (final MapEntry(:key, :value) in before.entries)
        if (!first.containsKey(key)) called(value).split('|').first,
    ],
  );
}

ReadList _readShown(
  List<SheetTable> sheets, {
  Map<ListField, int?> chosen = const {},
  bool? fromSupplier,
  ListKind? kind,
  String? sheet,
  Map<String, ListField> learned = const {},
  Iterable<String> places = const [],
  Iterable<String> shopNames = const [],
  bool ours = false,
}) {
  final looks = [for (final table in sheets) _Look(table, kind, learned)];
  // Our own file has a sheet for each list. Else the fullest one.
  final main =
      looks.where((l) => l.table.name == sheet).firstOrNull ??
      looks
          .where((l) => l.table.name == 'Products' && l.headingAt != null)
          .firstOrNull ??
      looks.reduce((a, b) => b.weight > a.weight ? b : a);
  final parts = [
    main,
    // A wholesaler makes a sheet for each company, all with the same headings.
    if (main.headingAt != null && main.table.name != 'Products')
      for (final look in looks)
        if (!identical(look, main) && look.sameHeadings(main)) look,
  ]..sort((a, b) => looks.indexOf(a) - looks.indexOf(b));
  return _Reader(
    main: main,
    parts: parts,
    others: [
      for (final look in looks)
        if (!parts.contains(look) && look.table.name.isNotEmpty)
          look.table.name,
    ],
    chosen: chosen,
    fromSupplier: fromSupplier,
    places: places,
    shopNames: shopNames,
    ours: ours,
  ).read();
}

/// Lines somebody typed, as goods. [fromSupplier]: their prices are what the shop
/// pays. Null when nobody has said whose they are.
ReadList typedGoods(
  List<TypedLine> lines, {
  bool? fromSupplier,
  bool? gstInside,
}) => ReadList(
  kind: ListKind.goods,
  kindSure: true,
  columns: const [],
  typed: true,
  askOwner: fromSupplier == null && _onlyPrices(lines),
  costHasGst: gstInside,
  goods: [
    for (final line in lines)
      ListGoods(
        row: line.number,
        name: line.name,
        category: line.category,
        size: line.name.contains(line.size) ? '' : line.size,
        gst: line.gst,
        mrp: line.mrp,
        sell: fromSupplier ?? false ? null : line.price,
        cost: line.cost ?? (fromSupplier ?? false ? line.price : null),
        stock: line.count,
        unit: line.unit,
        packUnit: line.packUnit,
        inPack: line.inPack,
      ),
  ],
);

/// Prices and no counts: what a wholesaler sends, or the price list of the shop.
bool _onlyPrices(List<TypedLine> lines) {
  final priced = lines.where((l) => (l.price ?? l.cost ?? l.mrp) != null);
  return priced.length * 2 > lines.length &&
      lines.where((l) => l.count != null).length * 5 < lines.length;
}

/// What [chosen] becomes when a person says that [field] is in [column].
///
/// Whoever had that column before takes the one that is free now, when both are
/// prices: two prices the wrong way round are put right with one tap.
Map<ListField, int?> chooseColumn(
  ReadList list,
  Map<ListField, int?> chosen,
  ListField field,
  int? column,
) {
  final next = {...chosen, field: column};
  if (column == null) return next;
  final had = list.column(field)?.index;
  for (final other in list.columns) {
    if (other.index != column || other.field == null || other.field == field) {
      continue;
    }
    const money = {ListField.sell, ListField.cost, ListField.mrp};
    next[other.field!] = money.contains(other.field) && money.contains(field)
        ? had
        : null;
  }
  return next;
}

/// The rows best shown as an example: everything filled in, and no two numbers
/// the same, so that a mix-up can be seen. Those of [known], what the shop has,
/// come first: they know those prices by heart.
List<int> goodExamples(
  ReadList list, {
  int most = 12,
  Set<ListGoods> known = const {},
}) {
  int filled(ListGoods g) => [
    g.sell,
    g.cost,
    g.mrp,
    g.stock ?? g.places.values.firstOrNull,
    g.gst,
  ].nonNulls.length;
  bool clear(ListGoods g) {
    final numbers = [g.sell, g.cost, g.mrp, g.stock].nonNulls.toList();
    return numbers.toSet().length == numbers.length;
  }

  int worth(ListGoods g) =>
      (known.contains(g) ? 100 : 0) +
      filled(g) * 4 +
      (clear(g) ? 2 : 0) +
      (g.name.length <= 28 ? 1 : 0) -
      g.strange.length;
  final order = [
    for (var i = 0; i < list.goods.length; i++)
      if (i < 400 || known.contains(list.goods[i])) i,
  ];
  final worths = {for (final i in order) i: worth(list.goods[i])};
  order.sort((a, b) {
    final by = worths[b]! - worths[a]!;
    return by != 0 ? by : a - b;
  });
  return order.take(most).toList();
}

// ---------------------------------------------------------------- one sheet

/// Rows looked through for the headings: a name, an address and a date can
/// stand above them.
const int _headingsWithin = 25;

class _Look {
  _Look(this.table, ListKind? kind, this.learned) {
    var best = 1.0;
    for (final (i, row) in table.rows.take(_headingsWithin).indexed) {
      for (final people in const [false, true]) {
        if (kind != null && (kind == ListKind.people) != people) continue;
        final score = _score(row, people);
        if (score > best) {
          best = score;
          headingAt = i;
        }
      }
    }
    // Nothing but names, with "Item" over them.
    if (headingAt == null &&
        table.rows.every((r) => r.filled.length == 1) &&
        meaning(table.rows.first.filled.single, false)?.field ==
            ListField.name) {
      headingAt = 0;
    }
    final signs = _signs();
    goodsSigns = signs.goods;
    peopleSigns = signs.people;
    this.kind =
        kind ?? (peopleSigns > goodsSigns ? ListKind.people : ListKind.goods);
  }

  final SheetTable table;
  final Map<String, ListField> learned;
  int? headingAt;
  late final ListKind kind;
  late final int goodsSigns;
  late final int peopleSigns;

  SheetRow? get heading => headingAt == null ? null : table.rows[headingAt!];
  Iterable<SheetRow> get body => table.rows.skip((headingAt ?? -1) + 1);
  Iterable<SheetRow> get above => table.rows.take(headingAt ?? 0);

  /// How much it has to say. A sheet with headings always comes first.
  double get weight => (headingAt == null ? 0 : 100000) + body.length * 1.0;

  HeadingMeaning? meaning(SheetCell? cell, bool people) {
    if (cell == null || cell.number != null) return null;
    final known = learned[plainHeading(cell.text)];
    if (known != null) return HeadingMeaning(known);
    return meaningOf(cell.text, people: people);
  }

  double _score(SheetRow row, bool people) {
    final cells = row.filled.where((c) => !c.shared).toList();
    if (cells.length < 2) return 0;
    final fields = <ListField>{};
    var score = 0.0;
    for (final cell in cells) {
      if (cell.number != null || cell.day != null || _isFigure(cell.text)) {
        score -= 2;
        continue;
      }
      final said = meaning(cell, people);
      if (said == null) {
        score -= 0.5;
      } else {
        fields.add(said.field);
        score += said.sure ? 2 : 1;
      }
    }
    return fields.length >= 2 ? score : 0;
  }

  static const _goodsWeight = {
    ListField.mrp: 3,
    ListField.sell: 3,
    ListField.cost: 3,
    ListField.rate: 2,
    ListField.stock: 2,
    ListField.hsn: 3,
    ListField.barcode: 2,
    ListField.unit: 2,
    ListField.gst: 2,
    ListField.cgst: 2,
    ListField.low: 2,
    ListField.inPack: 2,
    ListField.category: 1,
    ListField.size: 1,
    ListField.places: 2,
  };
  static const _peopleWeight = {
    ListField.phone: 3,
    ListField.gstin: 3,
    ListField.toGet: 2,
    ListField.toGive: 2,
    ListField.balance: 2,
    ListField.personKind: 1,
    ListField.address: 1,
    ListField.email: 1,
  };

  ({int goods, int people}) _signs() {
    var goods = 0;
    var people = 0;
    for (final cell in heading?.filled ?? const <SheetCell>[]) {
      goods += _goodsWeight[meaning(cell, false)?.field] ?? 0;
      people += _peopleWeight[meaning(cell, true)?.field] ?? 0;
      final said = plainHeading(cell.text);
      if (RegExp(
        r'\b(?:item|items|product|products|goods|material|medicine|article)\b|'
        'सामान|माल|वस्तु|उत्पाद',
      ).hasMatch(said)) {
        goods += 3;
      } else if (RegExp(
        r'\b(?:customer|party|ledger|account)\b|ग्राहक|पार्टी',
      ).hasMatch(said)) {
        people += 2;
      }
    }
    if (heading != null) return (goods: goods, people: people);
    // No word says what it is about, but the cells do. "Lux Soap, 12, 33, 38":
    // nobody owes three amounts, and only a person has a phone number.
    final rows = table.rows.take(200).toList();
    final columns = rows.fold(0, (n, r) => math.max(n, r.cells.length));
    var figures = 0;
    for (var i = 0; i < columns; i++) {
      final cells = [for (final row in rows) ?row[i]];
      bool most(bool Function(SheetCell cell) test) =>
          cells.where(test).length * 2 > cells.length;
      if (cells.isEmpty) continue;
      if (most((c) => phoneIn(c).length >= 10 && _looksCalled(c))) {
        people += 3;
      } else if (most((c) => c.number != null || _isFigure(c.text))) {
        figures++;
      }
    }
    return (goods: figures >= 2 ? goods + 2 : goods, people: people);
  }

  /// Ten figures that begin as phone numbers do, and no barcode.
  static bool _looksCalled(SheetCell cell) => RegExp(
    r'^(?:91)?[6-9]\d{9}$',
  ).hasMatch(latinDigits(wordsIn(cell)).replaceAll(RegExp('[^0-9]'), ''));

  bool sameHeadings(_Look other) {
    final mine = heading;
    final theirs = other.heading;
    if (mine == null || theirs == null) return false;
    List<String> plain(SheetRow row) => [
      for (final cell in row.cells) plainHeading(cell?.text ?? ''),
    ];
    String key(SheetRow row) =>
        plain(row).join('|').replaceFirst(RegExp(r'\|+$'), '');
    return key(mine) == key(theirs);
  }
}

bool _isFigure(String text) =>
    RegExp(r'\d').hasMatch(text) &&
    text
        .replaceAll(RegExp(r'[\d.,₹%/\-\s]'), '')
        .replaceAll(RegExp('^(?:rs|inr)\$', caseSensitive: false), '')
        .isEmpty;

/// What stands in a column, from its first few hundred rows.
class _Cells {
  _Cells(this.cells)
    : filled = cells.length,
      words = cells.where((c) => _letters.hasMatch(c.text)).length;

  static final RegExp _letters = RegExp(r'\p{L}\p{M}*\p{L}', unicode: true);

  final List<SheetCell> cells;
  final int filled;

  /// Cells with letters in them.
  final int words;

  late final int different = {for (final c in cells) c.text}.length;

  bool _most(bool Function(SheetCell) test, [double share = 0.6]) =>
      filled == 0 || cells.where(test).length >= filled * share;

  late final bool wordy = filled > 0 && words >= filled * 0.5;
  late final bool money = _most(
    (c) => moneyIn(c) != null || saysNothing(c) || _figures(c),
  );
  late final bool counts = _most(
    (c) => countIn(c) != null || saysNothing(c) || _figures(c),
  );

  /// "10-12", "5+1": not one number, but nothing else either.
  static bool _figures(SheetCell cell) =>
      cell.day == null &&
      !cell.percent &&
      !cell.text.contains('%') &&
      RegExp(r'\d').hasMatch(cell.text) &&
      !RegExp(r'\p{L}{4}', unicode: true).hasMatch(cell.text);
  late final bool rates = _most((c) => !gstIn(c).strange, 0.8);
  late final bool halfRates = _most((c) => !gstIn(c, half: true).strange, 0.8);
  late final bool hsn = _most((c) => hsnIn(c).isNotEmpty, 0.5);
  late final bool phones = _most((c) => phoneIn(c).length >= 6, 0.5);
  late final bool sums = _most((c) => balanceIn(c) != null || saysNothing(c));

  /// 1, 2, 3: the place in the list.
  late final bool running = () {
    var inOrder = 0;
    int? last;
    for (final c in cells) {
      final n = c.number ?? double.tryParse(c.text.replaceAll('.', ''));
      if (n == null || n != n.roundToDouble()) return false;
      if (last == null && n > 1) return false;
      if (last != null && n == last + 1) inOrder++;
      last = n.toInt();
    }
    return filled > 1 && inOrder >= (filled - 1) * 0.8;
  }();

  bool fits(ListField field) => switch (field) {
    ListField.name => wordy || filled == 0,
    ListField.mrp ||
    ListField.sell ||
    ListField.cost ||
    ListField.rate => money,
    ListField.stock ||
    ListField.stockBefore ||
    ListField.low ||
    ListField.inPack => counts,
    ListField.gst => rates,
    ListField.cgst || ListField.sgst => halfRates,
    ListField.hsn => hsn,
    ListField.phone => phones,
    ListField.balance || ListField.toGet || ListField.toGive => sums,
    ListField.place ||
    ListField.unit ||
    ListField.packUnit ||
    ListField.category ||
    ListField.supplier => wordy || filled == 0,
    _ => true,
  };
}

/// The digits of a phone number, without +91. One of another country keeps its
/// plus.
String phoneIn(SheetCell? cell) {
  // "98765 43210 / 91234 56789": the first one.
  final first = wordsIn(cell).split(RegExp(r'[/,;]')).first;
  final digits = latinDigits(first).replaceAll(RegExp('[^0-9]'), '');
  if (first.trimLeft().startsWith('+') && !digits.startsWith('91')) {
    return '+$digits';
  }
  final extra = digits.length == 12 && digits.startsWith('91')
      ? 2
      : digits.length == 11 && digits.startsWith('0')
      ? 1
      : 0;
  return digits.substring(extra);
}

// ------------------------------------------------------------------ all of it

class _Reader {
  _Reader({
    required this.main,
    required this.parts,
    required this.others,
    required this.chosen,
    required this.fromSupplier,
    required this.places,
    this.shopNames = const [],
    this.ours = false,
  });

  final _Look main;
  final List<_Look> parts;
  final List<String> others;
  final Map<ListField, int?> chosen;
  final bool? fromSupplier;
  final Iterable<String> places;
  final Iterable<String> shopNames;

  /// Known to be written by this app, whatever columns are left.
  final bool ours;

  bool get _people => main.kind == ListKind.people;

  late final int _width = parts
      .expand((p) => p.table.rows)
      .fold(0, (w, r) => math.max(w, r.cells.length));
  late final List<_Cells> _stats = [
    for (var c = 0; c < _width; c++)
      _Cells([
        for (final row in main.body.take(300))
          if (!_isFoot(row)) ?row[c],
      ]),
  ];

  /// Which column holds what.
  final Map<ListField, int> _at = {};

  /// Columns that hold the stock of one place.
  final Map<int, String> _placeAt = {};
  final Set<ListField> _unsure = {};

  /// The yellow columns of our own file, with the place each is for.
  final Map<int, String> _newStockAt = {};

  late final Set<String> _headings = {
    for (final cell in main.heading?.filled ?? const <SheetCell>[])
      plainHeading(cell.text),
  };

  /// Written by this app.
  late final bool _ours =
      ours ||
      _headings.contains('stock when made') ||
      _headings.containsAll(const {'low stock threshold', 'locations'}) ||
      _headings.containsAll(const {'low stock limit', 'locations'}) ||
      _headings.containsAll(const {'low stock at', 'places'}) ||
      _headings.containsAll(const {'they owe you', 'you owe them', 'id'});

  /// What the heading of a column says of GST.
  final Map<int, bool> _withGst = {};
  bool _askOwner = false;
  bool _supplierLikely = false;

  String _heading(int column) => main.heading?[column]?.text ?? '';

  ReadList read() {
    if (main.headingAt == null) {
      _guessAll();
    } else {
      _byHeadings();
    }
    _byPerson();
    final columns = [
      for (var c = 0; c < _width; c++)
        ListColumn(
          c,
          _heading(c),
          _at.entries.where((e) => e.value == c).firstOrNull?.key,
          place: _placeAt[c] ?? '',
        ),
    ];
    final rows = _Rows(this)..read();
    final balance = _heading(_at[ListField.balance] ?? -1);
    // "Udhaar khata" over a list says it for all of it.
    final over = [
      main.table.name,
      for (final row in main.above) ...row.filled.map((c) => c.text),
      ...rows.over,
    ].join(' ');
    return ReadList(
      kind: main.kind,
      kindSure:
          _people && main.peopleSigns >= 2 ||
          !_people && main.goodsSigns >= 2 ||
          _people != (main.peopleSigns > main.goodsSigns),
      columns: columns,
      goods: rows.goods,
      people: rows.people,
      left: rows.left,
      shelves: rows.shelves,
      headings: main.headingAt != null,
      ours: _ours,
      supplierLikely: _supplierLikely,
      askOwner: _askOwner && fromSupplier == null,
      costHasGst: _withGst[_at[ListField.cost]] ?? _gstInTitle,
      sellHasGst:
          _withGst[_at[ListField.sell]] ?? _gstInTitle ?? _gstByMrp(rows.goods),
      isStillOpen:
          saysOpen(balance) ||
          plainHeading(balance) == 'left to pay' ||
          sideIn(over) == null && saysOpen(over),
      unsure: _unsure,
      sheet: main.table.name,
      otherSheets: others,
    );
  }

  // ------------------------------------------------------------- the columns

  void _byHeadings() {
    final sure = <ListField, bool>{};
    void take(ListField field, int column, {required bool isSure}) {
      final had = _at[field];
      if (had != null) {
        final better =
            isSure && sure[field] == false ||
            field == ListField.barcode && _packCodes(column) > _packCodes(had);
        if (!better) return;
      }
      _at[field] = column;
      sure[field] = isSure;
    }

    for (var c = 0; c < _width; c++) {
      final cell = main.heading?[c];
      if (_ours && cell != null) {
        final plain = plainHeading(cell.text);
        if (plain == 'new stock' || plain.startsWith('new stock ')) {
          // "New stock, Godown"
          final place = plain.substring('new stock'.length).trim();
          _newStockAt[c] =
              places.where((p) => plainHeading(p) == place).firstOrNull ??
              cell.text.split(',').skip(1).join(',').trim();
          continue;
        }
      }
      final said = main.meaning(cell, _people);
      if (said == null) continue;
      if (said.withTax case final inside?) _withGst[c] = inside;
      var field = said.field == ListField.newStock
          ? ListField.stock
          : said.field;
      final cells = _stats[c];
      // Over goods, "Balance" is what is left of them.
      if (!_people && field == ListField.balance) field = ListField.stock;
      if (!_people && _isPlaceWithStock(cell!.text, field, cells)) {
        _placeAt[c] = _placeName(cell.text);
        continue;
      }
      if (field == ListField.place && !cells.wordy && cells.counts) {
        // "Godown Stock"
        field = ListField.stock;
      }
      if (field == ListField.skip ||
          field == ListField.notBrought ||
          !cells.fits(field)) {
        continue;
      }
      take(field, c, isSure: said.sure);
    }
    // One place with its stock is just the stock.
    if (_placeAt.length == 1 && !_at.containsKey(ListField.stock)) {
      _at[ListField.stock] = _placeAt.keys.single;
      _placeAt.clear();
    }
    if (!_at.containsKey(ListField.name)) {
      // A bill calls the name of the goods "Description".
      final note = _at[ListField.note];
      final column = _wordiest(free: note);
      if (column != null) {
        if (column == note) _at.remove(ListField.note);
        _at[ListField.name] = column;
        _unsure.add(ListField.name);
      }
    }
    if (!_people) _whichRate();
  }

  int _packCodes(int column) =>
      _stats[column].cells.where((c) => isPackCode(codeIn(c).code)).length;

  /// A column called "Godown", with numbers: how many are in the godown.
  bool _isPlaceWithStock(String heading, ListField? field, _Cells cells) {
    if (cells.filled == 0 || cells.wordy || !cells.counts) return false;
    final plain = plainHeading(heading);
    final one = plain.replaceAll(RegExp(r'\b(?:stock|qty|quantity)\b'), '');
    return places.any((p) => plainHeading(p) == one.trim()) ||
        field == ListField.place && one.trim() == plain;
  }

  String _placeName(String heading) {
    final plain = plainHeading(
      heading,
    ).replaceAll(RegExp(r'\b(?:stock|qty|quantity)\b'), '').trim();
    return places.where((p) => plainHeading(p) == plain).firstOrNull ??
        heading.trim();
  }

  late final String _title = main.above
      .expand((r) => r.filled)
      .map((c) => c.text.toLowerCase())
      .join(' ');

  /// "All rates are exclusive of GST", above the list.
  bool? get _gstInTitle => gstWords(_title);

  /// What would be dearer than the MRP once GST is on top has it inside.
  static bool? _gstByMrp(List<ListGoods> goods) {
    var (all, inside) = (0, 0);
    for (final g in goods) {
      final (sell, mrp, rate) = (g.sell ?? 0, g.mrp ?? 0, g.gst ?? 0);
      if (sell <= 0 || rate <= 0 || mrp < sell) continue;
      all++;
      if (sell * (1 + rate / 100) > mrp * 1.005) inside++;
    }
    return all > 0 && inside >= all * .6 ? true : null;
  }

  void _whichRate() {
    final rate = _at.remove(ListField.rate);
    final titled = RegExp(
      r'\b(?:rate|price)\s*list\b|\bwholesale|\bdistribut|\btraders\b',
    ).hasMatch(_title);
    final noStock =
        !_at.containsKey(ListField.stock) &&
        !_at.containsKey(ListField.places) &&
        _placeAt.isEmpty;
    _supplierLikely =
        noStock &&
        (titled ||
            _at.containsKey(ListField.mrp) &&
                (rate != null || _at.containsKey(ListField.cost)));
    if (rate == null) {
      final (sell, cost) = (_at[ListField.sell], _at[ListField.cost]);
      // What a wholesaler sells for is what the shop pays.
      if (fromSupplier ?? false) {
        if (cost == null && sell != null) {
          _at[ListField.cost] = _at.remove(ListField.sell)!;
        }
      } else {
        _askOwner =
            noStock && (sell == null ? cost != null : cost == null && titled);
      }
      return;
    }
    if (_at.containsKey(ListField.sell)) {
      _at.putIfAbsent(ListField.cost, () => rate);
    } else if (_at.containsKey(ListField.cost)) {
      _at[ListField.sell] = rate;
    } else {
      _askOwner = noStock;
      _at[fromSupplier ?? false ? ListField.cost : ListField.sell] = rate;
    }
  }

  /// Without headings only the name is plain to see. Which number is a price and
  /// which is a count, the person says.
  void _guessAll() {
    final name = _wordiest();
    if (name != null) _at[ListField.name] = name;
    final numbers = <int>[];
    for (var c = 0; c < _width; c++) {
      final cells = _stats[c];
      if (c == name || cells.filled == 0) continue;
      if (cells.wordy) {
        final unit = cells.cells
            .where((x) => countUnitOf(x.text) != null)
            .length;
        if (unit >= cells.filled * 0.7) {
          _at.putIfAbsent(ListField.unit, () => c);
        } else if (cells.counts) {
          // "12 pcs"
          _at.putIfAbsent(ListField.stock, () => c);
        } else if (cells.different <= math.max(2, cells.filled * 0.6)) {
          _at.putIfAbsent(ListField.category, () => c);
        }
        continue;
      }
      if (_people && cells.phones) {
        _at.putIfAbsent(ListField.phone, () => c);
        continue;
      }
      if (cells.running) continue;
      if (_packCodes(c) >= cells.filled * 0.6) {
        _at.putIfAbsent(ListField.barcode, () => c);
      } else if (cells.filled > 1 &&
          cells.rates &&
          cells.cells.any((x) => x.percent || x.text.contains('%'))) {
        _at.putIfAbsent(ListField.gst, () => c);
      } else if (cells.money || cells.counts) {
        numbers.add(c);
      }
    }
    if (numbers.isEmpty) return;
    if (_people) {
      // What is open stands last. "Is this right?" shows it, to be put right.
      _at.putIfAbsent(ListField.balance, () => numbers.last);
      return;
    }
    // One price, or two: it may be what a wholesaler asks, and the MRP.
    _askOwner = numbers.length < 3 && !_at.containsKey(ListField.stock);
    if (fromSupplier ?? false) {
      if (numbers.length == 1) {
        _at[ListField.cost] = numbers.single;
      } else {
        _unsure.addAll([ListField.cost, ListField.mrp]);
      }
      return;
    }
    _unsure.add(ListField.sell);
    if (numbers.length > 1) {
      _unsure.addAll([
        if (!_at.containsKey(ListField.stock)) ListField.stock,
        if (numbers.length > 2) ListField.cost,
      ]);
    } else {
      _at[ListField.sell] = numbers.single;
    }
  }

  /// The column with the most different words, for a name nobody announced.
  int? _wordiest({int? free}) {
    int? best;
    var most = 0;
    for (var c = 0; c < _width; c++) {
      if (c != free && _at.containsValue(c)) continue;
      final cells = _stats[c];
      if (cells.words < cells.filled * 0.6 ||
          cells.filled < math.max(1, main.body.take(300).length * 0.4)) {
        continue;
      }
      if (cells.different > most) {
        most = cells.different;
        best = c;
      }
    }
    return best;
  }

  void _byPerson() {
    for (final MapEntry(key: field, value: column) in chosen.entries) {
      _unsure.remove(field);
      if (column == null) {
        _at.remove(field);
        continue;
      }
      if (column < 0 || column >= _width) continue;
      _at.removeWhere((f, c) => c == column && f != field);
      _placeAt.remove(column);
      _at[field] = column;
    }
    _unsure.removeWhere(
      (f) =>
          f != ListField.name && _at.containsKey(f) && main.headingAt != null,
    );
  }

  static final RegExp _foot = RegExp(
    r'^(?:(?:grand|sub|net|page)?\s*total(?:s|\s+(?:qty|quantity|items?|'
    r'amount|value|stock|pcs))?|कुल|कुल योग|योग|page\s*\d+(?:\s*of\s*\d+)?|'
    r'continued?)\s*[:=\-]*\s*[\d,.₹]*$',
    caseSensitive: false,
  );

  /// A row that adds up the others.
  bool _isFoot(SheetRow row) {
    final first = row.filled.where((c) => !c.shared).firstOrNull;
    if (first == null) return true;
    if (_foot.hasMatch(first.text)) return true;
    final name = _at[ListField.name];
    return name != null && _foot.hasMatch(row[name]?.text ?? '');
  }
}

class _Rows {
  _Rows(this.of);

  final _Reader of;
  final List<ListGoods> goods = [];
  final List<ListPerson> people = [];
  final List<LeftRow> left = [];
  final List<String> shelves = [];

  /// Lines over people that are nobody themselves.
  final List<String> over = [];

  int? _of(ListField field) => of._at[field];

  void read() {
    for (final part in of.parts) {
      _part(part);
    }
  }

  void _part(_Look part) {
    final rows = part.body.toList();
    final own = [
      for (final row in rows) row.filled.where((c) => !c.shared).length,
    ];
    final usual = own.isEmpty ? 0 : (own.toList()..sort())[own.length ~/ 2];
    final alone = [
      for (final (i, row) in rows.indexed)
        own[i] == 1 && usual >= 3 && _canBeShelf(row),
    ];
    // Many lines with nothing but a name are goods without a price.
    final shelfLines = alone.where((a) => a).length <= rows.length * 0.4;
    final name = _of(ListField.name);
    final about = _aboutPeople(part);
    var shelf = '';
    if (of.parts.length > 1 &&
        _of(ListField.category) == null &&
        !RegExp(
          r'^(?:sheet|table|page)?\s*\d*$',
          caseSensitive: false,
        ).hasMatch(part.table.name)) {
      shelf = part.table.name;
    }
    for (final (i, row) in rows.indexed) {
      if (_isHeadingAgain(row, part) || of._isFoot(row)) continue;
      final text = wordsIn(row[name ?? -1]);
      if (alone[i] && shelfLines) {
        final line = wordsIn(row.filled.first);
        // Nothing under it: a word of thanks, or "prices may change".
        final last = !rows.skip(i + 1).any((r) => !of._isFoot(r));
        if (last) {
          left.add((row: row.number, text: line, why: LeftWhy.note));
          continue;
        }
        if (_of(ListField.category) == null) {
          shelf = line.replaceFirst(RegExp(r'[\s:\-=]+$'), '');
          if (!shelves.contains(shelf)) shelves.add(shelf);
          continue;
        }
        if (text.isEmpty) continue;
      }
      // Left in from our empty file.
      if (text.startsWith('Example: ') || text == 'Example Product') continue;
      if (text.isEmpty || !_hasLetterOrFigure(text)) {
        left.add((
          row: row.number,
          text: row.filled.map((c) => c.text).join('  '),
          why: LeftWhy.noName,
        ));
        continue;
      }
      if (of._people) {
        final person = _person(row, text, about);
        if (person.balance == 0 &&
            person.phone.isEmpty &&
            isOverKhata(text, shopNames: of.shopNames)) {
          over.add(text);
          continue;
        }
        people.add(person);
      } else {
        goods.add(_goods(row, text, shelf, part.table.name));
      }
    }
  }

  static bool _hasLetterOrFigure(String text) =>
      RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(text);

  bool _canBeShelf(SheetRow row) {
    final cell = row.filled.where((c) => !c.shared).firstOrNull;
    if (cell == null || cell.number != null || cell.text.length > 40) {
      return false;
    }
    // "Lux 100 g" is a thing, "BISCUITS" is where things are.
    return !RegExp(r'\d').hasMatch(cell.text);
  }

  /// Each printed page has the headings again.
  bool _isHeadingAgain(SheetRow row, _Look part) {
    final heading = part.heading;
    if (heading == null) return false;
    var same = 0;
    for (final (c, cell) in row.cells.indexed) {
      if (cell == null) continue;
      if (plainHeading(cell.text) != plainHeading(heading[c]?.text ?? '')) {
        return false;
      }
      same++;
    }
    return same >= 2;
  }

  // ------------------------------------------------------------------- goods

  ListGoods _goods(SheetRow row, String name, String shelf, String sheet) {
    SheetCell? cell(ListField field) => row[_of(field) ?? -1];
    final strange = <ListField, String>{};
    T? read<T>(ListField field, T? Function(SheetCell? cell) how) {
      final c = cell(field);
      final value = how(c);
      if (value == null && c != null && !saysNothing(c)) {
        strange[field] = c.text;
      }
      return value;
    }

    final count = read(ListField.stock, countIn);
    final code = codeIn(cell(ListField.barcode));
    final size = sizeIn(cell(ListField.size));
    final low = read(ListField.low, countIn)?.count;
    final unit = wordsIn(cell(ListField.unit));
    final category = wordsIn(cell(ListField.category));
    final where = _places(row, cell);
    return ListGoods(
      source: row,
      sheet: sheet,
      row: row.number,
      name: name,
      category: _quiet(category.isEmpty ? shelf : category),
      company: _word(cell(ListField.company)),
      size: size.size,
      sizeGuessed: size.guessed,
      barcode: code.code,
      barcodeCut: code.cut,
      hsn: hsnIn(cell(ListField.hsn)),
      gst: _gst(row, strange),
      gstInside: _insideSaid(wordsIn(cell(ListField.gstInside))),
      mrp: read(ListField.mrp, moneyIn),
      sell: read(ListField.sell, moneyIn),
      cost: read(ListField.cost, moneyIn),
      stock: where.stock ?? count?.count,
      loose: count?.loose ?? 0,
      unit: count != null && count.unit.isNotEmpty
          ? count.unit
          : unit.isNotEmpty
          ? unit
          : _perIn(cell(ListField.sell) ?? cell(ListField.cost)),
      places: where.places,
      place: where.place,
      stockBefore: countIn(cell(ListField.stockBefore))?.count,
      newStock: {
        for (final MapEntry(key: column, value: place)
            in of._newStockAt.entries)
          if (row[column] case final cell? when cell.text.trim().isNotEmpty)
            place: ?countIn(cell)?.count,
      },
      packUnit: _word(cell(ListField.packUnit)),
      inPack: (countIn(cell(ListField.inPack))?.count ?? 0).toInt(),
      low: low == null || low < 0 ? null : low.round(),
      supplier: _word(cell(ListField.supplier)),
      note: saysNothing(cell(ListField.note))
          ? ''
          : noteIn(cell(ListField.note)),
      id: wordsIn(cell(ListField.id)),
      strange: strange,
    );
  }

  /// "BISCUITS" is "Biscuits" on a shelf. Short ones may be letters that stand for
  /// something: "PVC".
  static String _quiet(String shelf) =>
      shelf != shelf.toUpperCase() || shelf == shelf.toLowerCase()
      ? shelf
      : shelf
            .split(' ')
            .map(
              (w) =>
                  w.length < 4 ? w : '${w[0]}${w.substring(1).toLowerCase()}',
            )
            .join(' ');

  static String _word(SheetCell? cell) =>
      saysNothing(cell) ? '' : wordsIn(cell);

  /// "kg" in "45/kg".
  static String _perIn(SheetCell? cell) {
    final said = RegExp(
      r'(?:/|\bper\s+)\s*([\p{L}\p{M}]+)',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(cell?.text ?? '')?[1];
    return said == null ? '' : countUnitOf(said)?.name ?? '';
  }

  double? _gst(SheetRow row, Map<ListField, String> strange) {
    final whole = row[_of(ListField.gst) ?? -1];
    if (whole != null) {
      final said = gstIn(whole);
      if (said.strange) strange[ListField.gst] = whole.text;
      return said.rate;
    }
    // CGST and SGST in columns of their own are each half.
    final halves = [
      for (final field in const [ListField.cgst, ListField.sgst])
        ?row[_of(field) ?? -1],
    ];
    if (halves.isEmpty) return null;
    final said = gstIn(halves.first, half: true);
    if (said.strange) strange[ListField.gst] = halves.first.text;
    return said.rate;
  }

  static final RegExp _placed = RegExp(r'\s*(.+?)\s*:\s*(-?\d+)\s*(?:[,;]|$)');

  ({Map<String, double> places, String place, double? stock}) _places(
    SheetRow row,
    SheetCell? Function(ListField) cell,
  ) {
    if (of._placeAt.isNotEmpty) {
      return (
        places: {
          for (final MapEntry(key: column, value: name) in of._placeAt.entries)
            name: ?countIn(row[column])?.count,
        },
        place: '',
        stock: null,
      );
    }
    final written = wordsIn(cell(ListField.places) ?? cell(ListField.place));
    if (_of(ListField.places) == null || !written.contains(':')) {
      // "Shop" alone, or "Shop, Godown" from a file of ours without counts.
      return (
        places: const {},
        place: saysNothing(cell(ListField.places) ?? cell(ListField.place))
            ? ''
            : _of(ListField.places) == null
            ? written
            : written.split(RegExp('[,;]')).first.trim(),
        stock: null,
      );
    }
    final places = <String, double>{};
    for (final m in _placed.allMatches(written)) {
      places[m[1]!] = (places[m[1]!] ?? 0) + double.parse(m[2]!);
    }
    return (places: places, place: '', stock: null);
  }

  // ------------------------------------------------------------------ people

  /// "Sundry Creditors" over a list from Tally is about everybody in it.
  bool? _aboutPeople(_Look part) {
    final title = [
      for (final row in part.above) ...row.filled.map((c) => c.text),
      part.table.name,
      part.heading?[_of(ListField.name) ?? -1]?.text ?? '',
    ].join(' ');
    return _supplierSaid(title);
  }

  /// "Inclusive", "Without Tax", "Yes"
  static bool? _insideSaid(String text) {
    final plain = text.toLowerCase();
    if (RegExp(r'^(?:excl|without|no\b|n\b|false)').hasMatch(plain))
      return false;
    return RegExp(r'^(?:incl|with|yes|y\b|true)').hasMatch(plain) ? true : null;
  }

  static bool? _supplierSaid(String text) {
    final plain = text.toLowerCase();
    if (RegExp('creditor|supplier|vendor|distributor').hasMatch(plain)) {
      return true;
    }
    return RegExp('debtor|customer|ग्राहक').hasMatch(plain) ? false : null;
  }

  ListPerson _person(SheetRow row, String name, bool? about) {
    SheetCell? cell(ListField field) => row[_of(field) ?? -1];
    final toGet = balanceIn(cell(ListField.toGet));
    final toGive = balanceIn(cell(ListField.toGive));
    var balance = balanceIn(cell(ListField.balance));
    if ((toGet?.amount ?? 0) > 0) {
      balance = BalanceCell(
        toGet!.amount,
        theyOwe: toGet.theyOwe ?? !toGet.minus,
      );
    } else if ((toGive?.amount ?? 0) > 0) {
      balance = BalanceCell(toGive!.amount, theyOwe: toGive.minus);
    }
    final supplier =
        _supplierSaid(wordsIn(cell(ListField.personKind))) ?? about;
    return ListPerson(
      source: row,
      row: row.number,
      name: name,
      phone: phoneIn(cell(ListField.phone)),
      email: _word(cell(ListField.email)),
      gstin: _word(cell(ListField.gstin)).toUpperCase().replaceAll(' ', ''),
      address: _word(cell(ListField.address)),
      balance: balance?.amount ?? 0,
      theyOwe: (balance?.amount ?? 0) == 0 ? null : balance!.theyOwe,
      stillOpen: (balance?.amount ?? 0) > 0 && balance!.open,
      minus: balance?.minus ?? false,
      supplier: supplier,
      id: of._ours ? _word(cell(ListField.id)) : '',
      note: of._ours ? _word(cell(ListField.note)) : '',
    );
  }
}
