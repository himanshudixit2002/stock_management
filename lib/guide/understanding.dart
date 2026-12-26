import 'dart:math' as math;

import '../config/feature_visibility.dart';
import '../config/need_guides.dart';
import '../config/settings_catalog.dart';
import 'guide.dart';
import 'guide_book.dart';
import 'guide_words.dart';
import 'more_phrases.dart';
import 'phrases.dart';

/// What somebody wants of him.
enum Wants {
  /// Where something is, or how it is done. His work.
  way,

  /// A number, or what is what in the shop. Nova knows that.
  tell,

  /// That it be done for them. Nova may, he may not.
  doIt,
}

/// What he made of a sentence.
class Understood {
  const Understood(this.topics, {required this.sure, required this.wants});

  /// Best first, three at most. Empty: he does not know.
  final List<Topic> topics;

  /// He may walk off without asking.
  final bool sure;
  final Wants wants;
}

/// The names in this shop. "Rin" is something they sell, and "Gupta" brings goods:
/// then he knows what a word means that is in no sentence of his.
class ShopNames {
  ShopNames({
    Iterable<String> customers = const [],
    Iterable<String> suppliers = const [],
    Iterable<String> goods = const [],
  }) {
    for (final (kind, names) in [
      ('customer', customers),
      ('supplier', suppliers),
      ('item', goods),
    ]) {
      for (final word in _Index._wordsOf(names.join(' ')).toSet()) {
        if (word.length < 3 || _general.contains(word)) continue;
        final soft = _Index._soften(word);
        // Somebody who buys, and somebody who brings: it says neither.
        final other = _kinds[soft];
        _kinds[soft] = other == null || other == kind ? kind : '';
      }
    }
  }

  final Map<String, String> _kinds = {};

  /// Half of all shops are called so.
  static const _general = {
    'trader', 'traders', 'store', 'stores', 'general', 'mart', 'kirana', //
    'enterprise', 'enterprises', 'bhandar', 'sons', 'brothers', 'and', 'the',
    'pvt', 'ltd', 'limited', 'private', 'shree', 'shri', 'sri', 'new', 'old',
  };

  /// "customer", "supplier" or "item". Null when nobody and nothing is called so.
  String? _kindOf(String soft) => switch (_kinds[soft]) {
    null || '' => null,
    final kind => kind,
  };
}

/// Finds the topic for what somebody says, in English, Hinglish or Hindi. On the
/// phone, without the internet and for nothing.
///
/// It compares the words, and parts of words, with sentences whose topic is known,
/// and with groups of words that mean the same. That is no real understanding, so
/// it is careful: [Understood.sure] only when the first is far ahead of the second, or
/// when it is a sentence he knows, almost word for word. And when he knows most of
/// the words: in "chai pilao" one word is that of the expenses, and it is no wish of
/// that kind.
abstract final class Understanding {
  /// So far ahead must the first one be, and so much must it have in common.
  static const _ahead = 1.4, _close = .75;

  /// So like a known sentence that it is the same one, and like no other.
  static const _same = .9, _noOther = 1.1;

  /// Words of the topic there must be in it, and their part of all that say something.
  static const _knownWords = 2, _knownPart = .5;

  /// Less than this in common is chance.
  static const _least = .35;

  static Understood of(String said, {ShopNames? names}) {
    final wants = _wants(said);
    final named = _names[_plain(said)];
    if (named != null) {
      return Understood([named], sure: true, wants: wants);
    }
    // Longer than anybody would say it. The beginning has it, or nothing has.
    var heard = said.length > 300 ? said.substring(0, 300) : said;
    if (names != null) heard = _Index.instance.withKinds(heard, names);
    final ranked = _Index.instance.rank(heard);
    final good = [
      for (final (topic, score, _) in ranked)
        // How much was sold stands on a page. A switch has no numbers, so it has to
        // be the very thing they mean.
        if (score >= _least &&
            (wants != Wants.tell ||
                topic.setting == null ||
                identical(topic, ranked.first.$1)))
          (topic, score),
    ];
    if (good.isEmpty) return Understood(const [], sure: false, wants: wants);
    final (best, first, near) = ranked.first;
    final (_, second, nextNear) = ranked.elementAtOrNull(1) ?? (null, 0.0, 0.0);
    bool isIt() {
      if (!identical(good.first.$1, best)) return false;
      // Word for word. The name of a customer alone is not "Customers".
      if (near > .999 && nextNear <= .999 && heard == said) return true;
      final (known, all) = _Index.instance.knows(heard, best);
      return known >= _knownWords &&
          known >= all * _knownPart &&
          (first >= _close && first >= second * _ahead ||
              near >= _same && near >= nextNear * _noOther);
    }

    return Understood(
      [for (final (topic, _) in good.take(3)) topic],
      sure: isIt(),
      wants: wants,
    );
  }

