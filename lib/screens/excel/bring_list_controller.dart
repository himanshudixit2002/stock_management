import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/brought_list.dart';
import '../../services/lists/list_cells.dart' show gstRatesOld;
import '../../services/lists/list_plan.dart';
import '../../services/lists/list_reader.dart';
import '../../services/lists/list_saver.dart';
import '../../services/lists/list_words.dart';
import '../../services/lists/people_plan.dart';
import '../../services/lists/rate_list.dart';
import '../../services/lists/sheet_file.dart';
import '../../services/lists/typed_list.dart';
import '../../services/lists/typed_people.dart';
import '../../utils/error_helpers.dart';
import '../../utils/product_look.dart';

/// Where the person is.
enum BringStep {
  /// Choose a file, or paste.
  start,
  paste,

  /// One question about the list. See [BringListController.ask].
  asking,

  /// "Is this right?", with one real product of theirs.
  right,

  /// Their shop with this list in it.
  shop,

  /// What somebody should look at before it goes in.
  checks,

  /// The people of a list, as they will be in the shop.
  people,

  /// What got dearer in the list of a supplier.
  rates,

  /// What of it is nearly called like something of the shop.
  guesses,

  /// What of it the shop does not sell.
  others,
}

/// What the list does not say itself.
enum BringAsk {
  /// Goods or people.
  kind,

  /// "Rate": what the shop takes, or what it pays?
  owner,

  /// Which number is what. [BringListController.askField] says which.
  column,

  /// Two numbers were typed and nothing else: "parle g 10 24".
  bare,

  /// The list has the GST in its selling prices and the shop has not, or the other
  /// way round: what does the customer pay?
  sellGst,

  /// The counts: came in now, or all there is?
  stock,

  /// Customers or suppliers.
  who,

  /// Who owes whom, where the amounts do not say it.
  side,

  /// Which supplier sent it.
  supplier,

  /// Whether GST is in the prices of the list.
  gst,

  /// Whether GST is in what the shop writes down as its buying prices.
  ownGst,
}

/// Somebody the shop buys from. [isNew]: they are not in it yet.
typedef RateSender = ({String id, String name, bool isNew});

/// How the shop does GST.
typedef ShopGst = ({bool onBills, double usualRate, bool? inCosts});

/// A list on its way from a file to the shop.
///
/// It asks only what the list leaves open, one thing at a time, and every
/// question shows a product of theirs. Nothing is saved here.
class BringListController extends ChangeNotifier {
  BringListController({
    required this.companyId,
    required this.loadShop,
    required this.loadPeople,
    required this.sameLists,
    required this.earlier,
    required this.loadMemory,
    required this.gst,
    this.loadNames,
    this.shopNames = const [],
  });

  final String companyId;

  /// What somebody has said about names in the lists before.
  final Future<Map<String, String>> Function()? loadNames;

  /// What the shop is called, here and on its bills: over many a khata stands its
  /// name, and that is nobody.
  final List<String> shopNames;

  /// The shop as it is now. Throws when it cannot be loaded: against half a shop
  /// goods it has would come in as new ones.
  final Future<ListShop> Function() loadShop;

  /// Everybody the shop knows, customers and suppliers.
  final Future<List<KnownPerson>> Function() loadPeople;

  /// The times a list with this mark was brought before.
  final Future<List<BroughtList>> Function(String mark) sameLists;

  /// The latest lists, to know the file of a supplier by its headings.
  final List<BroughtList> Function() earlier;

  /// What the earlier lists of a supplier have taught.
  final Future<RateMemory> Function(String supplierId) loadMemory;
  final ShopGst Function() gst;

  BringStep _step = BringStep.start;
  BringStep get step => _step;

  String _title = '';

  /// "Stock Dec.xlsx", or "Pasted list".
  String get title => _title;

  bool _busy = false;
  bool get isBusy => _busy;

  /// Why the last thing did not work, or empty.
  String _error = '';
  String get error => _error;

  // What came in.
  List<SheetTable> _sheets = const [];
  TypedList? _typed;
  String pasted = '';

  // What was answered.
  final Map<ListField, int?> _chosen = {};
  bool? _fromSupplier;
  RateSender? _sender;
  ListKind? _kind;
  BareNumbers? _bare;
  StockWay? _way;
  String? _sheet;

  Map<String, ListField> _learned = const {};
  ListShop? _shop;
  ReadList? _list;
  ListPlan? _plan;
  List<KnownPerson>? _known;
  PeoplePlan? _people;
  PeoplePlan? get people => _people;
  RatePlan? _rates;
  RatePlan? get rates => _rates;

