import 'package:cloud_firestore/cloud_firestore.dart';

/// A Firestore document as plain JSON, for keeping on the device.
///
/// Timestamps are the only thing a document map holds that JSON cannot, so
/// they are wrapped on the way out and restored by [documentFromJson].
Object? documentToJson(Object? value) => switch (value) {
  Timestamp() => {_key: value.microsecondsSinceEpoch},
  DateTime() => {_key: value.microsecondsSinceEpoch},
  Map() => {
    for (final entry in value.entries)
      entry.key.toString(): documentToJson(entry.value),
  },
  Iterable() => [for (final item in value) documentToJson(item)],
  _ => value,
};

Object? documentFromJson(Object? value) => switch (value) {
  {_key: final num micros} when value.length == 1 =>
    Timestamp.fromMicrosecondsSinceEpoch(micros.toInt()),
  Map() => {
    for (final entry in value.entries)
      entry.key.toString(): documentFromJson(entry.value),
  },
  List() => [for (final item in value) documentFromJson(item)],
  _ => value,
};

const _key = r'$timestamp';
