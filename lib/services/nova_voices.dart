import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Something as it should be spoken: the words, in the script and accent of
/// [lang]. Hindi arrives in its own script, because an English voice reading
/// "khatam hai" is what makes an assistant sound like a machine.
class NovaSpeech {
  const NovaSpeech(
    this.text,
    this.lang, {
    this.same = false,
    this.parts = const [],
  });

  /// Several lines, said one after the other. Each can be [same] or not.
  NovaSpeech.all(List<NovaSpeech> lines)
    : this(
        lines.map((line) => line.text).join(' '),
        lines.isEmpty ? 'en-IN' : lines.first.lang,
        parts: lines,
      );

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

  /// These words are the same in every shop, like a question of the setup talk.
  /// The server makes them once for everybody, and the device keeps them. Never
  /// for a line with a name or a sum of the shop in it.
  final bool same;
  final List<NovaSpeech> parts;

  /// What is asked for one by one.
  List<NovaSpeech> get lines => parts.isEmpty ? [this] : parts;

  Map<String, dynamic> toJson() => {
    'text': text,
    'lang': lang,
    if (same) 'same': true,
  };
}

/// Whether [words] are Hindi, in its own letters or in English ones.
bool isHindi(String words) =>
    RegExp(r'[\u0900-\u097F]').hasMatch(words) || _has(onlyInHindi, words);

/// Whether what the app says by itself about [said] is to be in Hindi. The server
/// has not seen the line yet, or never will. One that could be either, like
/// "reports", stays in the language of the talk, which was Hindi [before] or not.
bool answersInHindi(String? said, {required bool before}) {
  if (said == null) return before;
  return isHindi(said) || before && !_has(_onlyInEnglish, said);
}

bool _has(Set<String> list, String words) {
  final all = RegExp('[A-Za-z]+').allMatches(words).map((m) => m[0]!);
  return all.indexed.any((it) {
    final (n, word) = it;
    // A capital further on is a name: "remind Abhi", "orders from Gaya".
    final name = n > 0 && word[0] != word[0].toLowerCase();
    return !name && list.contains(word.toLowerCase());
  });
}

/// Common words that are no English ones, unlike "the", "to", "me" and "is". The
/// server has the same list (`language.py`).
@visibleForTesting
final Set<String> onlyInHindi =
    ('kya hai hain ho hun hoon kitna kitne kitni dikhao dikha dikhaiye '
            'batao bata bataiye karo karna karni kijiye chahiye mera meri mere '
            'mujhe nahi nahin haan han theek thik accha acha kaise kaisa kaisi '
            'kahan kaha kidhar milegi milega milenge kyun kyu matlab abhi '
            'jaldi thoda zyada jyada kam bhai yaar namaste namaskar shukriya '
            'dhanyavad alvida samajh madad saman maal dukaan dukan bikri '
            'munafa khatam baki baaki saara apna apni daalo dalo badhao ghatao '
            'nikalo wala wali wale ji mein aur ka ki ko kar kis kaun kaunsa '
            'kab daal dal nikal nikaal nikaalo mangwa mangwao mangwana manga '
            'jod badha chadha hata ghata gaya gaye gayi aaya aaye bik bika '
            'bech becha doodh cheeni chini namak chawal makhan dahi tel bacha '
            'bachi rehne chhodo galat sahi bilkul ruko arre bees tees pachaas '
            'chalis paanch teen chaar saat aath nau sau dedh dhai darjan ek '
            'paisa udhaar udhar kaunsi doosra pehla ne diya diye liya liye '
            'lena dena rakh rakho mangao yaad dila dilao kal aaj parso mila '
            'mili tha thi rupaye sabse paas kharch hisaab bhejo bhej kuch bhi '
            'phir raha rahi bolo sunao suno zara jara bana banao badal badlo '
            'khol kholo likh likho hatao jodo laga lagao kardo rahe hua hui '
            'kise kiska kiski kiske kisse bache samaan saamaan hisab paise aap '
            'aapka ke kyon sab')
        .split(' ')
        .toSet();

final Set<String> _onlyInEnglish =
    ('the is are was a an i me my we our you your it its this that what who how '
            'which when where why of for from to and with show open tell give '
            'make please did does have has can will')
        .split(' ')
        .toSet();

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