  /// Whose rate list this is.
  RateSender? get sender => _fromSupplier ?? false ? _sender : null;

  /// Whether the answer "My supplier's" is there. Their prices are what the shop
  /// pays, and that is not for everybody.
  bool get mayBringRates => _shop?.seesCosts ?? false;
  int _example = 0;
  List<int> _examples = const [];

  /// The same list, when it was brought before.
  /// Whether these rows were brought before, as goods or as people.
  List<BroughtList> _same = const [];
  BroughtList? get before {
    final people = _list?.kind == ListKind.people;
    return _same
        .where((l) => (l.about == ListAbout.people) == people)
        .firstOrNull;
  }

  int _times = 0;

  ReadList? get list => _list;
  ListPlan? get plan => _plan;
  ListShop? get shop => _shop;
  bool get isFromSupplier => _fromSupplier ?? false;

  /// The product that is shown to be looked at.
  ListGoods? get example => _list == null || _list!.goods.isEmpty
      ? null
      : _list!.goods[_examples.isEmpty
            ? 0
            : _examples[_example % _examples.length]];
  int get exampleNumber => _examples.isEmpty ? 1 : _example + 1;
  int get exampleCount => _examples.length;

  /// The person that is shown to be looked at: one with an open amount, and best
  /// one of which the list does not say which way it goes.
  PersonLine? get person {
    final people = _people;
    if (people == null) return null;
    final open = [
      for (final line in people.lines)
        if (line.amounts.isNotEmpty) line,
    ];
    final some = open.isEmpty ? people.lines : open;
    return _example == 0 || some.isEmpty
        ? people.example
        : some[_example % some.length];
  }

  void showPerson(int by) {
    final many = _people?.lines.length ?? 0;
    if (many < 2) return;
    _example = (_example + by) % many;
    notifyListeners();
  }

  TypedLine? get typedExample => _typed?.example;

  void showExample(int by) {
    if (_examples.isEmpty) return;
    _example = (_example + by) % _examples.length;
    notifyListeners();
  }

  // -------------------------------------------------------------- what comes in

  void openPaste() {
    _error = '';
    _go(BringStep.paste);
  }

  Future<void> openFile(String name, Uint8List bytes) => _take(() async {
    _title = name;
    _typed = null;
    // On a page of its own the reading does not stop the wheel.
    await Future<void>.delayed(const Duration(milliseconds: 30));
    _sheets = openSheets(bytes);
  });

  Future<void> openPasted(String text) => _take(() async {
    pasted = text;
    _title = 'Pasted list';
    if (looksLikeTable(text)) {
      _typed = null;
      _sheets = [openText(text)];
      return;
    }
    _sheets = const [];
    final typed = readTyped(text);
    if (typed.lines.isEmpty) {
      throw const ListFileException(
        'There are no goods in this text. Paste lines like "Parle G 10 rs 24 '
        'pcs".',
      );
    }
    _typed = typed;
  });

