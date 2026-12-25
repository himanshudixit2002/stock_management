import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../models/commission_plan_model.dart';
import '../../models/product_model.dart';
import '../../models/unit_conversion_rule.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/change_book.dart';
import '../../services/shelf_book.dart';
import '../../services/shelves.dart';
import '../../services/size_kinds.dart';
import '../../utils/error_helpers.dart';
import '../../utils/same_name.dart';
import '../../utils/unit_conversion.dart';

/// Where goods go: a shelf there is, or a new one with this name.
class ShelfTarget {
  const ShelfTarget.on(Shelf this.shelf) : _name = '', inside = null;
  const ShelfTarget.fresh(String name, {this.inside})
    : shelf = null,
      _name = name;

  final Shelf? shelf;
  final String _name;

  /// The big shelf a new small one hangs on.
  final Shelf? inside;

  String get name => shelf?.name ?? _name;
}

/// What was done, to say it and to put it back.
class ShelvesDone {
  const ShelvesDone({
    required this.id,
    required this.said,
    required this.shelf,
    this.goods = const [],
    this.gone = const {},
  });

  /// To put it back with. Empty for what was just put back.
  final String id;

  /// "6 goods are on Biscuits now."
  final String said;

  /// The name of the shelf to look at.
  final String shelf;
  final List<ProductModel> goods;

  /// Shelves that are no more, by id.
  final Set<String> gone;

  /// The same, and [more] to say.
  ShelvesDone saying(String more) => ShelvesDone(
    id: id,
    said: '$said $more',
    shelf: shelf,
    goods: goods,
    gone: gone,
  );
}

/// Everything a person can do with the shelves. Each is one step, and each can
/// be put back, today or next week.
class ShelfActions {
  ShelfActions._({
    required this.products,
    required this.categories,
    required this.settings,
    required this.userId,
    required this.userName,
    required this.mayMove,
    required this.mayMakeCategory,
    required this.mayAddCompany,
    required this.mayClearCompany,
    required this.seesCommissions,
    required ShelfBook book,
  }) : _book = book;

  factory ShelfActions.of(BuildContext context, {ShelfBook? book}) {
    final user = context.read<AuthProvider>().currentUser;
    final settings = context.read<SettingsProvider>();
    bool may(List<String> any) => user?.hasAnyPermission(any) ?? false;
    return ShelfActions._(
      products: context.read<ProductProvider>(),
      categories: context.read<CategoryProvider>(),
      settings: settings,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
      mayMove: may(const [
        AppPermissions.editProducts,
        AppPermissions.bulkEdit,
      ]),
      mayMakeCategory: may(const [AppPermissions.manageCategories]),
      mayAddCompany: may(const [
        AppPermissions.manageCompanySettings,
        AppPermissions.addProducts,
        AppPermissions.editProducts,
      ]),
      mayClearCompany: may(const [AppPermissions.manageCompanySettings]),
      seesCommissions: may(const [AppPermissions.viewCommissions]),
      book: book ?? ShelfBook(companyId: settings.companyId),
    );
  }

  final ProductProvider products;
  final CategoryProvider categories;
  final SettingsProvider settings;
  final String userId;
  final String userName;

  /// Goods from one shelf to another.
  final bool mayMove;
  final bool mayMakeCategory;
  final bool mayAddCompany;
  final bool mayClearCompany;

  /// Knows what sellers get, and is told when that changes with a shelf.
  final bool seesCommissions;
  final ShelfBook _book;

  /// Why the last one did not work.
  String? error;

  bool mayMake(ShelfKind kind) =>
      kind == ShelfKind.category ? mayMakeCategory : mayAddCompany;

  /// Rename, put together, sweep away.
  bool mayClear(ShelfKind kind) =>
      mayMove &&
      (kind == ShelfKind.category ? mayMakeCategory : mayClearCompany);

  /// Makes small shelves of what stands among the sizes, so both lists change.
  bool get mayMakeKinds => mayMove && mayMakeCategory && mayClearCompany;

  static String goodsSaid(int n) => n == 1 ? '1 product' : '$n products';

