/// What a list of people does to the shop: who is new, who is there already, and
/// what stood open in the old book.
///
/// A khata that is split in two is asked for once and forgotten once, so the same
/// phone is always the same person, and where only a part of the name is the same
/// it is asked. No widgets and no database.
library;

import '../../models/customer_model.dart';
import '../../models/vendor_model.dart';
import '../../utils/gst_helpers.dart';
import 'list_reader.dart';
import 'list_words.dart' show ListField;
import 'people_write.dart';

/// Somebody the shop knows.
class KnownPerson {
  const KnownPerson({
    required this.id,
    required this.name,
    this.phone = '',
    this.email = '',
    this.gstin = '',
    this.address = '',
    this.note = '',
    required this.supplier,
    this.hidden = false,
    this.open = 0,
    this.old = 0,
  });

  KnownPerson.customer(CustomerModel c, {double open = 0, double old = 0})
    : this(
        id: c.id,
        name: c.name,
        phone: c.phone,
        email: c.email,
        gstin: c.gstin,
        address: c.address,
        note: c.notes,
        supplier: false,
        hidden: !c.isActive,
        open: open,
        old: old,
      );

  KnownPerson.vendor(VendorModel v, {double open = 0, double old = 0})
    : this(
        id: v.id,
        name: v.name,
        phone: v.phone,
        email: v.email,
        gstin: v.gstin,
        address: v.address,
        note: v.notes,
        supplier: true,
        hidden: !v.isActive,
        open: open,
        old: old,
      );

  final String id;
  final String name;
  final String phone;
  final String email;
  final String gstin;
  final String address;
  final String note;
  final bool supplier;
  final bool hidden;

  /// All that is open between them and the shop now, and what of it was written
  /// down as the balance of the old book before. Above nought it is open in the
  /// usual way: a customer owes the shop, the shop owes a supplier.
  final double open;
  final double old;
}

/// One person of the list: one row, or several that mean the same one.
class PersonLine {
  PersonLine._(
    this._plan,
    this.rows, {
    required this.isSupplier,
    this.known,
    this.maybe = const [],
  });

  final PeoplePlan _plan;
  final List<ListPerson> rows;
  final bool isSupplier;

  /// The one in the shop: with this phone, or with this name and no other phone.
  KnownPerson? known;

  /// Whoever it could be as well: with a part of this name.
  List<KnownPerson> maybe;

  bool leftOut = false;
  bool _onlyLast = false;
  bool _twiceSeen = false;
  String? _name;
  String? _phone;
  double? _typed;

  String _word(String Function(ListPerson) of) =>
      rows.reversed.map(of).where((w) => w.isNotEmpty).firstOrNull ?? '';

  String get name => _name ?? _word((r) => r.name);
  String get phone => _phone ?? _word((r) => r.phone);
  String get email => _word((r) => r.email);
  String get address => _word((r) => r.address);
  String get _gstin => _word((r) => r.gstin);
  String get gstin => GstHelpers.isValidGstin(_gstin) ? _gstin : '';

  /// A number too short or too long is no phone. It is kept in the note.
  bool get phoneWorks => phone.length >= 7 && phone.length <= 15;

  /// What was written and cannot be used, for the note about them.
  List<String> get odd => [
    if (!phoneWorks && phone.isNotEmpty) 'Phone: $phone',
    if (gstin.isEmpty && _gstin.isNotEmpty) 'GSTIN: $_gstin',
  ];

  // ------------------------------------------------------------- the old book

  /// The amounts of its rows as the khata keeps them: above nought it is open in
  /// the usual way.
  List<double> get amounts => _isOwn
      ? const []
      : [
          for (final row in rows)
            if (row.balance > 0) _usual(row) ? row.balance : -row.balance,
        ];

  /// Somebody of the shop, in a file of ours. What is open there is worked out
  /// from bills and the khata, and must not come on top of them once more.
  bool get _isOwn => _plan.ours && known != null;

  /// Another amount was typed over it, and that is not how a khata changes.
  bool get sumTyped => _isOwn && rows.any((r) => r.sumTyped);