  Future<void> _take(Future<void> Function() open) async {
    if (_busy) return;
    _busy = true;
    _error = '';
    _forget();
    notifyListeners();
    try {
      await open();
      if (onlyForReading(_sheets) case final why?) throw ListFileException(why);
      _learned = await _loadLearned();
      _shop = await loadShop();
      _called = await _namesBefore();
      await _whatIsTyped();
      _read();
      if (_list!.isEmpty) throw ListFileException(_whyEmpty());
      _knowSender();
      await _meetPeople();
      await _lookForSame();
      _go(_next());
    } catch (e) {
      _error = friendlyError(
        e,
        fallback:
            'Could not read this file. Save it as .xlsx and choose it again.',
      );
      _step = _typed != null || pasted.isNotEmpty && _sheets.isEmpty
          ? BringStep.paste
          : BringStep.start;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Holds the people of the list against those of the shop.
  Future<void> _meetPeople() async {
    final list = _list!;
    if (list.kind != ListKind.people) {
      _people = null;
      return;
    }
    _known ??= await loadPeople();
    final before = _people;
    _people = PeoplePlan(
      list.people,
      _known!,
      isStillOpen: list.isStillOpen,
      ours: list.ours,
      suppliers: before?.suppliers,
      turned: before?.turned,
    );
  }

  Map<String, String> _called = const {};

  Future<Map<String, String>> _namesBefore() async {
    try {
      return await loadNames?.call().timeout(const Duration(seconds: 8)) ??
          const {};
    } catch (_) {
      // Then it asks once more.
      return const {};
    }
  }

  /// Goods or people, where somebody typed it. "ramesh 450" can be both, and the
  /// customers of the shop may know.
  Future<void> _whatIsTyped() async {
    _typedKind = null;
    if (_typed == null) return;
    final goods = {for (final p in _shop!.products) compactGoodsName(p.name)};
    ListKind? kind(Set<String> people) => typedKind(
      pasted,
      isThing: (name) =>
          goods.contains(compactGoodsName(name)) ||
          ProductLook.named(name).toy != null,
      isPerson: (name) => people.contains(compactGoodsName(name)),
      shopNames: shopNames,
    );
    _typedKind = kind(const {});
    if (_typedKind != null) return;
    try {
      _known ??= await loadPeople();
      _typedKind = kind({for (final p in _known!) compactGoodsName(p.name)});
    } catch (_) {
      // Then it is asked.
    }
  }

  ListKind? _typedKind;

  String _whyEmpty() => _list!.headings
      ? 'There are headings in this file, but nothing below them.'
      : 'No goods and no people found in this file. It needs a column with '
            'names.';

  void _forget() {
    _chosen.clear();
    _fromSupplier = null;
    _ownerAgain = false;
    _sender = null;
    _rates = null;
    _met = null;
    changeIds = null;
    _kind = null;
    _bare = null;
    _way = null;
    _keepsBillPrice = null;
    gstDiffers = null;
    _sheet = null;
    _list = null;
    _plan = null;
    _people = null;
    _known = null;
    _typedKind = null;
    _same = const [];
    _times = 0;
    _example = 0;
    _examples = const [];
  }

  /// Back to the beginning, with nothing left of this list.
  void startOver() {
    _forget();
    _sheets = const [];
    _typed = null;
    pasted = '';
    _title = '';
    _error = '';
    _go(BringStep.start);
  }

  void _read() {
    final typed = _typed;
    _list = typed != null && (_kind ?? _typedKind) == ListKind.people
        ? typedPeople(pasted, shopNames: shopNames)
        : typed != null
        ? typedGoods(
            typed.settled(
              _bare ??
                  (typed.isTwoPrices
                      ? BareNumbers.priceThenMrp
                      : BareNumbers.priceThenCount),
            ),
            fromSupplier: _fromSupplier,
            gstInside: typed.gstInside,
          )
        : readSheets(
            _sheets,
            chosen: _chosen,
            fromSupplier: _fromSupplier,
            kind: _kind,
            sheet: _sheet,
            learned: _learned,
            places: _shop?.places ?? const [],
            shopNames: shopNames,
          );
    _met = null;
    _examples = goodExamples(
      _list!,
      known: isFromSupplier
          ? {
              for (final line in _meet().lines)
                if (!line.isNew) ...line.rows,
            }
          : const {},
    );
    if (_example >= _examples.length) _example = 0;
    _lookAtGst();
    _plan = null;
    _rates = null;
  }

  ListPlan? _met;

  /// The list of a supplier against the shop, before anything is asked.
  ListPlan _meet() => _met ??= planList(_list!, _shop!, way: StockWay.none);

  /// The headings of the file, in one line. Empty when there are none.
  String get layout {
    final list = _list;
    if (list == null || !list.headings || list.typed) return '';
    final all = [
      for (final column in list.columns) plainHeading(column.heading),
    ].join('|');
    return all.length > 300 ? all.substring(0, 300) : all;
  }

  /// Whoever sent such a file before has sent this one, and a file with the name
  /// of a supplier in it is theirs. Then nothing is asked.
  void _knowSender() {
    final list = _list!;
    if (!mayBringRates || list.kind != ListKind.goods || list.ours) return;
    final suppliers = _shop!.suppliers.values;
    final before = [
      if (layout case final layout when layout.isNotEmpty)
        for (final old in earlier())
          if (old.isRates && old.layout == layout) old,
    ];
    final named = supplierIn(_senders(), suppliers);
    final who =
        named ??
        ({for (final old in before) old.supplierId}.length == 1
            ? suppliers
                  .where((s) => s.id == before.first.supplierId)
                  .firstOrNull
            : null);
    if (who != null) _sender = (id: who.id, name: who.name, isNew: false);
    if (before.isEmpty && (named == null || !list.askOwner)) return;
    _fromSupplier = true;
    final byName = ListField.values.asNameMap();
    _learned = {
      ..._learned,
      for (final MapEntry(:key, :value)
          in before.firstOrNull?.columns.entries ??
              const <MapEntry<String, String>>[])
        key: ?byName[value],
    };
    _read();
  }

  /// Where a supplier could be named: the file, a line above the goods, whoever
  /// sent the message.
  Iterable<String> _senders() sync* {
    if (_typed == null && _title != 'Pasted list') yield _title;
    final chat = RegExp(
      r'^\s*\[?\d{1,2}[/.-]\d{1,2}[^\]:]*\d{1,2}:\d{2}[^\]a-z]*(?:[ap]\.?m\.?)?'
      r'\]?\s*(?:-\s*)?([^:\n]{1,40}):',
      multiLine: true,
      caseSensitive: false,
    );
    for (final m in chat.allMatches(pasted).take(5)) {
      yield m[1]!;
    }
    // The first line of a message is often who it is from.
    if (_typed case final typed?) {
      final goods = {for (final line in typed.lines) line.number};
      for (final (i, line) in pasted.split('\n').take(6).indexed) {
        if (!goods.contains(i + 1)) yield line;
      }
    }
    for (final sheet in _sheets.take(1)) {
      final first = _list!.goods.firstOrNull?.row ?? 1;
      for (final row in sheet.rows.take(8)) {
        if (row.number >= first) break;
        for (final cell in row.filled.take(4)) {
          yield cell.text;
        }
      }
    }
  }

  Future<void> _lookForSame() async {
    try {
      final all = await sameLists(mark).timeout(const Duration(seconds: 8));
      _times = all.length;
      _same = all;
    } catch (_) {
      // Then nobody is told that it was here before. The rest works.
    }
  }

  /// The same for the same rows, whatever the file is called.
  String get mark => ListSaver.markOf([
    if (_typed case final typed?)
      for (final line in typed.lines) line.text
    else
      for (final sheet in _sheets)
        for (final row in sheet.rows)
          row.cells.map((c) => c?.text ?? '').join('\t'),
  ]);

  /// The id this list gets when it is put into the shop. A second phone with the
  /// same file comes to the same one, so it cannot go in twice at once.
  String get listId => '${mark}_$_times';

  // --------------------------------------------------------------- what is asked

  /// The question that is open now.
  BringAsk? get ask {
    final list = _list;
    if (list == null) return null;
    final open = _typed == null ? !list.kindSure : _typedKind == null;
    if (open && _kind == null) return BringAsk.kind;
    if (list.kind == ListKind.people) {
      final people = _people;
      if (people == null) return null;
      return people.asksWho
          ? BringAsk.who
          : people.asksSide
          ? BringAsk.side
          : null;
    }
    final bare = _typed?.example != null && _bare == null;
    if (_fromSupplier == null &&
        (_ownerAgain || list.askOwner || bare && _typed!.isTwoPrices)) {
      return BringAsk.owner;
    }
    if (isFromSupplier && _sender == null) return BringAsk.supplier;
    if (bare) return BringAsk.bare;
    if (askField != null) return BringAsk.column;
    if (gstDiffers != null && _keepsBillPrice == null) return BringAsk.sellGst;
    if (_rates?.asksList ?? false) return BringAsk.gst;
    if (_rates?.asksCosts ?? false) return BringAsk.ownGst;
    return null;
  }

  /// The one thing nobody can tell from the list: which number is the price?
  ListField? get askField => const [
    ListField.name,
    ListField.sell,
    ListField.stock,
    ListField.cost,
    ListField.mrp,
  ].where((f) => _list?.unsure.contains(f) ?? false).firstOrNull;

  /// A file of ours, and it is known what a person changed in it: from the copy
  /// of how it was, and people can be held against those of the shop. So there is
  /// nothing to ask about its columns.
  bool get showsChanges {
    final list = _list;
    if (list == null || !list.ours) return false;
    return list.knowsChanges || list.kind == ListKind.people;
  }

  /// Other lists in a file of ours that has them all.
  List<String> get otherLists => [
    if (showsChanges)
      for (final name in _list!.otherSheets)
        if (const {'Products', 'Customers', 'Suppliers'}.contains(name)) name,
  ];

  BringStep _next() {
    if (showsChanges) {
      if (_people case final people?) {
        return people.asksWho ? BringStep.asking : BringStep.people;
      }
      _plan = planList(_list!, _shop!);
      return BringStep.shop;
    }
    if (ask != null) return BringStep.asking;
    return _rates == null ? BringStep.right : BringStep.rates;
  }

  void _go(BringStep step) {
    _step = step;
    notifyListeners();
  }

  /// Reads the list once more, after an answer.
  Future<void> _again() async {
    _read();
    try {
      await _meetPeople();
    } catch (e) {
      startOver();
      _error = friendlyError(e, fallback: 'Could not load your people.');
      return notifyListeners();
    }
    _go(_next());
  }

  Future<void> answerKind(ListKind kind) {
    _kind = kind;
    _chosen.clear();
    return _again();
  }

  void answerWho({required bool suppliers}) {
    _people!.suppliers = suppliers;
    _go(_next());
  }

  /// Who owes whom in all of the list that does not say it itself. [usual]: the
  /// customers owe the shop, or the shop owes its suppliers.
  void answerSide({required bool usual}) {
    _people!.turned = !usual;
    _go(_next());
  }

  void askSideAgain() {
    _people!.turned = null;
    _go(BringStep.asking);
  }

  Future<void> answerOwner({required bool supplier}) {
    _ownerAgain = false;
    _fromSupplier = supplier;
    // What a heading was said to mean in their list is another thing in one's
    // own.
    _chosen.clear();
    return _again();
  }

  /// Whose list it is, asked once more: the app had taken it for the wrong one.
  void askOwnerAgain() {
    _ownerAgain = true;
    _fromSupplier = null;
    _sender = null;
    _chosen.clear();
    _read();
    _go(BringStep.asking);
  }

  bool _ownerAgain = false;

  void answerSender(RateSender sender) {
    _sender = sender;
    _go(_next());
  }

  /// The suppliers whose goods are in this list, the likeliest first.
  List<String> get likelySenders {
    final votes = <String, int>{};
    for (final line in _meet().lines) {
      final product = line.known;
      if (product == null) continue;
      for (final id in {product.preferredVendorId, product.lastVendorId}) {
        if (id.isNotEmpty) votes[id] = (votes[id] ?? 0) + 1;
      }
    }
    return votes.keys.toList()..sort((a, b) => votes[b]! - votes[a]!);
  }

  void answerGst({required bool inside}) {
    _rates!.listHasGst(inside);
    _go(_next());
  }

  void answerOwnGst({required bool inside}) {
    _rates!.costsHaveGst(inside);
    _go(_next());
  }

  /// A thing for which a customer would pay another price than the list says,
  /// because list and shop do not agree if the GST is in a price.
  ListLine? gstDiffers;
  bool? _keepsBillPrice;

  /// Whether the customer pays what the list says, or the price comes over as it
  /// is written.
  void answerSellGst({required bool keeps}) {
    _keepsBillPrice = keeps;
    _go(_next());
  }

  void _lookAtGst() {
    gstDiffers = null;
    final list = _list!;
    if (isFromSupplier || list.ours || list.kind != ListKind.goods) return;
    if (_shop?.gstInPrices == null) return;
    if (list.sellHasGst == null &&
        list.goods.every((g) => g.gstInside == null)) {
      return;
    }
    final all = _meet().lines.where((l) => l.gstDiffers);
    // Better not with one whose rate has ended.
    gstDiffers =
        all.where((l) => !gstRatesOld.contains(l.goods.gst)).firstOrNull ??
        all.firstOrNull;
  }

  void askGstAgain() {
    _rates!.inList = null;
    _go(BringStep.asking);
  }

  Future<void> answerBare(BareNumbers bare) {
    _bare = bare;
    return _again();
  }

  /// [column] holds [field]; null for "none of them".
  Future<void> answerColumn(ListField field, int? column) {
    final next = chooseColumn(_list!, _chosen, field, column);
    _chosen
      ..clear()
      ..addAll(next);
    return _again();
  }

  /// Looks at another sheet of the file.
  Future<void> showSheet(String name) {
    _sheet = name;
    _chosen.clear();
    _kind = null;
    return _again();
  }

  /// "Yes, this is right."
  void confirm() {
    // What a heading means in the list of a supplier is kept with their lists.
    if (isFromSupplier) {
      unawaited(_openRates());
      return;
    }
    _learn();
    if (_people != null) return _go(BringStep.people);
    _plan = planList(
      _list!,
      _shop!,
      way: _way,
      called: _called,
      keepsBillPrice: _keepsBillPrice ?? false,
    );
    if (_asksStock) {
      _go(BringStep.asking);
    } else {
      _go(BringStep.shop);
    }
  }

  /// Holds the prices of a supplier against the goods of the shop.
  Future<void> _openRates() async {
    // Coming back from "Is this right?" what was ticked and typed is still there.
    if (_rates != null) return _go(_next());
    if (_busy) return;
    _busy = true;
    notifyListeners();
    final sender = _sender!;
    final list = _list!;
    var memory = const RateMemory();
    if (!sender.isNew) {
      try {
        memory = await loadMemory(
          sender.id,
        ).timeout(const Duration(seconds: 12));
      } catch (e) {
        // Then it asks what it had asked before.
        debugPrint('BringList: nothing remembered of this supplier: $e');
      }
    }
    _busy = false;
    if (!identical(list, _list)) return notifyListeners();
    final gst = this.gst();
    _rates = planRates(
      list,
      _shop!,
      supplierId: sender.id,
      supplierName: sender.name,
      day: DateTime.now(),
      memory: memory,
      onBills: gst.onBills,
      usualRate: gst.usualRate,
      inCosts: gst.inCosts,
    );
    _go(_next());
  }

  /// The counts can mean two things, and nothing in the list says which.
  bool get _asksStock {
    final plan = _plan;
    if (plan == null || _way != null || plan.example == null) return false;
    // "Closing stock" says it, and so does a list that was here before.
    if (before case final before? when !before.isBack) return true;
    return plan.way == StockWay.cameIn;
  }

  bool get asksStock => _step == BringStep.asking && _plan != null;

  void answerStock(StockWay way) {
    _way = way;
    _plan!.stockIs(way);
    _go(BringStep.shop);
  }

  /// The other way round, from the page with the shop.
  void askStockAgain() {
    _way = null;
    _go(BringStep.asking);
  }

  /// One step back. False when there is none, and the page closes.
  bool back() {
    switch (_step) {
      case BringStep.start:
        return false;
      case BringStep.paste:
        _error = '';
        _go(BringStep.start);
      case BringStep.checks:
        _go(BringStep.shop);
      case BringStep.guesses || BringStep.others:
        _go(BringStep.rates);
      case BringStep.people || BringStep.rates:
        _go(BringStep.right);
      case BringStep.shop || BringStep.people when showsChanges:
        startOver();
      case BringStep.shop when _way != null && _plan?.example != null:
        askStockAgain();
      case BringStep.shop:
        _go(BringStep.right);
      case BringStep.asking when _plan != null:
        _plan = null;
        _go(BringStep.right);
      case BringStep.asking when _rates != null:
        _rates = null;
        _go(BringStep.right);
      case BringStep.asking || BringStep.right:
        _typed == null ? startOver() : _go(BringStep.paste);
    }
    return true;
  }

  void openChecks() => _go(BringStep.checks);
  void openShop() => _go(BringStep.shop);
  void openRates() => _go(BringStep.rates);
  void openGuesses() => _go(BringStep.guesses);
  void openOthers() => _go(BringStep.others);

  /// The two changes in the book a rate list becomes. The same for a second try,
  /// and others once something was put right in between.
  ({String costs, String prices})? changeIds;

  /// Something on the page with the shop was changed.
  void touch() {
    changeIds = null;
    notifyListeners();
  }

  // ----------------------------------------------------------- what it remembers

  String get _learnedKey => 'list_words_$companyId';

  Future<Map<String, ListField>> _loadLearned() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_learnedKey);
      if (raw == null) return const {};
      final byName = ListField.values.asNameMap();
      return {
        for (final MapEntry(:key, :value)
            in (jsonDecode(raw) as Map<String, dynamic>).entries)
          key: ?byName[value],
      };
    } catch (_) {
      return const {};
    }
  }

  /// What a person said about a heading, by the heading.
  Map<String, ListField> get saidOfHeadings => {
    for (final MapEntry(key: field, value: column) in _chosen.entries)
      if (column != null)
        if (plainHeading(_list!.columns[column].heading) case final heading
            when heading.isNotEmpty)
          heading: field,
  };

  /// What a person said about a heading holds for the next list too.
  Future<void> _learn() async {
    final said = saidOfHeadings;
    if (said.isEmpty) return;
    try {
      final all = {..._learned, ...said};
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _learnedKey,
        jsonEncode({for (final e in all.entries) e.key: e.value.name}),
      );
    } catch (_) {
      // Then it asks once more next time.
    }
  }
}
