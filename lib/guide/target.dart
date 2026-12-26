import 'package:flutter/foundation.dart';

/// What a guide points at, said the way a person sees it: by the words on it.
///
/// Nothing in a page has to know about the guide. A page that is made anew keeps
/// its guide as long as its buttons keep their words.
@immutable
sealed class Target {
  const Target();

  /// These words, whatever stands around them: "Product *" is "Product".
  const factory Target.words(String words) = WordsTarget;

  /// It begins with these: "Put 3 things in stock".
  const factory Target.start(String words) = StartTarget;

  /// It looks like this pattern.
  const factory Target.like(String pattern) = PatternTarget;

  /// A part of the page that has no words of its own.
  const factory Target.key(Key key) = KeyTarget;

  /// The box somebody writes in now, but not the one with the key [butNot].
  const factory Target.cursor({Key? butNot}) = CursorTarget;

  /// The first of these that is there.
  const factory Target.any(List<Target> targets) = AnyTarget;
}

class WordsTarget extends Target {
  const WordsTarget(this.words);
  final String words;
}

class StartTarget extends Target {
  const StartTarget(this.words);
  final String words;
}

class PatternTarget extends Target {
  const PatternTarget(this.pattern);
  final String pattern;
}

class KeyTarget extends Target {
  const KeyTarget(this.key);
  final Key key;
}

class CursorTarget extends Target {
  const CursorTarget({this.butNot});
  final Key? butNot;
}

class AnyTarget extends Target {
  const AnyTarget(this.targets);
  final List<Target> targets;
}