  bool _usual(ListPerson row) => switch (row.theyOwe) {
    final theyOwe? => theyOwe != isSupplier,
    null when row.stillOpen => !row.minus,
    null => row.minus == (_plan.turned ?? false),
  };

  /// What the old book says. Several rows are added up: many programs write a
  /// line for each time somebody took goods. The very same one twice counts once.
  double get old {
    if (_typed case final typed?) return typed;
    final all = amounts;
    if (all.isEmpty) return 0;
    if (_onlyLast || !_twiceSeen && all.toSet().length == 1) return all.last;
    return (all.fold(0.0, (a, b) => a + b) * 100).round() / 100;
  }

  /// All of it added up, whatever was answered.
  double get together =>
      (amounts.fold(0.0, (a, b) => a + b) * 100).round() / 100;

  /// More than one amount in the list, and nobody has looked at it.
  bool get isTwice => amounts.length > 1 && !_twiceSeen && _typed == null;

  /// Whether they owe the shop. Null when nothing is open.
  bool? get theyOwe => old == 0 ? null : (old > 0) != isSupplier;

  /// What is open between them and the shop once the list is in: with the bills
  /// that are here already.
  double get openAfter =>
      known == null ? old : known!.open + (old == 0 ? 0 : old - known!.old);

  /// The old balance is in the shop already, from this list or another.
  bool get isThere =>
      known != null && old != 0 && (known!.old - old).abs() < .005;

  /// Something about them is new.
  bool get changes => write(withOld: true) != null;

  /// Not brought before somebody said who it is.
  bool get waits => maybe.isNotEmpty;
  bool get goesIn => !leftOut && !waits;

  // ----------------------------------------------------------------- answers

  void isSameAs(KnownPerson? person) {
    known = person;
    maybe = const [];
    _plan._merge();
  }

  void takeTogether() => _twiceSeen = true;

  void takeLast() {
    _onlyLast = true;
    _twiceSeen = true;
  }

  /// Somebody else than most of the list: a khata has the wholesaler in it as well
  /// as the customers. Who owes whom stays as it is.
  void isOnSide({required bool supplier}) {
    if (supplier == isSupplier) return;
    final at = _plan.lines.indexOf(this);
    final other = _plan._lineOf(rows, supplier)
      ..leftOut = leftOut
      .._onlyLast = _onlyLast
      .._twiceSeen = _twiceSeen
      .._name = _name
      .._phone = _phone
      .._typed = _typed == null ? null : -_typed!;
    if (at >= 0) _plan.lines[at] = other;
    _plan._merge();
  }

  /// Put right by hand. [open] as [old] has it.
  void isSo({String? name, String? phone, double? open}) {
    if (name != null && name.trim().isNotEmpty) _name = name.trim();
    if (phone != null) _phone = phone.trim();
    if (open != null) _typed = open;
  }

  // ------------------------------------------------------------ what is saved

  /// In a file of ours: what somebody has changed, as before and after.
  List<({ListField field, String before, String after})> get changed {
    final before = known;
    if (!_isOwn || before == null) return const [];
    final cells = rows.last.changed;
    return [
      for (final (field, was, now) in [
        (ListField.name, before.name, name),
        (ListField.phone, before.phone, phoneWorks ? phone : ''),
        (ListField.email, before.email, email),
        (ListField.address, before.address, address),
        (ListField.gstin, before.gstin, gstin),
        (ListField.note, before.note, _word((r) => r.note)),
      ])
        if (now.isNotEmpty && now != was && (cells?.contains(field) ?? true))
          (field: field, before: was, after: now),
    ];
  }

  static const _keys = {
    ListField.name: 'name',
    ListField.phone: 'phone',
    ListField.email: 'email',
    ListField.address: 'address',
    ListField.gstin: 'gstin',
    ListField.note: 'notes',
  };