  /// A little of what has to be done once, before the first answer. All of it in one
  /// go, and a cheap phone would stand still for half a second, while somebody types.
  /// True as long as there is more to do.
  static bool getReady() {
    final watch = Stopwatch()..start();
    while (watch.elapsedMilliseconds < 4) {
      if (!_Index.instance.goOn()) return false;
    }
    return true;
  }

  /// The language somebody speaks, when the small words give it away. "Stock report"
  /// may be either: null.
  static GuideTongue? tongueOf(String said) {
    if (RegExp(r'[\u0900-\u097f]').hasMatch(said)) return GuideTongue.hindi;
    final words = _Index._wordsOf(said).toList();
    final hindi = words.where(_hindi.contains).length;
    final english = words.where(_english.contains).length;
    if (hindi == 0 && english == 0) return null;
    return hindi >= english ? GuideTongue.hindi : GuideTongue.english;
  }

  /// Not those that are words of the other language as well: "to", "is", "main".
  static final Set<String> _hindi =
      'hai hain ka ki ke ko se mein mera meri mere mujhe hum humein humare apna '
              'apni apne aap kya kyun kyon kaise kaisa kaisi kahan kaha kidhar kab '
              'kaun kaunsa konsa kitna kitne kitni nahi nahin aaya aayi aaye gaya '
              'gayi gaye karna karni karne karo karu karun kare karein raha rahi '
              'rahe hua hui hue ho chahiye wala wali wale aur bhi toh yeh ye woh wo '
              'isko usko iska uska jab agar lekin dena dene dijiye lena lene '
              'dikhao dikhaiye batao bataiye bhejna bhejo banao banani banaye '
              'daalna dalna daalu dalu daalo dukaan dukan maal saaman samaan saman '
              'paisa paise udhaar udhar bikri galat khatam toot toota naya nayi '
              'naye khareed becha bechna ginti grahak thoda zyada jyada sab kuch '
              'koi hoon thi tha ne diya diye liya liye kaam chhod wapas bahut jaldi'
          .split(' ')
          .toSet();
  static final Set<String> _english =
      'the an are was were my i we you your it this that what where when why how '
              'who which does did can could should would of in for from with and '
              'not want need'
          .split(' ')
          .toSet();

  static final RegExp _how = RegExp(
    r'\b(how (do|to|can|does|should)|where|kaise|kaisey|kese|kahan|kaha|kidhar|'
    r'set|setup|change|badal\w*|lagana|karna|karni|daalna|dalna|likhna|jodna)\b|'
    'कैसे|कहाँ|कहां|करना|बदल',
    caseSensitive: false,
  );
  static final RegExp _tell = RegExp(
    r'\b(how (much|many)|kitn[aei]|which (item|product|customer)\w*|'
    r'kaun ?sa|kaun ?si|konsa|total|what is my|show me the (sale|profit)\w*)\b|'
    'कितन|कौन सा|कौन सी',
    caseSensitive: false,
  );
  static final RegExp _do = RegExp(
    r'\b((kar|bhej|bana|laga|jod|likh|hata|badha) ?(do|dijiye|dena)|'
    r'remind \w+|add \d+|send (it|a reminder)|do it for me)\b|'
    'कर दो|भेज दो|बना दो|जोड़ दो',
    caseSensitive: false,
  );