  /// Puts [goods] on another shelf, or on a new one.
  Future<ShelvesDone?> move(
    ShelfKind kind,
    List<ProductModel> goods,
    ShelfTarget to,
  ) {
    final fresh = to.shelf == null
        ? _fresh(kind, to.name, inside: to.inside)
        : null;
    final fields = fresh?.fields ?? _fieldsOf(kind, to.shelf!);
    return _do(
      title: '${goodsSaid(goods.length)} on ${to.name}',
      said:
          '${goodsSaid(goods.length)} ${goods.length == 1 ? 'is' : 'are'} on '
          '${to.name} now.',
      shelf: to.name,
      goods: goods,
      fields: fields,
      beside: fresh?.beside ?? const Beside(),
    );
  }

  /// A new shelf with nothing on it yet.
  Future<ShelvesDone?> make(ShelfKind kind, String name) => _do(
    title: 'New shelf: $name',
    said: '$name is ready.',
    shelf: name,
    beside: _fresh(kind, name).beside,
  );

  /// Hangs [shelf] on a bigger one: "Cream biscuits" on "Biscuits". What hung on
  /// it hangs beside it then, since there are never three levels.
  Future<ShelvesDone?> hang(Shelf shelf, Shelf big) => _withSellers(
    shelf.goods,
    (plan) => (
      plan.percentOn(shelf.id, inside: shelf.inside),
      plan.percentOn(shelf.id, inside: big.id),
    ),
    () => _do(
      title: '${shelf.name} is a small shelf of ${big.name}',
      said: '${shelf.name} is on ${big.name} now.',
      shelf: big.name,
      beside: Beside(
        change: {
          for (final s in [shelf, ...shelf.small]) s.id: {'parentId': big.id},
        },
      ),
    ),
  );

  /// Makes a small shelf one of its own again.
  Future<ShelvesDone?> takeOut(Shelf small, Shelf big) => _withSellers(
    small.goods,
    (plan) =>
        (plan.percentOn(small.id, inside: big.id), plan.percentOn(small.id)),
    () => _do(
      title: '${small.name} is a shelf of its own',
      said: '${small.name} is a shelf of its own now.',
      shelf: small.name,
      beside: Beside(
        change: {
          small.id: {'parentId': null},
        },
      ),
    ),
  );

  /// Puts everything on [from] with what is on [to], and [from] goes. Its small
  /// shelves hang on [to] then, or beside it.
  Future<ShelvesDone?> join(ShelfKind kind, Shelf from, Shelf to) {
    final byKind = kind == ShelfKind.category;
    // All of "Biscuits" on its own small shelf "Cream": that one is big now.
    final grows = to.inside == from.id;
    final under = to.isSmall && !grows ? to.inside : to.id;
    final rules = joinInRules(
      settings.unitConversions,
      (rule) => byKind
          ? (rule.categoryId == from.id
                ? rule.copyWith(categoryId: to.id)
                : null)
          // The same letters in another size are one maker to a rule already.
          : (sameLabel(rule.company, from.name) &&
                    !sameLabel(from.name, to.name)
                ? rule.copyWith(company: to.name)
                : null),
    );
    Future<ShelvesDone?> put() => _do(
      title: '${from.name} and ${to.name} put together',
      said: from.isEmpty
          ? '${from.name} is gone. ${to.name} stays.'
          : '${goodsSaid(from.goods.length)} of ${from.name} '
                '${from.goods.length == 1 ? 'is' : 'are'} on ${to.name} now.',
      shelf: to.name,
      goods: from.own,
      gone: {from.id},
      fields: _fieldsOf(kind, to),
      beside: Beside(
        change: {
          if (grows) to.id: {'parentId': null},
          for (final small in from.small)
            if (small.id != to.id) small.id: {'parentId': under},
        },
        clear: {if (byKind) from.id},
        dropNames: {
          if (!byKind && settings.companies.contains(from.name))
            'companies': [from.name],
        },
        settings: {
          if (rules != null)
            'unitConversions': [for (final r in rules) r.toMap()],
        },
      ),
    );
    return byKind
        ? _withSellers(
            from.own,
            (plan) => (
              plan.percentOn(from.id, inside: from.inside),
              plan.percentOn(to.id, inside: grows ? '' : to.inside),
            ),
            put,
          )
        : put();
  }