  /// Null when nothing about them is new.
  PersonWrite? write({required bool withOld, bool mayFill = true}) {
    final balance = !withOld || old == 0 || isThere ? null : old;
    final before = known;
    if (before == null) {
      return PersonWrite(
        name: name,
        phone: phoneWorks ? phone : '',
        supplier: isSupplier,
        make: _fresh(),
        old: balance,
      );
    }
    final write = PersonWrite(
      id: before.id,
      name: before.name,
      phone: before.phone.isNotEmpty
          ? before.phone
          : phoneWorks
          ? phone
          : '',
      supplier: isSupplier,
      set: {
        if (mayFill)
          for (final c in changed) _keys[c.field]!: c.after,
      },
      fill: {
        if (mayFill && !_isOwn) ...{
          if (before.phone.isEmpty && phoneWorks) 'phone': phone,
          if (before.email.isEmpty && email.isNotEmpty) 'email': email,
          if (before.address.isEmpty && address.isNotEmpty) 'address': address,
          if (before.gstin.isEmpty && gstin.isNotEmpty) 'gstin': gstin,
          if (before.hidden) 'isActive': true,
        },
      },
      old: balance,
    );
    return write.isEmpty ? null : write;
  }

  Map<String, Object?> _fresh() {
    final day = DateTime.fromMillisecondsSinceEpoch(0);
    final state = GstHelpers.stateCodes[GstHelpers.stateCodeOf(gstin)] ?? '';
    final (number, note) = (phoneWorks ? phone : '', odd.join('\n'));
    final all = isSupplier
        ? VendorModel(
            id: '',
            name: name,
            phone: number,
            email: email,
            address: address,
            gstin: gstin,
            state: state,
            notes: note,
            createdAt: day,
            updatedAt: day,
          ).toMap()
        : CustomerModel(
            id: '',
            name: name,
            phone: number,
            email: email,
            address: address,
            gstin: gstin,
            state: state,
            notes: note,
            createdAt: day,
            updatedAt: day,
          ).toMap();
    return all..removeWhere(
      (key, _) => const {
        'createdAt',
        'updatedAt',
        'createdBy',
        'createdByName',
      }.contains(key),
    );
  }
}

/// People of a list against the people of the shop.
class PeoplePlan {
  PeoplePlan(
    Iterable<ListPerson> people,
    Iterable<KnownPerson> known, {
    bool isStillOpen = false,
    this.ours = false,
    bool? suppliers,
    bool? turned,
  }) : _people = people.toList(),
       _suppliers = suppliers,
       turned = turned ?? (isStillOpen ? false : null) {
    for (final k in known) {
      _byId[k.id] = k;
      final phone = _digits(k.phone);
      if (phone.isNotEmpty) (_byPhone[(k.supplier, phone)] ??= []).add(k);
      (_byName[(k.supplier, _plain(k.name))] ??= []).add(k);
      for (final word in _wordsOf(k.name)) {
        (_byWord[(k.supplier, word)] ??= []).add(k);
      }
    }
    _build();
  }

  final List<ListPerson> _people;
  final List<PersonLine> lines = [];

  /// The list came out of this app, with an id for everybody.
  final bool ours;

  /// The people of the shop, by what they are found with.
  final Map<String, KnownPerson> _byId = {};
  final Map<(bool, String), List<KnownPerson>> _byPhone = {};
  final Map<(bool, String), List<KnownPerson>> _byName = {};
  final Map<(bool, String), List<KnownPerson>> _byWord = {};

  /// Said by a person, where the list does not: they are suppliers.
  bool? get suppliers => _suppliers;
  bool? _suppliers;
  set suppliers(bool? value) {
    _suppliers = value;
    _build();
  }

  /// Said by a person, where amounts have no word of their own. False: customers
  /// owe the shop, and the shop owes its suppliers. True: the other way round.
  bool? turned;

  bool get asksWho =>
      _suppliers == null &&
      _people.any((p) => p.supplier == null && !_byId.containsKey(p.id));

  /// Some amounts do not say who owes whom.
  bool get isUnsigned => _people.any(_isUnsigned);
  static bool _isUnsigned(ListPerson p) =>
      p.balance > 0 && p.theyOwe == null && !p.stillOpen;
  bool get asksSide => turned == null && isUnsigned;

