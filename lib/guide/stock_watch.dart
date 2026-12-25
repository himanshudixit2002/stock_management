/// Sees how a guide has changed the shop: "28 is now 48".
class StockWatch {
  StockWatch(this.now);

  /// Every product with its number, by id.
  final Map<String, ({String name, int quantity})> Function() now;

  Map<String, int> _before = const {};

  void begin() => _before = {
    for (final MapEntry(:key, :value) in now().entries) key: value.quantity,
  };

  /// The one product whose number has changed. Null when it is none, or more than
  /// one: then there is no one sentence to say about it.
  ({String name, int before, int after})? get change {
    ({String name, int before, int after})? only;
    for (final MapEntry(:key, :value) in now().entries) {
      final was = _before[key];
      if (was == null || was == value.quantity) continue;
      if (only != null) return null;
      only = (name: value.name, before: was, after: value.quantity);
    }
    return only;
  }
}