  /// Does [step], and says with it when sellers get another percent for [goods]
  /// after it. That is worked out anew each time, also for the sales of last
  /// month, and it was lost without a word.
  Future<ShelvesDone?> _withSellers(
    List<ProductModel> goods,
    (double was, double now) Function(CommissionPlanModel plan) percent,
    Future<ShelvesDone?> Function() step,
  ) async {
    final plans = goods.isEmpty || !seesCommissions
        ? const <CommissionPlanModel>[]
        : await _book.sellersPlans();
    final others = [
      for (final plan in plans)
        if (percent(plan) case (
          final was,
          final now,
        ) when (was - now).abs() > .0005)
          (plan: plan, was: was, now: now),
    ];
    final done = await step();
    if (done == null || others.isEmpty) return done;
    String said(double percent) =>
        '${percent.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}%';
    final one = others.first;
    return done.saying(
      others.length == 1
          ? 'By "${one.plan.name}" sellers get ${said(one.now)} for '
                '${goods.length == 1 ? 'it' : 'them'} now, not '
                '${said(one.was)}.'
          : 'Sellers get another percent for '
                '${goods.length == 1 ? 'it' : 'them'} now. Look at Commissions.',
    );
  }

  /// Gives [shelf] another name, on its goods too.
  Future<ShelvesDone?> rename(ShelfKind kind, Shelf shelf, String name) {
    final byKind = kind == ShelfKind.category;
    final rules = byKind
        ? null
        : renameBrandInRules(settings.unitConversions, shelf.name, name);
    return _do(
      title: '${shelf.name} is called $name now',
      said: 'It is called $name now.',
      shelf: name,
      goods: shelf.own,
      gone: {if (!byKind) shelf.id},
      fields: byKind ? {'categoryName': name} : {'company': name},
      beside: Beside(
        change: {
          if (byKind) shelf.id: {'name': name},
        },
        addNames: {
          if (!byKind) 'companies': [name],
        },
        dropNames: {
          if (!byKind && settings.companies.contains(shelf.name))
            'companies': [shelf.name],
        },
        settings: {
          if (rules != null)
            'unitConversions': [for (final r in rules) r.toMap()],
        },
      ),
    );
  }

  /// Makes a small shelf of every size that is a kind of goods, and puts its
  /// goods there. They have no size then.
  Future<ShelvesDone?> sizesToShelves(SizeKinds kinds) {
    final made = [
      for (final kind in kinds.kinds)
        (kind, categories.fresh(kind.name, userId: userId, userName: userName)),
    ];
    final fields = <String, Map<String, Object?>>{
      for (final (kind, shelf) in made)
        for (final p in kind.goods)
          p.id: {
            'categoryId': shelf.id,
            'categoryName': shelf.name,
            'size': '',
          },
    };
    List<UnitConversionRule>? rules;
    for (final (kind, shelf) in made) {
      rules =
          joinInRules(
            rules ?? settings.unitConversions,
            (rule) =>
                sameLabel(rule.size, kind.name) &&
                    (rule.categoryId.isEmpty || rule.categoryId == kind.on)
                ? rule.copyWith(categoryId: shelf.id, size: '')
                : null,
          ) ??
          rules;
    }
    final n = made.length;
    return _do(
      title: '$n kinds became small shelves',
      said:
          '$n new shelves, and ${goodsSaid(kinds.goods)} '
          '${kinds.goods == 1 ? 'is' : 'are'} on them now.',
      shelf: made.first.$2.name,
      goods: [for (final (kind, _) in made) ...kind.goods],
      fieldsOf: fields,
      beside: Beside(
        make: {
          for (final (kind, shelf) in made)
            shelf.id: {
              ...shelf.toMap(),
              if (kind.on.isNotEmpty) 'parentId': kind.on,
            },
        },
        dropNames: {
          'sizes': [
            for (final (kind, _) in made)
              if (settings.sizes.contains(kind.name)) kind.name,
          ],
        },
        settings: {
          if (rules != null)
            'unitConversions': [for (final r in rules) r.toMap()],
        },
      ),
    );
  }

