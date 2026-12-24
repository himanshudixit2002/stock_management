/// Orders names the way a person would: small and capital letters together, and
/// `Soap 75g` before `Soap 150g`.
int compareNames(String a, String b) {
  final left = _parts(a);
  final right = _parts(b);
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = left[i];
    final y = right[i];
    final nx = int.tryParse(x);
    final ny = int.tryParse(y);
    final order = nx != null && ny != null ? nx.compareTo(ny) : x.compareTo(y);
    if (order != 0) return order;
  }
  final length = left.length.compareTo(right.length);
  return length != 0 ? length : a.compareTo(b);
}

final _piece = RegExp(r'\d+|\D+');

/// Sorting compares each name many times over, so its pieces are kept.
final Map<String, List<String>> _seen = {};

List<String> _parts(String name) {
  final known = _seen[name];
  if (known != null) return known;
  if (_seen.length > 20000) _seen.clear();
  return _seen[name] = [
    for (final m in _piece.allMatches(name.trim().toLowerCase())) m[0]!,
  ];
}