  bool _isThere(ListPerson p, bool supplier) =>
      _byPhone.containsKey((supplier, _digits(p.phone))) ||
      _byName.containsKey((supplier, _plain(p.name)));

  /// Customers and suppliers are in it.
  bool get isMixed => lines.map((l) => l.isSupplier).toSet().length > 1;

  /// Somebody to ask with: one with an amount and no word about it.
  PersonLine? get example =>
      lines.where((l) => l.rows.any(_isUnsigned)).firstOrNull ??
      lines.where((l) => l.amounts.isNotEmpty).firstOrNull ??
      lines.firstOrNull;

  Iterable<PersonLine> get goingIn => lines.where((l) => l.goesIn);
  List<PersonLine> get asking => [
    for (final l in lines)
      if (l.waits && !l.leftOut) l,
  ];
  List<PersonLine> get twice => [
    for (final l in lines)
      if (l.isTwice && l.goesIn) l,
  ];

  /// Of whom something was written that cannot be used.
  List<PersonLine> get odd => [
    for (final l in goingIn)
      if (l.odd.isNotEmpty) l,
  ];

  /// What will be open: to get, and to give.
  ({double toGet, double toGive}) get sums {
    var (toGet, toGive) = (0.0, 0.0);
    for (final line in goingIn) {
      if (line.old == 0) continue;
      line.theyOwe! ? toGet += line.old.abs() : toGive += line.old.abs();
    }
    return (toGet: toGet, toGive: toGive);
  }

  /// What is saved. [mayWriteOld], [mayFill]: whether whoever brings it may write
  /// an old balance for that side, and change people the shop has.
  List<PersonWrite> writes({
    bool Function({required bool supplier})? mayWriteOld,
    bool Function({required bool supplier})? mayFill,
  }) => [
    for (final line in goingIn)
      ?line.write(
        withOld: mayWriteOld?.call(supplier: line.isSupplier) ?? true,
        mayFill: mayFill?.call(supplier: line.isSupplier) ?? true,
      ),
  ];

  // --------------------------------------------------------------- who is who

  static String _digits(String phone) {
    final digits = phone.replaceAll(RegExp('[^0-9]'), '');
    if (digits.length < 7) return '';
    return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  }