  /// Takes shelves with nothing on them off the wall.
  Future<ShelvesDone?> sweep(ShelfKind kind, List<Shelf> empty) {
    final byKind = kind == ShelfKind.category;
    final names = [for (final shelf in empty) shelf.name];
    return _do(
      title: names.length == 1
          ? '${names.single} swept away'
          : '${names.length} empty shelves swept away',
      said: names.length == 1
          ? '${names.single} is gone.'
          : '${names.length} empty shelves are gone.',
      shelf: '',
      gone: {for (final shelf in empty) shelf.id},
      beside: Beside(
        clear: {
          if (byKind)
            for (final shelf in empty) shelf.id,
        },
        dropNames: {if (!byKind) 'companies': names},
      ),
    );
  }

  /// Makes a change undone, as far as nobody has changed the same goods again.
  Future<ShelvesDone?> putBack(String changeId) async {
    error = null;
    try {
      final done = await _book.putBack(
        changeId,
        userId: userId,
        userName: userName,
      );
      if (done.goods.alreadyDone) {
        error = 'This is put back already.';
        return null;
      }
      _show(done);
      final since = done.goods.changedSince;
      return ShelvesDone(
        id: '',
        said: since == 0
            ? 'Put back as it was.'
            : 'Put back. ${goodsSaid(since)} had been moved on since, and '
                  '${since == 1 ? 'stays' : 'stay'}.',
        shelf: '',
      );
    } catch (e) {
      error = friendlyError(e, fallback: 'Could not put it back. Try again.');
      return null;
    }
  }

  Future<List<ProductChange>> latest({int limit = 40}) =>
      _book.latest(limit: limit);

  // ---------------------------------------------------------------------------

  Map<String, Object?> _fieldsOf(ShelfKind kind, Shelf shelf) =>
      kind == ShelfKind.category
      ? {'categoryId': shelf.id, 'categoryName': shelf.name}
      : {'company': shelf.name};

  ({Map<String, Object?> fields, Beside beside}) _fresh(
    ShelfKind kind,
    String said, {
    Shelf? inside,
  }) {
    final name = said.trim();
    if (kind == ShelfKind.company) {
      return (
        fields: {'company': name},
        beside: Beside(
          addNames: {
            'companies': [name],
          },
        ),
      );
    }
    final category = categories.fresh(name, userId: userId, userName: userName);
    return (
      fields: {'categoryId': category.id, 'categoryName': name},
      beside: Beside(
        make: {
          category.id: {...category.toMap(), 'parentId': ?inside?.id},
        },
      ),
    );
  }

  Future<ShelvesDone?> _do({
    required String title,
    required String said,
    required String shelf,
    List<ProductModel> goods = const [],
    Set<String> gone = const {},
    Map<String, Object?> fields = const {},
    Map<String, Map<String, Object?>>? fieldsOf,
    required Beside beside,
  }) async {
    error = null;
    try {
      final done = await _book.change(
        title: title,
        productIds: [for (final p in goods) p.id],
        fields: fields,
        fieldsOf: fieldsOf == null ? null : (id, _) => fieldsOf[id],
        beside: beside,
        userId: userId,
        userName: userName,
      );
      _show(done);
      return ShelvesDone(
        id: done.id,
        said: said,
        shelf: shelf,
        goods: goods,
        gone: gone,
      );
    } catch (e) {
      error = friendlyError(e, fallback: 'Could not save. Try again.');
      return null;
    }
  }

  /// What changed is shown at once, without loading the goods anew.
  void _show(ShelvesChanged done) {
    products.applyFields(done.goods.changed);
    settings.refresh();
  }

  /// The shelf there is with a name like [name], when one is asked for.
  static Shelf? twinOf(Shelves wall, String name, {String except = ''}) {
    final others = {
      for (final shelf in wall.all)
        if (shelf.id != except) shelf.name: shelf,
    };
    return others[sameNameIn(
      others.keys,
      name,
      goods: wall.kind == ShelfKind.category,
    )];
  }
}
