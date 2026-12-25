/// The last thing the app said was done: "Counted 12 pcs at Shop".
///
/// Such a word stands on the screen for a moment and is gone with its page. Chiku
/// hears it here, and is glad with the person.
abstract final class AppNews {
  static ({int number, String words}) _last = (number: 0, words: '');

  /// `number` rises with every word, so that the same one twice is news twice.
  static ({int number, String words}) get last => _last;

  static void done(String words) =>
      _last = (number: _last.number + 1, words: words);
}