  static Wants _wants(String said) {
    if (_how.hasMatch(said)) return Wants.way;
    if (_tell.hasMatch(said)) return Wants.tell;
    if (_do.hasMatch(said)) return Wants.doIt;
    return Wants.way;
  }

  static String _plain(String text) => text
      .toLowerCase()
      .replaceAll('&', ' and ')
      .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Whole names, new and old. Two pages that share one are left out of it.
  static final Map<String, Topic> _names = () {
    final found = <String, Topic?>{};
    void add(String name, Topic topic) {
      final plain = _plain(name);
      if (plain.isEmpty) return;
      found[plain] = found.containsKey(plain) && found[plain]?.id != topic.id
          ? null
          : topic;
    }

    for (final topic in GuideBook.all) {
      add(topic.name, topic);
      add(topic.called(GuideTongue.hindi), topic);
      for (final old in oldNames[topic.id] ?? const <String>[]) {
        add(old, topic);
      }
    }
    for (final id in smallTalk) {
      for (final said in morePhrases[id]!.split('|')) {
        add(said, GuideBook.byId(id)!);
      }
    }
    // A row in Settings that leads to a page has a name of its own.
    for (final leaf in SettingsCatalog.leaves) {
      if (GuideBook.ofSetting(leaf.id) case final topic?) {
        add(leaf.title, topic);
      }
    }
    return {for (final MapEntry(:key, :value) in found.entries) key: ?value};
  }();
}

/// The known sentences, taken to pieces.
class _Index {
  _Index._();

  static final _Index instance = _Index._();

  /// Piece by piece, as often as [goOn] is called.
  late final Iterator<void> _work = _build().iterator;

  /// False when all is done.
  bool goOn() => _work.moveNext();

  void _finish() {
    while (goOn()) {}
  }

  Iterable<void> _build() sync* {
    void add(Topic topic, String text) {
      if (text.trim().isEmpty) return;
      _docs.add((topic, _pieces(text)));
    }

    for (final topic in GuideBook.all) {
      if (smallTalk.contains(topic.id)) continue;
      for (final said in [
        ...?phrases[topic.id],
        ...?morePhrases[topic.id]?.split('|'),
      ]) {
        add(topic, said);
      }
      add(topic, '${topic.name} ${topic.what.en}');
      add(topic, topic.what.hi);
      if (topic.feature case final feature?) {
        add(topic, FeatureVisibility.otherNamesOf(feature.id));
      }
      if (topic.setting case final leaf?) {
        add(topic, [...leaf.keywords, leaf.group ?? ''].join(' '));
      }
      if (topic.needId case final need?) {
        add(topic, NeedGuide.of(need).words.join(' '));
      }
      yield null;
    }
    for (final (_, pieces) in _docs) {
      for (final piece in pieces.keys) {
        _seenIn[piece] = (_seenIn[piece] ?? 0) + 1;
      }
    }
    yield null;
    for (final (i, (topic, pieces)) in _docs.indexed) {
      if (i % 20 == 0) yield null;
      final middle = _middle.putIfAbsent(topic.id, () => {});
      _weigh(pieces).forEach((piece, weight) {
        (_where[piece] ??= []).add((i, weight));
        middle[piece] = (middle[piece] ?? 0) + weight;
      });
    }
    _middle.forEach((id, m) {
      _length[id] = math.sqrt(m.values.fold(0, (a, x) => a + x * x));
    });
  }

  final List<(Topic, Map<String, double>)> _docs = [];
  final Map<String, int> _seenIn = {};
  final Map<String, List<(int, double)>> _where = {};

  /// All sentences of a topic together.
  final Map<String, Map<String, double>> _middle = {};
  final Map<String, double> _length = {};

