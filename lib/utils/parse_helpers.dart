import 'package:cloud_firestore/cloud_firestore.dart';

int safeInt(dynamic v, [int fallback = 0]) {
  if (v == null) return fallback;
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

double safeDouble(dynamic v, [double fallback = 0.0]) {
  if (v == null) return fallback;
  if (v is double) return v;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? fallback;
  return fallback;
}

/// Parses a stored number without inventing a default.
///
/// Missing and unparseable values stay null so callers can tell "unknown"
/// apart from a genuine zero — used for historical cost-at-sale, where
/// treating a legacy blank as ₹0 would invent a 100% margin.
double? safeNullableDouble(dynamic v) {
  if (v == null) return null;
  if (v is double) return v;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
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

DateTime safeTimestamp(dynamic v, [DateTime? fallback]) {
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  return fallback ?? DateTime.now();
}
