import 'package:cloud_firestore/cloud_firestore.dart';

// A number that does not end is none. One record with such a sum took every page
// that adds up, or counts pieces, with it.

int safeInt(dynamic v, [int fallback = 0]) {
  if (v == null) return fallback;
  if (v is int) return v;
  if (v is num) return v.isFinite ? v.toInt() : fallback;
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

double safeDouble(dynamic v, [double fallback = 0.0]) =>
    safeNullableDouble(v) ?? fallback;

/// Parses a stored number without inventing a default.
///
/// Missing and unparseable values stay null so callers can tell "unknown"
/// apart from a genuine zero — used for historical cost-at-sale, where
/// treating a legacy blank as ₹0 would invent a 100% margin.
double? safeNullableDouble(dynamic v) {
  final number = switch (v) {
    num() => v.toDouble(),
    String() => double.tryParse(v),
    _ => null,
  };
  return number != null && number.isFinite ? number : null;
}

String safeString(dynamic v, [String fallback = '']) {
  if (v == null) return fallback;
  if (v is String) return v;
  return v.toString();
}

bool safeBool(dynamic v, [bool fallback = false]) {
  if (v == null) return fallback;
  if (v is bool) return v;
  if (v is int) return v != 0;
  if (v is String) return v.toLowerCase() == 'true';
  return fallback;
}

/// A nested map field, or an empty map when it is missing or malformed.
Map<String, dynamic> safeMap(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : const {};

/// The lines of a stored list. What is no line is passed over.
List<Map<String, dynamic>> safeMaps(dynamic v) => [
  if (v is List)
    for (final line in v)
      if (line is Map) Map<String, dynamic>.from(line),
];

DateTime safeTimestamp(dynamic v, [DateTime? fallback]) {
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  return fallback ?? DateTime.now();
}
