import 'dart:async';

import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/foundation.dart';

import '../config/permissions.dart';
import '../models/brought_list.dart';
import '../models/user_model.dart';
import '../services/database_service.dart';
import '../services/lists/list_saver.dart';
import '../services/lists/list_write.dart';
import '../services/lists/people_saver.dart';
import '../services/lists/people_write.dart';
import '../services/lists/rate_saver.dart';
import '../utils/error_helpers.dart';
import '../utils/product_look.dart';
import 'product_provider.dart';
import 'settings_provider.dart';

/// The price tag of a thing that gets another price.
typedef NewTag = ({ProductLook look, String before, String after});

/// A list on its way into the shop, or out of it again.
class ListRun {
  const ListRun({
    required this.title,
    required this.all,
    required this.began,
    this.list,
    this.done = 0,
    this.isBack = false,
    this.about = ListAbout.goods,
    this.toys = const [],
    this.tags = const [],
    this.error = '',
    this.outcome,
    this.rates,
    this.took = Duration.zero,
  });

  final String title;

  /// Null until it is written down.
  final BroughtList? list;

  /// Things that are in, of [all].
  final int done;
  final int all;
  final DateTime began;

  /// It is being taken out.
  final bool isBack;

  final ListAbout about;
  bool get isPeople => about == ListAbout.people;
  bool get isRates => about == ListAbout.rates;

  /// Pictures of what is in it, for the crate.
  final List<String> toys;

  /// Some of the price tags that change with the list of a supplier.
  final List<NewTag> tags;

  /// Why it stopped, or empty.
  final String error;

  /// Set when it is over.
  final ListOutcome? outcome;

  /// The prices of a supplier that went in, also while things they sell and the
  /// shop did not have follow.
  final RateOutcome? rates;
  final Duration took;

  bool get isOver => outcome != null;
  bool get isRunning => !isOver && error.isEmpty;

  ListRun _with({
    BroughtList? list,
    int? done,
    String? error,
    ListOutcome? outcome,
    RateOutcome? rates,
    Duration? took,
  }) => ListRun(
    title: title,
    all: all,
    began: began,
    isBack: isBack,
    about: about,
    rates: rates ?? this.rates,
    toys: toys,
    tags: tags,
    list: list ?? this.list,
    done: done ?? this.done,
    error: error ?? this.error,
    outcome: outcome ?? this.outcome,
    took: took ?? this.took,
  );
}

/// The lists somebody brought into the shop, and the one that goes in right now.
///
/// It lives above the pages. Some thousand goods take a minute, and nobody has
/// to stay and watch.
class BroughtListsProvider extends ChangeNotifier {
  BroughtListsProvider({
    ListSaver Function(String companyId)? saverFor,
    RateSaver Function(String companyId)? ratesFor,
    PeopleSaver Function(String companyId)? peopleFor,
  }) : _saverFor = saverFor ?? ((id) => ListSaver(companyId: id)),
       _ratesFor = ratesFor ?? ((id) => RateSaver(companyId: id)),
       _peopleFor = peopleFor ?? ((id) => PeopleSaver(companyId: id));

  final ListSaver Function(String companyId) _saverFor;
  final RateSaver Function(String companyId) _ratesFor;
  final PeopleSaver Function(String companyId) _peopleFor;

  /// How long writing the list down may take before it counts as offline. It
  /// may be sent later all the same, and then it is the same list.
  static const Duration patience = Duration(seconds: 60);

  String _of = '';
  List<BroughtList>? _lists;
  ListRun? _run;
  String _error = '';

  String get _company => DatabaseService().companyId;
  ListSaver get saver => _saverFor(_company);
  RateSaver get rateSaver => _ratesFor(_company);

  /// The newest first. Null while they are not loaded.
  List<BroughtList>? get lists => _of == _company ? _lists : null;
  ListRun? get run => _of == _company ? _run : null;
  bool get isRunning => run?.isRunning ?? false;

  /// Why the lists could not be loaded, or empty.
  String get error => _error;

  void _own() {
    if (_of == _company) return;
    _of = _company;
    _lists = null;
    _run = null;
    _error = '';
  }

  Future<void> load() async {
    _own();
    final company = _of;
    if (company.isEmpty) return;
    try {
      final found = await saver.latest();
      if (_company != company) return;
      _lists = found;
      _error = '';
    } catch (e) {
      if (_company != company) return;
      _error = friendlyError(e, fallback: 'Could not load your lists.');
    }
    notifyListeners();
  }