  static final RegExp _signs = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);
  static String _plain(String name) =>
      name.toLowerCase().replaceAll(_signs, '');

  /// The words of a name, without what everybody is called.
  static Set<String> _wordsOf(String name) => {
    for (final word in name.toLowerCase().split(_signs))
      if (word.length > 1 && !_polite.contains(word)) word,
  };
  static const _polite = {
    'ji', 'bhai', 'bhaiya', 'didi', 'mr', 'mrs', 'ms', 'shri', 'smt', 'sri', //
    'the', 'and', 'जी', 'भाई', 'दीदी', 'श्री',
  };

  void _build() {
    // Rows with one phone are one person, whatever they are called.
    final groups = <List<ListPerson>>[];
    final byPhone = <(bool, String), List<ListPerson>>{};
    final byName = <(bool, String), List<List<ListPerson>>>{};
    bool side(ListPerson p) {
      if (_byId[p.id]?.supplier ?? p.supplier case final said?) return said;
      final most = _suppliers ?? false;
      // "Metro 3200 dena" in a khata of customers: owed to them, and known as a
      // supplier only.
      final isOther =
          p.theyOwe == most && _isThere(p, !most) && !_isThere(p, most);
      return isOther ? !most : most;
    }

    void begin(ListPerson p) {
      final group = [p];
      groups.add(group);
      final phone = _digits(p.phone);
      if (phone.isNotEmpty) byPhone[(side(p), phone)] = group;
      (byName[(side(p), _plain(p.name))] ??= []).add(group);
    }

    for (final p in _people) {
      // Who has an id is nobody else, whatever phone stands there by now.
      if (_byId.containsKey(p.id)) {
        groups.add([p]);
        continue;
      }
      final phone = _digits(p.phone);
      if (phone.isEmpty) continue;
      final same = byPhone[(side(p), phone)];
      same == null ? begin(p) : same.add(p);
    }
    for (final p in _people) {
      if (_byId.containsKey(p.id) || _digits(p.phone).isNotEmpty) continue;
      final same = byName[(side(p), _plain(p.name))];
      // Of two Rameshes with two phones nobody knows which one this is.
      same?.length == 1 ? same!.single.add(p) : begin(p);
    }
    final place = {for (final (i, p) in _people.indexed) p: i};
    for (final group in groups) {
      group.sort((a, b) => place[a]! - place[b]!);
    }
    groups.sort((a, b) => place[a.first]! - place[b.first]!);
    lines
      ..clear()
      ..addAll([for (final group in groups) _lineOf(group, side(group.first))]);
    _merge();
  }

  PersonLine _lineOf(List<ListPerson> rows, bool supplier) {
    if (_byId[rows.first.id] case final known?) {
      return PersonLine._(this, rows, isSupplier: supplier, known: known);
    }
    final phone = rows
        .map((r) => _digits(r.phone))
        .where((d) => d.isNotEmpty)
        .firstOrNull;
    final names = {for (final r in rows) _plain(r.name)};
    final same = [...?_byPhone[(supplier, phone ?? '')]]
      ..sort((a, b) => _worth(b, names) - _worth(a, names));
    if (same.isNotEmpty) {
      return PersonLine._(this, rows, isSupplier: supplier, known: same[0]);
    }
    // Two Rameshes with two phones are two people.
    bool mayBe(KnownPerson k) => phone == null || _digits(k.phone).isEmpty;
    final named = [
      for (final name in names)
        for (final k in _byName[(supplier, name)] ?? const <KnownPerson>[])
          if (mayBe(k)) k,
    ];
    if (named.length == 1) {
      return PersonLine._(this, rows, isSupplier: supplier, known: named[0]);
    }
    final maybe = named.isNotEmpty
        ? named.take(4).toList()
        : _alike(rows.last.name, supplier, mayBe).take(3).toList();
    final line = PersonLine._(this, rows, isSupplier: supplier, maybe: maybe);
    // This very balance stands in the khata of one of them: the list was here
    // before, and somebody has said who it is.
    final sum = line.together.abs();
    final again = [
      for (final k in maybe)
        if (sum > 0 && (k.old.abs() - sum).abs() < .005) k,
    ];
    if (again.length == 1) {
      line
        ..known = again.single
        ..maybe = const [];
    }
    return line;
  }

  /// People of the shop with all words of [name], or whose own words are all in
  /// it: "Ramesh" and "Ramesh Kumar".
  Set<KnownPerson> _alike(
    String name,
    bool supplier,
    bool Function(KnownPerson) mayBe,
  ) {
    final words = _wordsOf(name);
    // The rarest word finds them soonest. One that half the shop has, "Stores",
    // finds nobody.
    final lists = [for (final word in words) ?_byWord[(supplier, word)]]
      ..sort((a, b) => a.length - b.length);
    return {
      for (final list in lists.take(2))
        if (list.length <= 80)
          for (final k in list)
            if (mayBe(k))
              if (_wordsOf(k.name) case final theirs
                  when words.containsAll(theirs) || theirs.containsAll(words))
                k,
    };
  }

  static int _worth(KnownPerson k, Set<String> names) =>
      (names.contains(_plain(k.name)) ? 2 : 0) + (k.hidden ? 0 : 1);

  /// Two rows that turned out to be the same one of the shop are one: written
  /// twice, the second balance would take the place of the first.
  void _merge() {
    final seen = <String, int>{};
    for (var i = 0; i < lines.length; i++) {
      final known = lines[i].known;
      if (known == null) continue;
      final id = '${known.supplier}:${known.id}';
      final at = seen[id];
      if (at == null) {
        seen[id] = i;
        continue;
      }
      final (first, second) = (lines[at], lines.removeAt(i--));
      lines[at] = PersonLine._(
        this,
        [...first.rows, ...second.rows],
        isSupplier: first.isSupplier,
        known: known,
      )..leftOut = first.leftOut && second.leftOut;
    }
  }
}