  /// How close [said] is to each topic, and to the nearest sentence of it. Best first.
  List<(Topic, double, double)> rank(String said) {
    _finish();
    final asked = _weigh(_pieces(said));
    final score = <int, double>{};
    asked.forEach((piece, x) {
      for (final (i, y) in _where[piece] ?? const <(int, double)>[]) {
        score[i] = (score[i] ?? 0) + x * y;
      }
    });
    final by = <Topic, List<double>>{};
    score.forEach((i, x) => (by[_docs[i].$1] ??= []).add(x));
    final ranked = <(Topic, double, double)>[];
    by.forEach((topic, near) {
      near.sort((a, b) => b.compareTo(a));
      final middle = _middle[topic.id]!;
      var common = 0.0;
      asked.forEach((piece, x) => common += x * (middle[piece] ?? 0));
      ranked.add((
        topic,
        near.first +
            (near.length > 1 ? near[1] * .5 : 0) +
            (near.length > 2 ? near[2] * .3 : 0) +
            common / _length[topic.id]!,
        near.first,
      ));
    });
    return ranked..sort((a, b) => b.$2.compareTo(a.$2));
  }

  /// [said] with "customer", "supplier" or "item" in the place of a name of this shop.
  /// Not when he knows the word anyway: "chai" is also a small expense.
  String withKinds(String said, ShopNames names) {
    _finish();
    final had = <String>{};
    return [
      for (final piece in said.split(RegExp(r'\s+')))
        switch (_wordsOf(piece).firstOrNull) {
          null => piece,
          final word => switch (_kindIn(word, names)) {
            null => piece,
            // "Cafe Aroma" is one customer.
            final kind => had.add(kind) ? kind : '',
          },
        },
    ].join(' ');
  }

  String? _kindIn(String word, ShopNames names) {
    final soft = _soften(word);
    return _empty.contains(word) ||
            _ideas.containsKey(soft) ||
            _seenIn.containsKey('w:$soft')
        ? null
        : names._kindOf(soft);
  }

  /// How many words of [said] belong to [topic], and how many say something at all.
  (int, int) knows(String said, Topic topic) {
    final middle = _middle[topic.id]!;
    var known = 0, all = 0;
    for (final word in _wordsOf(said)) {
      if (_empty.contains(word)) continue;
      all++;
      final soft = _soften(word);
      if (middle.containsKey('w:$soft') ||
          (_ideas[soft] ?? const {}).any((i) => middle.containsKey('i:$i'))) {
        known++;
      }
    }
    return (known, all);
  }

  /// Rare pieces say more than common ones.
  Map<String, double> _weigh(Map<String, double> pieces) {
    final out = <String, double>{};
    var sum = 0.0;
    pieces.forEach((piece, count) {
      final often = count >= 1 ? 1 + math.log(count) : count;
      final x =
          often * math.log((_docs.length + 1) / ((_seenIn[piece] ?? 0) + .5));
      out[piece] = x;
      sum += x * x;
    });
    final length = math.sqrt(sum);
    if (length > 0) out.updateAll((_, x) => x / length);
    return out;
  }

  // -------------------------------------------------------------- to pieces

  static Map<String, double> _pieces(String text) {
    final out = <String, double>{};
    void add(String piece, double n) => out[piece] = (out[piece] ?? 0) + n;
    final meant = {
      for (final (idea, how) in _between)
        if (how.hasMatch(text)) idea,
    };
    for (final word in _wordsOf(text)) {
      final soft = _soften(word);
      meant.addAll(_ideas[soft] ?? const []);
      if (_empty.contains(word)) continue;
      final m = _weak.contains(soft) ? .5 : 1.0;
      add('w:$soft', 3 * m);
      final letters = '<$soft>'.runes.map(String.fromCharCode).toList();
      for (final n in const [3, 4]) {
        for (var i = 0; i + n <= letters.length; i++) {
          add(letters.sublist(i, i + n).join(), .6 * m);
        }
      }
    }
    final all = meant.toList()..sort();
    for (final (i, idea) in all.indexed) {
      add('i:$idea', 7);
      for (final other in all.skip(i + 1)) {
        add('p:$idea+$other', 7);
      }
    }
    return out;
  }

