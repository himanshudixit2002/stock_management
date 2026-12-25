import 'package:flutter/foundation.dart';

/// Parts of the pages that have no words of their own, by which a guide of Chiku
/// finds them. Everything else he finds by the words on it.
abstract final class GuidePart {
  /// The blocks with the names of the suppliers.
  static const whoCame = ValueKey('guide-who-came');

  /// The rows with what this supplier usually brings.
  static const usuallyBrings = ValueKey('guide-usually-brings');

  /// The rows with what was found for the words that were typed.
  static const found = ValueKey('guide-found');

  /// The keys with the ten figures, and where the number appears.
  static const pad = ValueKey('guide-pad');
  static const count = ValueKey('guide-count');
}
