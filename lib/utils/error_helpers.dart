import 'package:firebase_core/firebase_core.dart' show FirebaseException;

import '../config/plan_limits.dart';

/// An error whose message is already written for the person using the app,
/// so [friendlyError] shows it as it is instead of a generic fallback.
abstract class UserFacingException implements Exception {
  String get message;
}

/// Nobody answered in time. It may be written, or not.
class SlowInternetException implements UserFacingException {
  const SlowInternetException();

  @override
  String get message =>
      'The internet is slow, so this is not sure yet. Press again to look. It is '
      'written only once.';

  @override
  String toString() => message;
}

/// [work], or a word about it after a quarter of a minute. Only for work that
/// writes the same thing once, however often it is sent.
Future<T> orSaySlow<T>(Future<T> work) => work.timeout(
  const Duration(seconds: 15),
  onTimeout: () => throw const SlowInternetException(),
);

/// A message fit to show a person for [error].
///
/// Messages the app wrote for people are shown as written: a plan cap, an
/// `Exception('...')` thrown with an explanation, an [ArgumentError] phrased
/// as a sentence. Only errors from the platform (Firestore codes, network
/// failures) are mapped to the generic texts below. Every error used to go
/// through the keyword match, so "This category is in use by 3 products" came
/// out as [fallback], and a plan cap — its message contains "limit" — read
/// "Usage limit reached. Please try again later."
String friendlyError(
  Object error, {
  String fallback = 'Something went wrong. Try again.',
}) {
  if (error is PlanLimitException) return error.message;
  if (error is UserFacingException) return error.message;
  if (error is! FirebaseException) {
    final own = _ownMessage(error);
    if (own != null) return own;
  }

  final msg = error.toString().toLowerCase();
  if (msg.contains('permission') || msg.contains('denied')) {
    return 'You are not allowed to do this.';
  }
  if (msg.contains('not-found') || msg.contains('not found')) {
    return 'This was not found. It may have been deleted.';
  }
  if (msg.contains('already-exists') || msg.contains('duplicate')) {
    return 'You already have this one.';
  }
  if (msg.contains('network') ||
      msg.contains('unavailable') ||
      msg.contains('timeout')) {
    return 'There is no internet now. Try again when it is back.';
  }
  if (msg.contains('quota') || msg.contains('resource-exhausted')) {
    return 'The app is very busy now. Try again later.';
  }
  return fallback;
}

/// The text of an error the app raised for a person to read, or null.
String? _ownMessage(Object error) {
  String? text;
  if (error is ArgumentError && error.message is String) {
    text = error.message as String;
    // Only sentences: `ArgumentError('quantity must be > 0')` is for
    // developers, `ArgumentError('Please enter a valid phone number.')` is not.
    if (!_isSentence(text)) return null;
  } else if (error is Exception) {
    final raw = error.toString();
    if (!raw.startsWith('Exception: ')) return null;
    text = raw.substring('Exception: '.length);
  }
  if (text == null) return null;
  text = text.trim();
  if (text.isEmpty || _looksTechnical(text)) return null;
  return text;
}

bool _isSentence(String text) {
  final t = text.trim();
  return t.length > 1 &&
      t[0] == t[0].toUpperCase() &&
      t[0] != t[0].toLowerCase() &&
      (t.endsWith('.') || t.endsWith('!') || t.endsWith('?'));
}

/// A wrapped platform error, e.g. `Exception('$e')` around a Firestore one.
bool _looksTechnical(String text) {
  final lower = text.toLowerCase();
  return lower.contains('[cloud_firestore/') ||
      lower.contains('[firebase_auth/') ||
      lower.contains('firebaseexception') ||
      lower.contains('platformexception') ||
      lower.contains('instance of ');
}