  /// Who gives to whom: "Raju ne diya" is money for the shop, "Raju ko diya" is
  /// udhaar. And whether it comes later. The small words that make the difference say
  /// nothing by themselves.
  static final List<(String, RegExp)> _between = [
    (
      'GAVEME',
      RegExp(
        r'\bne\b.*\b(diya|diye|di|chuka\w*|lauta\w*|wapas|vapas)\b|'
        r'\b(paid|gave|pays|gives|given) (me|us)\b|\bpaid (his|her|their)\b|'
        'ने .*(दिय|दिए|चुका|लौटा|वापस)',
        caseSensitive: false,
      ),
    ),
    (
      'GIVETO',
      RegExp(
        r'\bko\b.*\b(diya|diye|di|dena|deni|dene|de|bhej\w*|lauta\w*|wapas|'
        r'chuka\w*)\b|\bi (have )?(paid|pay|gave|give)\b|'
        r'\b(pay|back to|give .* to|paid) (the|my|a)\b|'
        'को .*(दे|दिय|भेज|लौटा|वापस|चुका)',
        caseSensitive: false,
      ),
    ),
    (
      'LATER',
      RegExp(
        r'\b(later|tomorrow|next (week|month)|baad (mein|me)|agle \w+|kal de\w*|'
        r'(mahine|month) ke? (end|aakhir)\w*)\b|'
        'बाद में|कल दे|अगले|आखिर में',
        caseSensitive: false,
      ),
    ),
  ];

  static final _strange = RegExp(
    r'[^\p{L}\p{N}_\s\u0900-\u097f]',
    unicode: true,
  );
  static final _figures = RegExp(r'\p{Nd}+', unicode: true);
  static final _long = RegExp(r'(.)\1{2,}', unicode: true);
  static final _double = RegExp(r'(.)\1', unicode: true);

  static Iterable<String> _wordsOf(String text) => text
      .toLowerCase()
      // Every shop has it, and it is no list from a computer.
      .replaceAll('surf excel', 'surf')
      .replaceAll(_strange, ' ')
      .replaceAll(_figures, ' ')
      .replaceAllMapped(_long, (m) => '${m[1]}${m[1]}')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty);

  /// One Hindi word is written in many ways: maal, mal; wapas, vapas.
  static String _soften(String word) {
    var w = word;
    for (final (a, b) in const [
      ('aa', 'a'), ('ee', 'i'), ('oo', 'u'), ('ou', 'u'), ('v', 'w'), //
      ('z', 'j'), ('ph', 'f'), ('sh', 's'), ('th', 't'), ('dh', 'd'),
      ('kh', 'k'), ('gh', 'g'), ('bh', 'b'), ('ck', 'k'),
    ]) {
      w = w.replaceAll(a, b);
    }
    return w.replaceAllMapped(_double, (m) => m[1]!);
  }

  static final Map<String, Set<String>> _ideas = () {
    final out = <String, Set<String>>{};
    ideas.forEach((idea, words) {
      for (final word in words.split(' ')) {
        final soft = _soften(_wordsOf(word).join(' '));
        if (soft.isNotEmpty) (out[soft] ??= {}).add(idea);
      }
    });
    return out;
  }();

  /// Words that say nothing by themselves.
  static final Set<String> _empty =
      'i my me the a an to in on of is it and for that this was are be do how '
              'can you we from with hai h he ka ki ke ko se me mein ye yeh wo '
              'woh ho hain tha thi kya kaise karna karo kar do ek bhi toh na '
              'mujhe mera meri है का की के को से में ये यह वो हो हैं था थी क्या '
              'कैसे करना करो कर दो एक भी तो मुझे मेरा मेरी और'
          .split(' ')
          .toSet();

  /// Words that say little.
  static final Set<String> _weak =
      'today yesterday now new old want need please help some one this put get '
              'make see show app shop aaj kal abhi naya nayi naye purana '
              'chahiye karni raha rahi rahe gaya gayi gaye diya liya wala wali '
              'wale dukaan dukan bhai sir ji aap hum aur par pe se tak sab '
              'kuch आज कल अभी नया नई नए चाहिए रहा रही रहे गया गई गए दिया लिया '
              'वाला वाली वाले दुकान सब कुछ पर'
          .split(' ')
          .map(_soften)
          .toSet();
}