  /// The page has shown how it ended.
  void forget() {
    if (_run?.isRunning ?? true) return;
    _run = null;
    notifyListeners();
  }

  void _set(ListRun? run) {
    _run = run;
    notifyListeners();
  }

  /// Puts [order] into the shop: first the shelves and names it needs, then the
  /// goods. False when it stopped; [run] says why.
  Future<bool> bring(
    ListOrder order, {
    required String id,
    required String title,
    required String mark,
    required UserModel user,
    required ProductProvider products,
    required SettingsProvider settings,
    List<String> toys = const [],
    RateOutcome? rates,
    List<NewTag> tags = const [],
  }) async {
    _own();
    if (isRunning) return false;
    _set(
      ListRun(
        title: title,
        all: order.count,
        began: DateTime.now(),
        toys: toys,
        rates: rates,
        tags: tags,
      ),
    );
    final tools = saver;
    try {
      final ids = await tools
          .makeNames(
            categories: user.hasPermission(AppPermissions.manageCategories)
                ? order.categories
                : const [],
            suppliers: user.hasPermission(AppPermissions.addVendors)
                ? order.suppliers
                : const [],
            userId: user.uid,
            userName: user.name,
          )
          // Without internet a write waits for ever.
          .timeout(patience);
      final writes = order.goods(
        categories: ids.categories,
        suppliers: ids.suppliers,
      );
      final names = await _addNames(order, writes, user, settings);
      final list = await tools
          .begin(
            id: id,
            title: title,
            writes: writes,
            mark: mark,
            mainPlace: order.mainPlace,
            made: BroughtNames(
              categories: ids.categories,
              suppliers: ids.suppliers,
              companies: names.companies,
              sizes: names.sizes,
              places: names.places,
            ),
            names: order.names,
            userId: user.uid,
            userName: user.name,
          )
          .timeout(patience);
      _set(_run!._with(list: list));
    } catch (e) {
      _stop(e);
      return false;
    }
    return _goOn(user, products);
  }

  /// The names to choose from in Settings. The goods carry their own either way,
  /// so nothing is lost when this does not work.
  Future<BroughtNames> _addNames(
    ListOrder order,
    List<ListWrite> writes,
    UserModel user,
    SettingsProvider settings,
  ) async {
    if (!user.hasPermission(AppPermissions.manageCompanySettings)) {
      return const BroughtNames();
    }
    List<String> fresh(Iterable<String> names, List<String> has) {
      final seen = {for (final n in has) n.trim().toLowerCase()};
      return [
        for (final name in names)
          if (name.trim().isNotEmpty && seen.add(name.trim().toLowerCase()))
            name.trim(),
      ];
    }

    final companies = fresh(order.companies, settings.companies);
    final sizes = fresh(order.sizes, settings.sizes);
    final places = fresh(
      writes.expand((w) => [...w.add.keys, ...?w.count?.keys]),
      settings.locations,
    );
    await Future.wait([
      settings.addCompaniesFromImport(companies),
      settings.addSizesFromImport(sizes),
      settings.addLocationsFromImport(places),
    ]).timeout(patience);
    return BroughtNames(companies: companies, sizes: sizes, places: places);
  }

  /// Puts the people of a list into the shop, with what stood in the old book.
  Future<bool> bringPeople(
    List<PersonWrite> writes, {
    required String id,
    required String title,
    required String mark,
    required UserModel user,
    required ProductProvider products,
  }) async {
    _own();
    if (isRunning) return false;
    _set(
      ListRun(
        title: title,
        all: writes.length,
        began: DateTime.now(),
        about: ListAbout.people,
        toys: _books,
      ),
    );
    try {
      final list = await _peopleFor(_company)
          .begin(
            id: id,
            title: title,
            writes: writes,
            mark: mark,
            userId: user.uid,
            userName: user.name,
          )
          .timeout(patience);
      _set(_run!._with(list: list));
    } catch (e) {
      _stop(e);
      return false;
    }
    return _goOn(user, products);
  }

  static const _books = ['book', 'book', 'book', 'book', 'book', 'book'];

  /// Writes down what a supplier asks now. Null when it stopped; [run] says why.
  Future<RateOutcome?> bringRates(
    RateOrder order, {
    required UserModel user,
    required ProductProvider products,
    List<String> toys = const [],
    List<NewTag> tags = const [],
  }) async {
    _own();
    if (isRunning) return null;
    _set(
      ListRun(
        title: order.supplierName,
        all: order.costs.length,
        began: DateTime.now(),
        about: ListAbout.rates,
        toys: toys,
        tags: tags,
      ),
    );
    try {
      final done = await rateSaver.run(
        order,
        userId: user.uid,
        userName: user.name,
        onStep: (done, _) => _set(_run?._with(done: done)),
      );
      products.applyFields(done.changed);
      _set(_run?._with(rates: done));
      _finish(ListOutcome(changed: order.count));
      await load();
      return done;
    } catch (e) {
      _stop(e);
      await _after(products);
      return null;
    }
  }

