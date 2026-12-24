import '../config/shop_options.dart';
import '../config/shop_type_presets.dart';
import 'shop_settings.dart';

/// How far a part of setup, or all of it, has got.
class SetupProgress {
  const SetupProgress(this.done, this.total);

  final int done;
  final int total;

  int get left => total - done;
  bool get isDone => done >= total;
  int get percent => total == 0 ? 100 : (done * 100 / total).round();
}

/// Decides what setup asks next.
///
/// Nothing here is a fixed script. A question is asked while it means something
/// for this shop and has no answer yet, so an answer can bring up new ones
/// ("how many days do they get?" after "yes, on credit") and take others away.
/// A shop that has been running for a year finds most of it done.
class SetupGuide {
  const SetupGuide(this.shop);

  final ShopSettings shop;

  /// What nearly any shop may want, whatever it sells.
  static const Set<String> _forAnyone = {
    'billing', 'counter', 'credit', 'gst', 'suppliers', 'barcode', //
    'locations', 'profit', 'expenses',
  };

  /// The questions of [part] that fit this shop, answered or not.
  ///
  /// A grocer is not asked about factories. What this kind of shop seldom does
  /// is shown in [alsoIn] instead, to be found rather than answered.
  List<ShopOption> asksIn(SetupPart part) => [
    for (final option in ShopOptions.inPart(part))
      if (option.asked && option.applies(shop) && !_isAside(option)) option,
  ];

  /// Things of [part] this kind of shop seldom does, or that go with something
  /// it has said no to.
  List<NeedOption> alsoIn(SetupPart part) => [
    for (final option in ShopOptions.inPart(part).whereType<NeedOption>())
      if (option.applies(shop) && _isAside(option)) option,
  ];

  bool _isAside(ShopOption option) => _isRare(option) || _isRefused(option);

  /// Whether it cannot be had without something they have said no to. With no
  /// bills nobody is asked about a counter: a yes would bring the bills back.
  bool _isRefused(ShopOption option) =>
      option is NeedOption &&
      !option.get(shop) &&
      option.does.requires.any(
        (id) => !shop.hasNeed(id) && shop.settings.guideAnswered.contains(id),
      );

  bool _isRare(ShopOption option) {
    if (option is! NeedOption || isSettled(option)) return false;
    final kind = shopTypePresetById(shop.settings.shopType);
    return !_forAnyone.contains(option.id) &&
        !(kind?.needs.contains(option.id) ?? false) &&
        !(kind?.ask.contains(option.id) ?? false);
  }

  /// The rest of [part], for the few who want it.
  List<ShopOption> extrasIn(SetupPart part) => [
    for (final option in ShopOptions.inPart(part))
      if (!option.asked && option.applies(shop)) option,
  ];

  /// The questions that a yes to [need] opens again, however they were answered
  /// before: with a second place, the name of the first is half an answer.
  List<ShopOption> reopenedBy(NeedOption need) => [
    if (need.id == 'locations')
      if (ShopOptions.byId('stock.places') case final places?)
        if (!places.isSet(shop)) places,
  ];

  /// Whether [option] needs no asking: somebody answered it, or it plainly has
  /// a value already.
  bool isSettled(ShopOption option) =>
      shop.settings.guideAnswered.contains(option.id) || option.isSet(shop);

  /// The next question of [part], leaving out those in [passed].
  ShopOption? nextIn(SetupPart part, {Set<String> passed = const {}}) => asksIn(
    part,
  ).where((o) => !isSettled(o) && !passed.contains(o.id)).firstOrNull;

  SetupProgress progressOf(SetupPart part) {
    final asks = asksIn(part);
    return SetupProgress(asks.where(isSettled).length, asks.length);
  }

  SetupProgress get progress {
    var done = 0;
    var total = 0;
    for (final part in SetupPart.values) {
      final p = progressOf(part);
      done += p.done;
      total += p.total;
    }
    return SetupProgress(done, total);
  }

  /// The parts with something for this shop in them.
  List<SetupPart> get parts => [
    for (final part in SetupPart.values)
      if (asksIn(part).isNotEmpty) part,
  ];

  /// The first part that is not finished, or null when all of it is.
  SetupPart? get nextPart =>
      parts.where((p) => !progressOf(p).isDone).firstOrNull;

  /// The part to offer after [part]: the next unfinished one down the list,
  /// and from the top again after the last.
  SetupPart? after(SetupPart part) {
    final open = [
      for (final p in parts)
        if (p != part && !progressOf(p).isDone) p,
    ];
    return open.where((p) => p.index > part.index).firstOrNull ??
        open.firstOrNull;
  }
}
