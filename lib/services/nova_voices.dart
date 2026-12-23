import 'package:shared_preferences/shared_preferences.dart';

/// An answer as it should be spoken: the words, in the script and accent of
/// [lang]. Hindi arrives in its own script, because an English voice reading
/// "khatam hai" is what makes an assistant sound like a machine.
class NovaSpeech {
  const NovaSpeech(this.text, this.lang);

  static NovaSpeech? fromJson(Object? json) {
    if (json is! Map) return null;
    final text = json['text'];
    final lang = json['lang'];
    if (text is! String || text.trim().isEmpty || lang is! String) return null;
    return NovaSpeech(text.trim(), lang);
  }

  final String text;

  /// `hi-IN` or `en-IN`.
  final String lang;

  Map<String, String> toJson() => {'text': text, 'lang': lang};
}

/// Which language the microphone listens for.
///
/// The Hindi recogniser follows an Indian accent and mixed Hindi-English far
/// better than the English one, and Nova reads either script.
enum NovaEar {
  hindi('hi_IN', 'हिं'),
  english('en_IN', 'EN');

  const NovaEar(this.locale, this.badge);

  final String locale;
  final String badge;

  static const _key = 'nova_ear';
  static NovaEar? _chosen;

  /// What the last answers were in, for someone who has not chosen.
  static NovaEar _followed = NovaEar.english;
  static bool _loaded = false;
  static int _englishInARow = 0;

  static NovaEar get current => _chosen ?? _followed;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      for (final ear in values) {
        if (ear.name == saved) _chosen = ear;
      }
      if (prefs.getString('${_key}_followed') == hindi.name) _followed = hindi;
    } catch (_) {
      // A preference; the default works.
    }
  }

  static Future<void> choose(NovaEar ear) async {
    _chosen = ear;
    await _save(_key, ear);
  }

  /// Leans towards the language the conversation is actually in.
  ///
  /// The Hindi recogniser copes with English far better than the other way
  /// round, so one English line is not enough to leave it.
  static void follow(String lang) {
    final heard = lang.startsWith('hi') ? hindi : english;
    _englishInARow = heard == english ? _englishInARow + 1 : 0;
    if (heard == _followed || heard == english && _englishInARow < 3) return;
    _followed = heard;
    _save('${_key}_followed', heard);
  }

  static Future<void> _save(String key, NovaEar ear) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, ear.name);
    } catch (_) {
      // Kept for this session at least.
    }
  }

  static void resetForTest() {
    _chosen = null;
    _followed = english;
    _loaded = false;
    _englishInARow = 0;
  }
}

// Best first. Women's voices, from the lists Android, Chrome, Edge, Windows and
// Apple ship (github.com/readium/speech keeps them, with genders).
const _preferred = {
  'hi-IN': [
    'swara',
    'hi-in-x-hia-network',
    'hi-in-x-hic-network',
    'hi-in-x-hia-local',
    'hi-in-x-hic-local',
    'hi-in-language',
    'google हिन्दी',
    'kiyara',
    'lekha',
    'kalpana',
  ],
  'en-IN': [
    'neerja',
    'en-in-x-ena-network',
    'en-in-x-enc-network',
    'en-in-x-ena-local',
    'en-in-x-enc-local',
    'en-in-language',
    'tara',
    'isha',
    'sangeeta',
    'veena',
    'heera',
  ],
};
const _men = [
  'prabhat',
  'madhur',
  'aman',
  'rishi',
  'neel',
  'ravi',
  'hemant',
  'en-in-x-end',
  'en-in-x-ene',
  'hi-in-x-hid',
  'hi-in-x-hie',
];

/// The most natural Indian voice on this device for [lang], best first, as
/// `{name, locale}`. A voice in the other Indian language beats none: Hindi
/// voices read English with the right accent, and American ones never do.
List<Map<String, String>> indianVoices(Iterable<Object?> voices, String lang) {
  final ranked = <(int, Map<String, String>)>[];
  for (final voice in voices) {
    if (voice is! Map) continue;
    final name = voice['name']?.toString() ?? '';
    final locale = (voice['locale']?.toString() ?? '').replaceAll('_', '-');
    final wanted = locale.toLowerCase() == lang.toLowerCase();
    final indian = const {'hi-in', 'en-in'}.contains(locale.toLowerCase());
    if (name.isEmpty || !(wanted || indian)) continue;
    if ('${voice['features']}'.contains('notInstalled')) continue;
    final low = name.toLowerCase();
    if (_men.any(low.contains)) continue;

    final list =
        _preferred[wanted ? lang : (lang == 'hi-IN' ? 'en-IN' : 'hi-IN')]!;
    final at = list.indexWhere(low.contains);
    var score = wanted ? 1000 : 400;
    score += at == -1 ? 0 : 300 - at * 10;
    if ('${voice['gender']}'.toLowerCase() == 'female') score += 40;
    if ('${voice['gender']}'.toLowerCase() == 'male') score -= 400;
    if (RegExp(
      'premium|enhanced|natural',
    ).hasMatch('$low ${voice['quality']}')) {
      score += 60;
    }
    ranked.add((
      score,
      {
        'name': name,
        'locale': voice['locale'].toString(),
        if (voice['identifier'] != null)
          'identifier': voice['identifier'].toString(),
      },
    ));
  }
  ranked.sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final (_, voice) in ranked) voice];
}