  /// Goes on with a list that stopped, on this phone or on another.
  Future<bool> carryOn(
    BroughtList list, {
    required UserModel user,
    required ProductProvider products,
  }) async {
    _own();
    if (isRunning) return false;
    final before = _run;
    _set(
      ListRun(
        title: list.title,
        all: list.count,
        done: list.doneCount,
        list: list,
        about: list.about,
        began: DateTime.now(),
        toys: list.about == ListAbout.people
            ? _books
            : before?.list?.id == list.id
            ? before!.toys
            : const [],
      ),
    );
    return _goOn(user, products);
  }

  Future<bool> _goOn(UserModel user, ProductProvider products) async {
    final list = _run!.list!;
    final isPeople = list.about == ListAbout.people;
    void step(int done, int all) => _set(_run?._with(done: done));
    try {
      _finish(
        isPeople
            ? await _peopleFor(
                _company,
              ).run(list, userId: user.uid, userName: user.name, onStep: step)
            : await saver.run(
                list,
                userId: user.uid,
                userName: user.name,
                onStep: step,
              ),
      );
      isPeople ? await load() : await _after(products);
      return true;
    } catch (e) {
      _stop(e);
      isPeople ? await load() : await _after(products);
      return false;
    }
  }

  /// Takes a list out of the shop again.
  Future<bool> takeBack(
    BroughtList list, {
    required UserModel user,
    required ProductProvider products,
  }) async {
    _own();
    if (isRunning) return false;
    _set(
      ListRun(
        title: list.title,
        all: list.isRates ? list.count : list.doneCount,
        list: list,
        about: list.about,
        isBack: true,
        began: DateTime.now(),
      ),
    );
    final tools = saver;
    try {
      if (list.about == ListAbout.people) {
        bool may(String right) => user.hasPermission(right);
        _finish(
          await _peopleFor(_company).takeBack(
            list,
            userId: user.uid,
            userName: user.name,
            seesKhata: may(AppPermissions.viewInvoices),
            wayOut: ({required supplier}) =>
                may(
                  supplier
                      ? AppPermissions.deleteVendors
                      : AppPermissions.deleteCustomers,
                )
                ? WayOut.delete
                : may(
                    supplier
                        ? AppPermissions.editVendors
                        : AppPermissions.editCustomers,
                  )
                ? WayOut.hide
                : WayOut.stay,
            onStep: (done, _) => _set(_run?._with(done: done)),
          ),
        );
        await load();
        return true;
      }
      if (list.isRates) {
        _finish(
          await rateSaver.takeBack(list, userId: user.uid, userName: user.name),
        );
        await _after(products);
        return true;
      }
      final outcome = await tools.takeBack(
        list,
        userId: user.uid,
        userName: user.name,
        onStep: (done, _) => _set(_run?._with(done: done)),
      );
      if (user.hasPermission(AppPermissions.manageCategories) &&
          list.made.categories.isNotEmpty) {
        // Shelves that came with it. One that stays does no harm.
        try {
          final unused = await tools.unusedOf(list.made);
          await tools.removeShelves(unused.categories.keys);
        } catch (e) {
          debugPrint('BroughtLists: shelves stay: $e');
        }
      }
      _finish(outcome);
      await _after(products);
      return true;
    } catch (e) {
      _stop(e);
      await _after(products);
      return false;
    }
  }

  void _finish(ListOutcome outcome) => _set(
    _run?._with(
      done: _run!.all,
      outcome: outcome,
      took: DateTime.now().difference(_run!.began),
    ),
  );

  void _stop(Object e) => _set(_run?._with(error: whyStopped(e)));

  /// Why a list stopped, for the person. Nothing of it is lost.
  static String whyStopped(Object e) {
    final offline =
        e is TimeoutException ||
        e is FirebaseException &&
            const {'unavailable', 'deadline-exceeded'}.contains(e.code);
    return offline
        ? 'There is no internet right now. Nothing is lost. Go on when it is '
              'back.'
        : friendlyError(e, fallback: 'It stopped. What is in stays in.');
  }

  Future<void> _after(ProductProvider products) async {
    await Future.wait([products.refreshProducts(), load()]);
  }
}
