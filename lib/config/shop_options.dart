/// Everything about the app a shop can choose, as one list.
///
/// Settings used to know only where a setting is, so the only way to change one
/// was to find its screen. Here each one also has the question it answers, how
/// to read and save it, and what people call it. The setup talk asks from this
/// list, Nova changes settings from it, and the assistant's server may only
/// pick from it (`rag_backend/setup_vocab.json` holds the same ids).
///
/// `shop_options_test.dart` fails when a bill setting, a need, an alert or a
/// Home section has no entry here, so a new one cannot be forgotten.
library;

import 'package:flutter/material.dart';

import '../models/billing_settings_model.dart';
import '../providers/home_customization_provider.dart';
import '../providers/theme_provider.dart';
import '../services/local_notification_service.dart';
import '../services/notification_engine.dart';
import '../services/notification_prefs.dart';
import '../services/shop_scan/spoken_value.dart';
import '../services/shop_settings.dart';
import '../utils/currency.dart';
import '../utils/gst_helpers.dart';
import '../utils/upi_payment_helper.dart';
import 'business_needs.dart';
import 'need_guides.dart';
import 'permissions.dart';
import 'routes.dart';
import 'shop_type_presets.dart';

/// The parts setup is done in. Each is a minute or two, and any can wait.
enum SetupPart {
  shop('Your shop', 'Name, phone and address', Icons.storefront_rounded),
  selling(
    'Selling',
    'Counter, credit, orders and discounts',
    Icons.point_of_sale_rounded,
  ),
  bills(
    'Your bills',
    'GST, UPI and what is printed',
    Icons.receipt_long_rounded,
  ),
  stock(
    'Products and stock',
    'Units, places, expiry and barcodes',
    Icons.inventory_2_rounded,
  ),
  buying(
    'Buying and making',
    'Suppliers, repairs and making things',
    Icons.local_shipping_rounded,
  ),
  money(
    'Money and reports',
    'Profit, expenses and commission',
    Icons.currency_rupee_rounded,
  ),
  phone(
    'Look and alerts',
    'Word size, colours and alerts',
    Icons.palette_rounded,
  ),
  helpers(
    'Your helpers',
    'Who works with you and what they see',
    Icons.groups_rounded,
  ),
  products(
    'Add your products',
    'By video, photo, Excel or typing',
    Icons.add_shopping_cart_rounded,
  );

  const SetupPart(this.title, this.subtitle, this.icon);
  final String title;
  final String subtitle;
  final IconData icon;
}

/// The moving picture shown with an option. A need shows its own.
enum OptionPicture {
  none,

  /// The shop's real next bill, changing as it is set up.
  bill,
  lowStock,
  units,
  places,
  categories,
  alerts,
  textSize,
  theme,
  hideAmounts,
  helpers,
  addProducts,
  discount,
  creditDays,
  roundOff,
}

/// What came of reading what somebody typed: a [value], or what is wrong.
class OptionRead {
  const OptionRead(this.value) : problem = null;
  const OptionRead.wrong(String this.problem) : value = null;
  const OptionRead.nothing() : value = null, problem = null;

  final Object? value;
  final String? problem;

  bool get isAnswer => value != null;
}

/// One thing that can be set.
sealed class ShopOption {
  const ShopOption({
    required this.id,
    required this.part,
    required this.title,
    required this.ask,
    required this.icon,
    this.why = '',
    this.words = const [],
    this.asked = true,
    this.onThisPhone = false,
    this.picture = OptionPicture.none,
    this.need,
    this.when,
    this.covers = const [],
    this.isPrivate = false,
    this.none = '',
    this.noneShown = 'None',
    this.noneTurnsOff,
    this.canGoBack = true,
  });

  /// Stable: saved with the shop as answered, and known to the server.
  final String id;
  final SetupPart part;

  /// A few words, for a row: "Usual GST".
  final String title;

  /// The same as a question from Nova: "How much GST do most items have?".
  final String ask;

  /// What it changes for the shop, in one short sentence.
  final String why;
  final IconData icon;

  /// What people call it when they ask for it. Lower case.
  final List<String> words;

  /// Asked in the talk. The rest are listed at the end of their part, for the
  /// few who want them.
  final bool asked;

  /// Kept on this phone only, not for everyone who works here.
  final bool onThisPhone;
  final OptionPicture picture;

  /// The [BusinessNeeds] id it belongs to: with no GST there is no GST rate.
  /// Asking to change it asks for the need as well.
  final String? need;

  /// Anything else that decides whether it means something here.
  final bool Function(ShopSettings s)? when;

  /// Keys of the bill settings this one writes; see the test.
  final List<String> covers;

  /// Never sent to the assistant's server: a bank account, a UPI ID.
  final bool isPrivate;

  /// What to press for a shop that has none of it: "I do not use UPI". That is
  /// an answer too, and it is not asked again. Empty when there has to be one.
  final String none;

  /// What stands in its place from then on.
  final String noneShown;

  /// The need that makes no sense without it: no GST number, no GST.
  final String? noneTurnsOff;

  /// False for a bill number, which may only ever go up.
  final bool canGoBack;

  bool applies(ShopSettings s) => (need == null || s.hasNeed(need!)) && fits(s);

  /// As [applies], once its need is on.
  bool fits(ShopSettings s) => when?.call(s) ?? true;

  /// What it is set to now, or null when nobody has said.
  Object? value(ShopSettings s);

  /// [value] in words, or empty when there is none.
  String say(Object? value, ShopSettings s);

  /// What it is set to now, in words.
  String shown(ShopSettings s) => say(value(s), s);

  /// Whether it plainly has an answer already, so nobody need be asked. A
  /// switch at its default is not an answer; a name that is filled in is.
  bool isSet(ShopSettings s) => false;

  /// Reads [text] as an answer to [ask].
  OptionRead read(String text, ShopSettings s);

  Future<bool> save(ShopSettings s, Object value);
}

const _yesNoWords = {
  'yes': true, 'on': true, 'true': true, 'haan': true, 'ha': true, //
  'no': false, 'off': false, 'false': false, 'nahi': false, 'nahin': false,
};

/// On or off.
class SwitchOption extends ShopOption {
  const SwitchOption({
    required super.id,
    required super.part,
    required super.title,
    required super.ask,
    required super.icon,
    required this.get,
    required this.set,
    super.why,
    super.words,
    super.asked,
    super.onThisPhone,
    super.picture,
    super.need,
    super.when,
    super.covers,
    this.yes = 'Yes',
    this.no = 'No',
  });

  final bool Function(ShopSettings s) get;
  final Future<bool> Function(ShopSettings s, bool on) set;

  /// The two answers, when plain yes and no would leave a doubt.
  final String yes;
  final String no;

  @override
  Object? value(ShopSettings s) => get(s);

  @override
  String say(Object? value, ShopSettings s) => switch (value) {
    true => yes == 'Yes' ? 'On' : yes,
    false => no == 'No' ? 'Off' : no,
    _ => '',
  };

  @override
  OptionRead read(String text, ShopSettings s) {
    // "Yes sell it" is the button that says "Yes, sell it".
    String bare(String t) =>
        t.toLowerCase().replaceAll(RegExp(r'[,.!]'), '').trim();
    final said = bare(text);
    if (said == bare(yes)) return const OptionRead(true);
    if (said == bare(no)) return const OptionRead(false);
    final value = _yesNoWords[said];
    return value == null ? const OptionRead.nothing() : OptionRead(value);
  }

  @override
  Future<bool> save(ShopSettings s, Object value) => set(s, value == true);
}

/// Something the business does, and every screen that comes with it.
class NeedOption extends SwitchOption {
  NeedOption(this.does, {required super.part})
    : guide = NeedGuide.of(does.id),
      super(
        id: does.id,
        title: does.title,
        ask: does.question,
        icon: does.icon,
        why: NeedGuide.of(does.id).what,
        words: NeedGuide.of(does.id).words,
        when: (s) => does.features.any(
          (id) => s.visibility.plan?.allowsFeature(id) ?? true,
        ),
        get: (s) => s.hasNeed(does.id),
        set: (s, on) => s.needs.set(does.id, on),
      );

  final BusinessNeed does;
  final NeedGuide guide;

  /// On is an answer. Off may only mean that nobody has been asked.
  @override
  bool isSet(ShopSettings s) => get(s);
}

/// One of a few.
class ChoiceOption extends ShopOption {
  const ChoiceOption({
    required super.id,
    required super.part,
    required super.title,
    required super.ask,
    required super.icon,
    required this.choices,
    required this.get,
    required this.set,
    super.why,
    super.words,
    super.asked,
    super.onThisPhone,
    super.picture,
    super.need,
    super.when,
    super.covers,
    this.settled,
    this.typed,
    this.forNo,
    this.also = const {},
    this.clear,
    this.other,
    this.otherHint = '',
    this.unit = '',
    this.long = false,
  });

  /// The answers to pick from, by the value they save.
  final Map<Object, String> choices;
  final Object? Function(ShopSettings s) get;
  final Future<bool> Function(ShopSettings s, Object value) set;
  final bool Function(ShopSettings s)? settled;

  /// Looks at a typed number first, for one that means something else to whoever
  /// typed it than it does among [choices].
  final OptionRead? Function(num number)? typed;

  /// What a plain no means, when it does not mean "not now".
  final Object? forNo;

  /// Other words people have for a choice, in small letters.
  final Map<Object, List<String>> also;

  /// The choice that [said] is a name of, and nothing but a name.
  Object? named(String said) => also.entries
      .where((e) => e.value.contains(said))
      .map((e) => e.key)
      .firstOrNull;

  /// Goes back to nobody having chosen, for one that starts that way.
  final Future<bool> Function(ShopSettings s)? clear;

  /// Reads a number that is not among [choices]. Null when only those will do.
  final OptionRead Function(num number)? other;
  final String otherHint;

  /// Said after a number that is not among [choices]: "%", " days".
  final String unit;

  /// Too many to show side by side: picked from a list.
  final bool long;

  @override
  Object? value(ShopSettings s) => get(s);

  @override
  String say(Object? value, ShopSettings s) => switch (value) {
    null => '',
    // "1 day", and "2 days".
    final num n when choices[value] == null =>
      '${plain(n)}${n == 1 && unit.endsWith('s') ? unit.substring(0, unit.length - 1) : unit}',
    _ => choices[value] ?? '$value',
  };

  @override
  bool isSet(ShopSettings s) => settled?.call(s) ?? false;

  @override
  OptionRead read(String text, ShopSettings s) {
    final said = latinDigits(text.trim().toLowerCase());
    if (said.isEmpty) return const OptionRead.nothing();
    for (final MapEntry(:key, :value) in choices.entries) {
      if (value.toLowerCase() == said) return OptionRead(key);
    }
    final counts = other != null || choices.keys.every((k) => k is num);
    final written = numberIn(said) ?? (counts ? _spoken(said) : null);
    if (written != null) {
      if (_isOfOtherKind(said)) return OptionRead.wrong(_askAgain);
      final number = written * _timesUnit(said);
      if (typed?.call(number) case final read?) return read;
      for (final key in choices.keys) {
        if (key is num && key == number) return OptionRead(key);
      }
      if (other case final other?) return other(number);
      return counts
          ? OptionRead.wrong('Choose ${_inWords(choices.keys)}.')
          : const OptionRead.nothing();
    }
    // "Not dark" names what it does not want.
    if (RegExp(
      r"\b(?:not|no|nahi|nahin|nhi|mat|dont|don't)\b|नहीं|मत",
    ).hasMatch(said)) {
      return const OptionRead.nothing();
    }
    // "dark please", "maharashtra state". Of "big" and "very big" it is the
    // longer one that was said.
    final hits = [
      for (final MapEntry(:key, :value) in choices.entries)
        for (final word in [value.toLowerCase(), ...?also[key]])
          if (_hasPhrase(said, word)) (word, key),
    ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
    return hits.isNotEmpty &&
            hits.every(
              (h) => h.$2 == hits.first.$2 || hits.first.$1.contains(h.$1),
            )
        ? OptionRead(hits.first.$2)
        : const OptionRead.nothing();
  }

  @override
  Future<bool> save(ShopSettings s, Object value) => set(s, value);

  /// What a number is counted in when it is not [unit] itself: a month of
  /// credit is 30 days, and was once saved as 1. The first such word behind the
  /// number is the one: "30 days, month end" is 30 days.
  num _timesUnit(String said) {
    final digits = RegExp(r'\d').allMatches(said);
    final behind = digits.isEmpty ? said : said.substring(digits.last.end);
    num times = 1;
    var at = behind.length;
    for (final (words, n) in _countedIn[unit] ?? const <(RegExp, num)>[]) {
      final here = words.firstMatch(behind)?.start ?? at;
      if (here < at) (at, times) = (here, n);
    }
    return times;
  }

  static final _countedIn = <String, List<(RegExp, num)>>{
    ' days': [
      (RegExp(r'\b(?:days?|din)\b|दिन'), 1),
      (RegExp(r'\b(?:weeks?|haft[ae]y?|haft[ao]n)\b|हफ्त|हफ़्त|सप्ताह'), 7),
      (RegExp(r'\b(?:months?|mahi+n[aeo]n?|mahee?n[aeo]n?)\b|महीन|माह'), 30),
      (RegExp(r'\b(?:years?|saal)\b|साल'), 365),
    ],
    ' left': [
      (RegExp(r'\b(?:pieces?|pcs)\b'), 1),
      (RegExp(r'\b(?:dozens?|dar[jz]an)\b|दर्जन'), 12),
    ],
  };

  /// "7, 14 or 30".
  static String _inWords(Iterable<Object> numbers) {
    final all = [for (final n in numbers) plain(n as num)];
    return '${all.take(all.length - 1).join(', ')} or ${all.last}';
  }

  /// "Pandrah din" as 15, "ek mahina" as 1. Only from a line that is a number
  /// with its unit and nothing more, never from a sentence with one in it.
  static num? _spoken(String said) {
    if (RegExp(r'\d').hasMatch(said)) return null;
    final words = said.replaceAll(_unitWords, ' ').trim();
    if (words.isEmpty || words.split(RegExp(r'\s+')).length > 3) return null;
    final heard = readSpoken(words, asking: SpokenField.count);
    return heard.countSure && heard.counts.isEmpty ? heard.count : null;
  }

  static final _unitWords = RegExp(
    r'\b(?:days?|din|weeks?|haft[ae]y?|haft[ao]n|months?|mahi+n[aeo]n?|'
    r'mahee?n[aeo]n?|years?|saal|per ?cent|pratishat|fisadi|left|pieces?|pcs|'
    r'dozens?|dar[jz]an|only|sirf)\b|दिन|हफ्ते|हफ्ता|हफ़्ते|महीने|महीना|साल|'
    r'दर्जन|प्रतिशत|फीसदी|सिर्फ',
  );

  /// Whether the number is of something that cannot be the answer: 20 rupees is
  /// no percent.
  bool _isOfOtherKind(String said) => _others[unit]?.hasMatch(said) ?? false;

  static const _money = r'₹|\b(?:rs|rupees?|rupa?ya?e?|inr)\b|रुप';
  static final _others = <String, RegExp>{
    '%': RegExp('$_money|\\b(?:days?|din)\\b|दिन'),
    // The 5th of the month is a date, and not five days.
    ' days': RegExp(
      '$_money|%|\\b(?:percent|tarikh|tareekh|date)\\b|प्रतिशत|तारीख',
    ),
    ' left': RegExp('$_money|%|\\b(?:percent|days?|din)\\b|दिन'),
  };

  String get _askAgain => switch (unit) {
    '%' => 'Write it in percent, like 5.',
    ' days' => 'Write the number of days, like 15.',
    _ => 'Write how many pieces, like 15.',
  };

  /// The only number in [text], or null when there is none or more than one.
  static num? numberIn(String text) {
    final found = RegExp(
      r'\d+(?:\.\d+)?',
    ).allMatches(text.replaceAll(RegExp(r'(?<=\d),(?=\d)'), '')).toList();
    return found.length == 1 ? num.parse(found.single.group(0)!) : null;
  }

  static String plain(num n) =>
      n == n.roundToDouble() ? n.toStringAsFixed(0) : '$n';
}

bool _hasPhrase(String text, String phrase) => RegExp(
  '(^|[^\\p{L}\\p{N}])${RegExp.escape(phrase)}(\$|[^\\p{L}\\p{N}])',
  unicode: true,
).hasMatch(text);

/// Something typed: a name, a number, a line of words.
class TextOption extends ShopOption {
  const TextOption({
    required super.id,
    required super.part,
    required super.title,
    required super.ask,
    required super.icon,
    required this.get,
    required this.set,
    super.why,
    super.words,
    super.asked,
    super.picture,
    super.need,
    super.when,
    super.covers,
    super.isPrivate,
    super.none,
    super.noneShown,
    super.noneTurnsOff,
    super.canGoBack,
    this.hint = '',
    this.keyboard,
    this.capitals = TextCapitalization.none,
    this.max = 120,
    this.clean,
    this.check,
    this.settled,
    this.lines = 1,
  });

  final String Function(ShopSettings s) get;
  final Future<bool> Function(ShopSettings s, String text) set;
  final String hint;
  final TextInputType? keyboard;
  final TextCapitalization capitals;
  final int max;
  final int lines;

  /// Tidies what was typed before it is checked and saved.
  final String Function(String text)? clean;

  /// What is wrong with it, in words, or null.
  final String? Function(String text, ShopSettings s)? check;
  final bool Function(ShopSettings s)? settled;

  @override
  Object? value(ShopSettings s) {
    final text = get(s).trim();
    return text.isEmpty ? null : text;
  }

  @override
  String say(Object? value, ShopSettings s) => value?.toString() ?? '';

  /// Filled in, and with something that can be right: half a GST number that got
  /// in some other way is still to be asked for.
  @override
  bool isSet(ShopSettings s) {
    if (settled?.call(s) case final done?) return done;
    final text = get(s).trim();
    return text.isNotEmpty && check?.call(text, s) == null;
  }

  @override
  OptionRead read(String text, ShopSettings s) {
    final typed = text.trim();
    final tidy = clean?.call(typed) ?? typed;
    if (tidy.isEmpty) return const OptionRead.nothing();
    if (tidy.length > max) {
      return OptionRead.wrong('That is too long. Keep it under $max letters.');
    }
    final wrong = check?.call(tidy, s);
    return wrong == null ? OptionRead(tidy) : OptionRead.wrong(wrong);
  }

  @override
  Future<bool> save(ShopSettings s, Object value) => set(s, '$value');
}

/// A list of names, such as units or places. The value is a list of names to
/// add; [remove] takes one off.
class ListOption extends ShopOption {
  const ListOption({
    required super.id,
    required super.part,
    required super.title,
    required super.ask,
    required super.icon,
    required this.items,
    required this.add,
    required this.remove,
    required this.suggest,
    required this.one,
    super.why,
    super.words,
    super.asked,
    super.picture,
    super.need,
    super.when,
    super.none,
    this.settled,
    this.sameAs,
    this.mostWords = 2,
    this.capital = false,
  });

  final List<String> Function(ShopSettings s) items;
  final Future<bool> Function(ShopSettings s, List<String> names) add;
  final Future<bool> Function(ShopSettings s, String name) remove;

  /// Names that fit this kind of shop, to tap instead of typing.
  final List<String> Function(ShopSettings s) suggest;

  /// What one of them is called: "unit".
  final String one;
  final bool Function(ShopSettings s)? settled;

  /// The name on the list that [name] is another word for, or null.
  final String? Function(String name, List<String> have)? sameAs;

  /// How many words one of them has at most. "Atta chawal dal tel" is four
  /// things and not one, but only the assistant can tell them apart.
  final int mostWords;

  /// Whether a name begins with a capital letter, however it was typed. A unit
  /// such as "kg" stays as it is said.
  final bool capital;

  /// Whether [names] may be more, or something else, than they look like.
  bool isDoubtful(Iterable<Object?> names) => names.any(
    (n) => RegExp(r'[^\s&/-]+').allMatches('$n').length > mostWords,
  );

  /// [names] the way they stand on the list already: "kilo" is its kg.
  List<String> tidied(Iterable<String> names, ShopSettings s) {
    final have = items(s);
    final seen = <String>{};
    return [
      for (final name in names)
        if (sameAs?.call(name, have) ?? (capital ? _capital(name) : name)
            case final own when seen.add(own.toLowerCase()))
          own,
    ];
  }

  /// Words of somebody talking. "Sab local maal hai" names no brand, and
  /// "doodh litre me" no unit.
  static final RegExp _talking = RegExp(
    r'\b(?:hai|hain|he|hota|hote|hoti|chalta|chalti|chalte|bechta|bechte|'
    r'bechti|rakhta|rakhte|rakhti|karta|karte|karti|milta|milti|milte|aata|'
    r'aati|aate|jata|jate|lete|leta|dete|deta|dono|teeno|thoda|thodi|thode|'
    r'bhi|sirf|matlab|jaise|wagera|wagaira|wagairah|vagera|vagairah|etc|'
    r'mostly|mainly|sell|selling|is|are|nahi|nahin|nhi|kuch|kuchh|sab|sabhi|'
    r'everything|anything|kinds? of|types? of)\b|\b(?:me|mein|pe|par)$|'
    r'है|हैं|में$|भी|सब |नहीं|थोड़',
    caseSensitive: false,
  );

  @override
  Object? value(ShopSettings s) {
    final names = items(s);
    return names.isEmpty ? null : names;
  }

  @override
  String say(Object? value, ShopSettings s) {
    if (value is! List || value.isEmpty) return '';
    final names = [for (final v in value) '$v'];
    return names.length <= 4
        ? names.join(', ')
        : '${names.take(3).join(', ')} and ${names.length - 3} more';
  }

  @override
  bool isSet(ShopSettings s) => settled?.call(s) ?? items(s).isNotEmpty;

  /// "box, dozen and strip" as three names.
  @override
  OptionRead read(String text, ShopSettings s) {
    final names = namesIn(
      text.trim().replaceFirst(
        RegExp(
          r'^(?:please\s+)?(?:also\s+)?(?:add|jodo)\s+',
          caseSensitive: false,
        ),
        '',
      ),
    );
    return names.isEmpty || names.any(_talking.hasMatch)
        ? const OptionRead.nothing()
        : OptionRead(tidied(names, s));
  }

  /// "Black & Decker" is one name, and so is "Johnson and Johnson".
  static List<String> namesIn(String text) {
    final seen = <String>{};
    return [
      for (final part
          in text
              .replaceAllMapped(
                RegExp(r'\b(\w+)\s+and\s+\1\b', caseSensitive: false),
                (m) => '${m[1]} & ${m[1]}',
              )
              .split(
                RegExp(
                  r'\s*(?:[,;\n/]|\band\b|\baur\b)\s*',
                  caseSensitive: false,
                ),
              ))
        if (part.trim() case final name
            when name.isNotEmpty &&
                name.length <= 40 &&
                seen.add(name.toLowerCase()))
          name,
    ];
  }

  @override
  Future<bool> save(ShopSettings s, Object value) =>
      add(s, [for (final v in value as List) '$v']);
}

/// Something that is done on a screen of its own.
class PageOption extends ShopOption {
  const PageOption({
    required super.id,
    required super.part,
    required super.title,
    required super.ask,
    required super.icon,
    required this.button,
    required this.route,
    this.status,
    this.settled,
    this.isOpenStill,
    super.why,
    super.words,
    super.asked,
    super.picture,
    super.need,
    super.when,
    super.none,
  });

  final String button;

  /// Where [button] goes. Null for adding products, which asks how first.
  final String? route;
  final String Function(ShopSettings s)? status;
  final bool Function(ShopSettings s)? settled;

  /// Whether having been there is not enough: somebody who looked at the ways
  /// to add products and came back has added none.
  final bool Function(ShopSettings s)? isOpenStill;

  @override
  Object? value(ShopSettings s) => null;

  @override
  String say(Object? value, ShopSettings s) => status?.call(s) ?? '';

  @override
  bool isSet(ShopSettings s) => settled?.call(s) ?? false;

  @override
  OptionRead read(String text, ShopSettings s) => const OptionRead.nothing();

  @override
  Future<bool> save(ShopSettings s, Object value) async => true;
}

// -----------------------------------------------------------------------------
// The list
// -----------------------------------------------------------------------------

/// Said of a number that is used already, not of the one to come.
final _lastOne = RegExp(
  r'\b(?:last|previous|old|was|till|until|upto|up to|pich+l\w*|a+kh?i?ri|tak|'
  r'tha|thi|hua|hui|ho ga(?:y|i)\w*|done|used|made)\b|पिछल|आखिरी|आख़िरी|तक|था',
);

/// [text] without [lead], the words before a name: "my shop is called". Those
/// in Hindi end with "hai", which goes as well.
/// The phone numbers in a sentence, as they were written: "Shop 4, 98200 12345
/// (Ramesh) or 0253-2345678, 10am to 9pm". Null when there is none.
String? _phonesIn(String said) {
  final found = <(int, String)>[];
  var rest = said;
  // A mobile number first: the 4 of "Shop 4 98200 12345" is no part of it.
  for (final pattern in [
    RegExp(r'(?<!\d)(?:\+?91[\s-]?)?[6-9]\d{4}[\s-]?\d{5}(?!\d)'),
    RegExp(r'\+?\d[\d\s\-()]*\d(?!\w)'),
  ]) {
    rest = rest.replaceAllMapped(pattern, (m) {
      final number = m.group(0)!;
      if (number.replaceAll(RegExp(r'\D'), '').length < 6) return number;
      found.add((m.start, number.trim()));
      // As long as it was, so that the places after it stay the same.
      return '|' * number.length;
    });
  }
  if (found.isEmpty) return null;
  found.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, number) in found) number].join(', ');
}

String _without(RegExp lead, String text) {
  final rest = text.trim().replaceFirst(lead, '');
  return rest == text.trim()
      ? rest
      : rest
            .replaceFirst(
              RegExp(r'\s+(?:hai|mein hai|me hai)[.!]*$|\s+है[।.!]*$'),
              '',
            )
            .trim();
}

String _capital(String text) =>
    text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

/// The numbers one kind of paper is given: letters in front, and the next one.
class _Series {
  const _Series(
    this.id,
    this.title, {
    required this.of,
    required this.prefixKey,
    required this.nextKey,
    required this.prefix,
    required this.next,
    required this.withPrefix,
    required this.withNext,
    required this.words,
    this.asked = false,
  });

  final String id;
  final String title;
  final String of;
  final String prefixKey;
  final String nextKey;
  final String Function(BillingSettings b) prefix;
  final int Function(BillingSettings b) next;
  final BillingSettings Function(BillingSettings b, String prefix) withPrefix;
  final BillingSettings Function(BillingSettings b, int next) withNext;
  final List<String> words;
  final bool asked;

  List<ShopOption> get options => [
    TextOption(
      id: '$id.next',
      part: SetupPart.bills,
      title: 'Next number of $title',
      ask: asked
          ? 'What number should your next bill have?'
          : 'What should the next number of $title be?',
      why: asked
          ? 'If you have a bill book and the last one was 240, write 241.'
          : 'Do not go back to a number that was used.',
      icon: Icons.tag_rounded,
      asked: asked,
      picture: asked ? OptionPicture.bill : OptionPicture.none,
      keyboard: TextInputType.number,
      hint: '241',
      covers: [nextKey],
      words: [
        for (final w in words) ...['next $w number', '$w number'],
      ],
      need: 'billing',
      get: (s) => '${next(s.bill)}',
      // Every shop starts at 1, so only a number past it is an answer.
      settled: (s) => next(s.bill) > 1,
      canGoBack: false,
      clean: (t) {
        final parts = RegExp(r'\d+')
            .allMatches(
              latinDigits(t).replaceAll(RegExp(r'(?<=\d),(?=\d)'), ''),
            )
            .toList();
        // "Char sau bees se shuru": said, and written down as words.
        final heard = parts.isEmpty
            ? ChoiceOption._spoken(
                t
                    .toLowerCase()
                    .replaceAll(_fromThere, ' ')
                    .replaceAll(_lastOne, ' ')
                    .trim(),
              )
            : null;
        // "24-25/241" has a year in it as well. Glued together it was a number
        // of seven digits, with no way back.
        if (parts.length != 1 && heard == null) return t;
        final digits = heard?.toStringAsFixed(0) ?? parts.single.group(0)!;
        // "The last one was 240" asks for 241.
        final last = int.tryParse(digits);
        return last != null && _lastOne.hasMatch(t.toLowerCase())
            ? '${last + 1}'
            : digits;
      },
      check: (t, s) {
        final n = int.tryParse(t);
        if (n == null) {
          return RegExp(r'\d').hasMatch(t)
              ? 'Write only the number at the end, like 241.'
              : 'Write a number, like 241.';
        }
        if (n < 1 || n > 99999999) return 'Write a number, like 241.';
        return n < next(s.bill)
            ? 'The next one is ${next(s.bill)} already. It can only go up, so '
                  'that no two are the same.'
            : null;
      },
      set: (s, t) => s.changeBill((now) {
        final n = int.parse(t);
        // Somebody may have made a bill since this was typed.
        return withNext(now, n < next(now) ? next(now) : n);
      }),
    ),
    TextOption(
      id: '$id.letters',
      part: SetupPart.bills,
      title: 'Letters in front of $title',
      ask: 'Which letters should come before the number of $of?',
      why: 'INV gives INV-0042.',
      icon: Icons.abc_rounded,
      asked: false,
      capitals: TextCapitalization.characters,
      max: 12,
      covers: [prefixKey],
      words: [
        for (final w in words) ...['$w prefix', '$w letters'],
      ],
      need: 'billing',
      get: (s) => prefix(s.bill),
      set: (s, t) => s.changeBill((now) => withPrefix(now, t)),
    ),
  ];
}

final List<_Series> _series = [
  _Series(
    'numbers.bill',
    'bills',
    of: 'a bill',
    asked: true,
    prefixKey: 'invoicePrefix',
    nextKey: 'nextInvoiceNumber',
    prefix: (b) => b.invoicePrefix,
    next: (b) => b.nextInvoiceNumber,
    withPrefix: (b, p) => b.copyWith(invoicePrefix: p),
    withNext: (b, n) => b.copyWith(nextInvoiceNumber: n),
    words: ['bill', 'invoice'],
  ),
  _Series(
    'numbers.supplierBill',
    'supplier bills',
    of: 'a supplier bill',
    prefixKey: 'purchasePrefix',
    nextKey: 'nextPurchaseNumber',
    prefix: (b) => b.purchasePrefix,
    next: (b) => b.nextPurchaseNumber,
    withPrefix: (b, p) => b.copyWith(purchasePrefix: p),
    withNext: (b, n) => b.copyWith(nextPurchaseNumber: n),
    words: ['supplier bill', 'purchase bill', 'purchase'],
  ),
  _Series(
    'numbers.deliverySlip',
    'delivery slips',
    of: 'a delivery slip',
    prefixKey: 'challanPrefix',
    nextKey: 'nextChallanNumber',
    prefix: (b) => b.challanPrefix,
    next: (b) => b.nextChallanNumber,
    withPrefix: (b, p) => b.copyWith(challanPrefix: p),
    withNext: (b, n) => b.copyWith(nextChallanNumber: n),
    words: ['challan', 'delivery slip', 'delivery challan'],
  ),
  _Series(
    'numbers.proforma',
    'bills before the sale',
    of: 'a bill before the sale (proforma)',
    prefixKey: 'proformaPrefix',
    nextKey: 'nextProformaNumber',
    prefix: (b) => b.proformaPrefix,
    next: (b) => b.nextProformaNumber,
    withPrefix: (b, p) => b.copyWith(proformaPrefix: p),
    withNext: (b, n) => b.copyWith(nextProformaNumber: n),
    words: ['proforma'],
  ),
  _Series(
    'numbers.sentBack',
    'goods sent back',
    of: 'goods sent back to a supplier',
    prefixKey: 'debitNotePrefix',
    nextKey: 'nextDebitNoteNumber',
    prefix: (b) => b.debitNotePrefix,
    next: (b) => b.nextDebitNoteNumber,
    withPrefix: (b, p) => b.copyWith(debitNotePrefix: p),
    withNext: (b, n) => b.copyWith(nextDebitNoteNumber: n),
    words: ['debit note'],
  ),
];

ShopTypePreset _kindOf(ShopSettings s) =>
    shopTypePresetById(s.settings.shopType) ?? shopTypePresetById('other')!;

NeedOption _need(String id, SetupPart part) =>
    NeedOption(BusinessNeeds.byId(id)!, part: part);

SwitchOption _alert(String type) => SwitchOption(
  id: 'alert.$type',
  part: SetupPart.phone,
  title: 'Tell me: ${AlertType.label(type).toLowerCase()}',
  ask: 'Should I tell you about ${AlertType.label(type).toLowerCase()}?',
  why: AlertType.description(type),
  icon: Icons.notifications_active_rounded,
  asked: false,
  onThisPhone: true,
  picture: OptionPicture.alerts,
  words: [
    '${AlertType.label(type).toLowerCase()} alert',
    '${AlertType.label(type).toLowerCase()} alerts',
    ...switch (type) {
      AlertType.batchExpiring => const [
        'expiry alert', 'expiry alerts', 'alert before expiry', //
      ],
      AlertType.invoiceOverdue => const ['late bill alert', 'late bill alerts'],
      AlertType.purchaseOrderOverdue => const [
        'late order alert', 'late order alerts', //
      ],
      _ => const <String>[],
    },
  ],
  when: (s) => s.alerts.isTypeRelevant(type),
  get: (s) => s.alerts.prefs.isEnabled(type),
  set: (s, on) async {
    final types = {...s.alerts.prefs.enabledTypes};
    on ? types.add(type) : types.remove(type);
    await s.alerts.updatePrefs(s.alerts.prefs.copyWith(enabledTypes: types));
    return true;
  },
);

SwitchOption _homeSection(HomeSection section) {
  final info = HomeCustomizationProvider.sectionInfo[section]!;
  return SwitchOption(
    id: 'home.${section.name}',
    part: SetupPart.phone,
    title: 'On Home: ${info.title}',
    ask: 'Should Home show "${info.title}"?',
    why: info.subtitle,
    icon: info.icon,
    asked: false,
    onThisPhone: true,
    words: ['${info.title.toLowerCase()} on home'],
    get: (s) => s.home.isSectionVisible(section),
    set: (s, on) async {
      await s.home.setSectionVisible(section, on);
      return true;
    },
  );
}

/// Around a number that was said, and no part of it.
final _fromThere = RegExp(
  r'\b(?:se|from|shuru|chalu|start|karna|karo|kar do|rakho|hai|hain|number|'
  r'no|umm|matlab|bill|wala|wali)\b|से|शुरू|चालू|करना|करो|है|नंबर|वाला',
);

/// The units that go by more than one name. Each shop starts with the app's own
/// list, and "kilo" next to "kg" would count the same sugar twice.
const _units = [
  {'kg', 'kgs', 'kilo', 'kilos', 'kilogram', 'kilograms', 'किलो'},
  {'g', 'gm', 'gms', 'gram', 'grams', 'ग्राम'},
  {'ltr', 'l', 'lt', 'litre', 'litres', 'liter', 'liters', 'लीटर'},
  {'ml', 'mls', 'millilitre', 'milliliter'},
  {'pcs', 'pc', 'piece', 'pieces', 'nos', 'nag', 'पीस', 'नग'},
  {'pack', 'packs', 'packet', 'packets', 'pkt', 'pkts', 'पैकेट'},
  {'box', 'boxes', 'बॉक्स'},
  {'dozen', 'dozens', 'darjan', 'दर्जन'},
  {'meter', 'meters', 'metre', 'metres', 'mtr', 'मीटर'},
  {'bag', 'bags'},
  {'bottle', 'bottles'},
  {'strip', 'strips'},
  {'bundle', 'bundles'},
  {'set', 'sets'},
];

String? _sameUnit(String name, List<String> have) {
  final said = name.trim().toLowerCase();
  final group = _units.where((g) => g.contains(said)).firstOrNull;
  return have.where((h) => h.trim().toLowerCase() == said).firstOrNull ??
      have
          .where((h) => group?.contains(h.trim().toLowerCase()) ?? false)
          .firstOrNull;
}

class ShopOptions {
  ShopOptions._();

  /// Every option, in the order its part asks them.
  static final List<ShopOption> all = [
    // ------------------------------------------------------------------- shop
    TextOption(
      id: 'shop.name',
      part: SetupPart.shop,
      title: 'Shop name',
      ask: 'What is your shop called?',
      why: 'It goes on top of every bill.',
      icon: Icons.storefront_rounded,
      picture: OptionPicture.bill,
      hint: 'Verma Kirana Store',
      capitals: TextCapitalization.words,
      max: 80,
      covers: const ['businessName'],
      words: const [
        'shop name',
        'business name',
        'store name',
        'dukaan ka naam',
      ],
      get: (s) => s.bill.businessName,
      clean: (t) => _without(
        RegExp(
          r"^(?:(?:my|our|the|meri|mera|hamari|hamara|apni)\s+)?"
          r"(?:shop|store|business|company|dukaan|dukan)?(?:'s)?\s*"
          r'(?:ka\s+)?(?:name\s+is|is\s+called|naam\s+hai|naam|name)\s+|'
          r'^(?:my|our)\s+(?:shop|store|dukaan)\s+is\s+|'
          r'^it\s+is\s+(?:called\s+)?|'
          r'^(?:मेरी|मेरे|हमारी)?\s*(?:दुकान|शॉप)\s+का\s+नाम\s+(?:है\s+)?',
          caseSensitive: false,
        ),
        t,
      ),
      set: (s, t) => s.rename(t),
    ),
    TextOption(
      id: 'shop.phone',
      part: SetupPart.shop,
      title: 'Phone',
      ask: 'What phone number should customers call?',
      why: 'It is printed under the shop name.',
      icon: Icons.call_rounded,
      picture: OptionPicture.bill,
      hint: '98200 12345',
      keyboard: TextInputType.phone,
      max: 40,
      covers: const ['businessPhone'],
      words: const ['phone', 'phone number', 'mobile number', 'contact number'],
      none: 'Leave it out',
      get: (s) => s.bill.businessPhone,
      clean: (t) {
        final said = latinDigits(t);
        // As it was written, when it is nothing but numbers.
        if (RegExp(r'^[\d\s\-()/,+]+$').hasMatch(said)) return said.trim();
        return _phonesIn(said) ?? RegExp(r'\d+').stringMatch(said) ?? t;
      },
      check: (t, _) {
        final digits = t.replaceAll(RegExp(r'\D'), '');
        if (digits.length < 6) return 'This number is too short.';
        // One that begins like this is a mobile number, and never shorter.
        return digits.length < 10 && RegExp('^[7-9]').hasMatch(digits)
            ? 'A mobile number has 10 numbers in it. This has '
                  '${digits.length}.'
            : null;
      },
      set: (s, t) => s.changeBill((now) => now.copyWith(businessPhone: t)),
    ),
    TextOption(
      id: 'shop.address',
      part: SetupPart.shop,
      title: 'Address',
      ask: 'Where is your shop?',
      why: 'So people find you again.',
      icon: Icons.place_rounded,
      picture: OptionPicture.bill,
      hint: 'Shop 4, Market Road, Pune 411001',
      capitals: TextCapitalization.words,
      max: 240,
      lines: 3,
      covers: const ['businessAddress'],
      clean: (t) => _without(
        RegExp(
          r'^(?:(?:my|our|the)\s+)?(?:shop\s+)?(?:address\s+(?:is\s+)?|'
          r"shop\s+is\s+(?:in|at)\s+|(?:it\s+is|it's|its)\s+(?:in|at)\s+)|"
          r'^(?:(?:meri|hamari)\s+)?(?:dukaan|dukan)\s+(?:ka\s+pata\s+)?|'
          // "Wo station road pe hai", as it is said.
          r'^(?:wo|woh|voh|ye|yeh)\s+|\s+(?:hai|hain)[.!]*$',
          caseSensitive: false,
        ),
        t,
      ),
      words: const ['address', 'shop address', 'pata'],
      none: 'Leave it out',
      get: (s) => s.bill.businessAddress,
      set: (s, t) => s.changeBill((now) => now.copyWith(businessAddress: t)),
    ),
    TextOption(
      id: 'shop.email',
      part: SetupPart.shop,
      title: 'Email',
      ask: 'Which email should be on your bills?',
      why: 'You do not need one.',
      icon: Icons.mail_rounded,
      asked: false,
      hint: 'shop@gmail.com',
      keyboard: TextInputType.emailAddress,
      covers: const ['businessEmail'],
      words: const ['email', 'email address', 'mail id'],
      get: (s) => s.bill.businessEmail,
      check: (t, _) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)
          ? null
          : 'This does not look like an email.',
      set: (s, t) => s.changeBill((now) => now.copyWith(businessEmail: t)),
    ),
    PageOption(
      id: 'shop.describe',
      part: SetupPart.shop,
      title: 'Tell me about your business again',
      ask: 'Has your business changed?',
      why: 'Say what you do now, and I will choose what you need.',
      icon: Icons.lightbulb_rounded,
      asked: false,
      button: 'Tell me',
      route: AppRoutes.onboarding,
      status: (s) => s.settings.businessLabel,
      words: const ['kind of business', 'business type', 'start again'],
    ),

    // ---------------------------------------------------------------- selling
    _need('billing', SetupPart.selling),
    _need('counter', SetupPart.selling),
    ChoiceOption(
      id: 'sell.helperDiscount',
      part: SetupPart.selling,
      title: 'Most a helper can take off',
      ask: 'How much discount may a helper give without asking you?',
      why: 'At the counter. You can always give more yourself.',
      icon: Icons.shield_rounded,
      picture: OptionPicture.discount,
      // "None" is what an owner says to this more than anything else.
      choices: {
        BillingSettings.noHelperDiscount: 'None',
        2.0: '2%',
        5.0: '5%',
        10.0: '10%',
        20.0: '20%',
        0.0: 'No limit',
      },
      unit: '%',
      typed: (n) =>
          n == 0 ? const OptionRead(BillingSettings.noHelperDiscount) : null,
      forNo: BillingSettings.noHelperDiscount,
      also: {
        BillingSettings.noHelperDiscount: const [
          'none', 'nothing', 'zero', 'nil', 'no discount', 'no discounts', //
          'kuch nahi', 'bilkul nahi', 'ek paisa nahi', 'ek rupaya nahi',
          'कुछ नहीं', 'बिल्कुल नहीं',
        ],
      },
      other: _percent,
      otherHint: 'Another number, like 8',
      covers: const ['posMaxDiscountPercent'],
      words: const [
        'helper discount', 'discount limit', 'max discount', //
        'maximum discount', 'most a helper can take off', 'staff discount',
      ],
      need: 'counter',
      when: (s) => s.bill.enableDiscounts,
      settled: (s) => s.bill.posMaxDiscountPercent > 0,
      get: (s) => s.bill.posMaxDiscountPercent,
      set: (s, v) => s.changeBill(
        (now) => now.copyWith(posMaxDiscountPercent: (v as num).toDouble()),
      ),
    ),
    SwitchOption(
      id: 'sell.beyondStock',
      part: SetupPart.selling,
      title: 'Sell even when the app shows none left',
      ask:
          'If the app says "none left" but it is on the shelf, may it be sold?',
      why:
          'The sale goes through. Count that item later to put its number '
          'right.',
      icon: Icons.inventory_2_rounded,
      yes: 'Yes, sell it',
      no: 'No, stop me',
      covers: const ['allowSaleBeyondStock'],
      words: const [
        'sell without stock', 'sell beyond stock', 'negative stock', //
        'sell even when none left', 'sell out of stock',
      ],
      need: 'counter',
      get: (s) => s.bill.allowSaleBeyondStock,
      set: (s, on) =>
          s.changeBill((now) => now.copyWith(allowSaleBeyondStock: on)),
    ),
    SwitchOption(
      id: 'sell.roundOff',
      part: SetupPart.selling,
      title: 'Round the bill to a full rupee',
      ask: 'Should 99.60 become 100 on the bill?',
      why: 'No small change to look for.',
      icon: Icons.payments_rounded,
      picture: OptionPicture.roundOff,
      yes: 'Yes, make it 100',
      no: 'No, keep 99.60',
      covers: const ['enableRoundOff'],
      words: const ['round off', 'roundoff', 'rounding', 'round the bill'],
      need: 'billing',
      get: (s) => s.bill.enableRoundOff,
      set: (s, on) => s.changeBill((now) => now.copyWith(enableRoundOff: on)),
    ),
    SwitchOption(
      id: 'sell.duesOnBill',
      part: SetupPart.selling,
      title: 'What they owe, on every bill',
      ask: 'Shall a bill also say what they owe from before?',
      why: 'Under the total: this bill, from before, and in all.',
      icon: Icons.menu_book_rounded,
      asked: false,
      covers: const ['showDuesOnBill'],
      words: const [
        'old balance on the bill', 'dues on the bill', //
        'purana baaki on the bill', 'udhaar on the bill',
      ],
      need: 'credit',
      get: (s) => s.bill.showDuesOnBill,
      set: (s, on) => s.changeBill((now) => now.copyWith(showDuesOnBill: on)),
    ),
    SwitchOption(
      id: 'sell.discounts',
      part: SetupPart.selling,
      title: 'Give discounts',
      ask: 'Do you give discounts?',
      why: 'On one item or on the whole bill.',
      icon: Icons.discount_rounded,
      asked: false,
      picture: OptionPicture.discount,
      covers: const ['enableDiscounts'],
      words: const ['discount', 'discounts'],
      need: 'billing',
      get: (s) => s.bill.enableDiscounts,
      set: (s, on) => s.changeBill((now) => now.copyWith(enableDiscounts: on)),
    ),
    _need('credit', SetupPart.selling),
    ChoiceOption(
      id: 'sell.creditDays',
      part: SetupPart.selling,
      title: 'Time to pay on credit',
      ask: 'How many days do people get to pay you?',
      why: 'After that the bill counts as late, and I tell you.',
      icon: Icons.schedule_rounded,
      picture: OptionPicture.creditDays,
      choices: const {
        0: 'Same day',
        7: '7 days',
        15: '15 days',
        30: '30 days',
        45: '45 days',
        60: '60 days',
      },
      unit: ' days',
      other: _days,
      otherHint: 'Another number, like 20',
      covers: const ['defaultPaymentTermDays'],
      words: const [
        'credit days', 'time to pay', 'payment days', 'due days', //
        'payment terms', 'days to pay',
      ],
      need: 'credit',
      settled: (s) => s.bill.defaultPaymentTermDays > 0,
      get: (s) => s.bill.defaultPaymentTermDays,
      set: (s, v) => s.changeBill(
        (now) => now.copyWith(defaultPaymentTermDays: (v as num).toInt()),
      ),
    ),
    _need('orders', SetupPart.selling),
    _need('quotes', SetupPart.selling),
    _need('price_lists', SetupPart.selling),
    _need('recurring', SetupPart.selling),
    _need('till_shifts', SetupPart.selling),
    SwitchOption(
      id: 'sell.autoOrder',
      part: SetupPart.selling,
      title: 'Make a customer order for every bill',
      ask: 'Should every bill also make a customer order?',
      why: 'For shops that check goods going out against orders.',
      icon: Icons.outbox_rounded,
      asked: false,
      covers: const ['autoCreateSalesOrderForStandaloneSales'],
      words: const [
        'customer order for every bill',
        'automatic customer order',
        'sales order for every bill',
        'automatic sales order',
      ],
      need: 'billing',
      get: (s) => s.bill.autoCreateSalesOrderForStandaloneSales,
      set: (s, on) => s.changeBill(
        (now) => now.copyWith(autoCreateSalesOrderForStandaloneSales: on),
      ),
    ),

    // ------------------------------------------------------------------ bills
    _need('gst', SetupPart.bills),
    TextOption(
      id: 'gst.number',
      part: SetupPart.bills,
      title: 'GST number',
      ask: 'What is your GST number?',
      why: 'It is printed on the bill, and tells me your state.',
      icon: Icons.badge_rounded,
      picture: OptionPicture.bill,
      hint: '27ABCDE1234F1Z5',
      capitals: TextCapitalization.characters,
      max: 24,
      covers: const ['taxId'],
      words: const ['gst number', 'gstin', 'gst no', 'tax number', 'tax id'],
      none: 'I have no GST number',
      noneTurnsOff: 'gst',
      need: 'gst',
      get: (s) => s.bill.taxId,
      clean: (t) {
        final tight = t.toUpperCase().replaceAll(RegExp(r'\s+'), '');
        return RegExp(
              r'\d{2}[A-Z]{5}\d{4}[A-Z][1-9A-Z]Z[0-9A-Z]',
            ).stringMatch(tight) ??
            tight;
      },
      check: (t, s) =>
          s.bill.taxLabel.toUpperCase() == 'GST' &&
              s.bill.baseCurrencyCode == 'INR'
          ? GstHelpers.gstinProblem(t)
          : null,
      set: (s, t) => s.changeBill((now) => now.copyWith(taxId: t)),
    ),
    ChoiceOption(
      id: 'shop.state',
      part: SetupPart.bills,
      title: 'State',
      ask: 'Which state is your shop in?',
      why: 'So a sale to another state has the right GST.',
      icon: Icons.map_rounded,
      choices: GstHelpers.stateCodes,
      long: true,
      covers: const ['businessState'],
      words: const ['state', 'my state'],
      // A GST number says it already.
      need: 'gst',
      when: (s) => GstHelpers.stateCodeOf(s.bill.taxId).isEmpty,
      settled: (s) => GstHelpers.stateCodeOf(s.bill.businessState).isNotEmpty,
      get: (s) {
        final code = GstHelpers.stateCodeOf(s.bill.businessState);
        return code.isEmpty ? null : code;
      },
      set: (s, v) => s.changeBill((now) => now.copyWith(businessState: '$v')),
      clear: (s) => s.changeBill((now) => now.copyWith(businessState: '')),
    ),
    ChoiceOption(
      id: 'gst.rate',
      part: SetupPart.bills,
      title: 'Usual GST',
      ask: 'How much GST do most of your items have?',
      why: 'An item with its own rate keeps it.',
      icon: Icons.percent_rounded,
      picture: OptionPicture.bill,
      choices: {
        0.0: 'None',
        5.0: '5%',
        12.0: '12%',
        18.0: '18%',
        28.0: '28%',
        40.0: '40%',
      },
      unit: '%',
      other: _percent,
      otherHint: 'Another number, like 3',
      covers: const ['defaultTaxRate'],
      words: const [
        'gst rate',
        'gst',
        'usual gst',
        'tax rate',
        'tax',
        'gst percent',
      ],
      need: 'gst',
      settled: (s) => s.bill.defaultTaxRate > 0,
      get: (s) => s.bill.defaultTaxRate,
      set: (s, v) => s.changeBill(
        (now) => now.copyWith(defaultTaxRate: (v as num).toDouble()),
      ),
    ),
    SwitchOption(
      id: 'gst.inside',
      part: SetupPart.bills,
      title: 'My selling prices have GST inside',
      ask: 'When you say an item is 100 rupees, is the GST inside that 100?',
      why: 'See the bill change as you choose.',
      icon: Icons.shopping_bag_rounded,
      picture: OptionPicture.bill,
      yes: 'Yes, it is inside',
      no: 'No, it is added',
      covers: const ['taxInclusive'],
      words: const [
        'gst inside', 'price includes gst', 'prices include gst', //
        'gst inclusive', 'inclusive of gst', 'tax inclusive',
      ],
      need: 'gst',
      get: (s) => s.bill.taxInclusive,
      set: (s, on) => s.changeBill((now) => now.copyWith(taxInclusive: on)),
    ),
    ChoiceOption(
      id: 'gst.costInside',
      part: SetupPart.bills,
      title: 'My buying prices',
      ask: 'And the buying prices you write down: is GST inside them?',
      why:
          'If you write the full amount you pay, it is inside. This keeps '
          'your profit right.',
      icon: Icons.local_shipping_rounded,
      choices: const {true: 'GST is inside', false: 'Without GST'},
      also: const {
        true: ['with gst', 'with', 'inside', 'included', 'andar', 'ke saath'],
        false: ['without', 'excluded', 'extra', 'alag', 'bahar'],
      },
      covers: const ['costIncludesTax'],
      words: const [
        'buying price gst',
        'cost includes gst',
        'purchase price gst',
      ],
      need: 'gst',
      settled: (s) => s.bill.costIncludesTax != null,
      get: (s) => s.bill.costIncludesTax,
      set: (s, v) =>
          s.changeBill((now) => now.copyWith(costIncludesTax: v == true)),
      clear: (s) => s.billing.forgetCostChoice(),
    ),
    TextOption(
      id: 'pay.upi',
      part: SetupPart.bills,
      title: 'UPI ID',
      ask: 'What is your UPI ID?',
      why:
          'Customers scan a QR on your screen, or on a bill that is not paid '
          'yet. The money comes straight to you.',
      icon: Icons.qr_code_2_rounded,
      picture: OptionPicture.bill,
      hint: 'shop@okaxis',
      keyboard: TextInputType.emailAddress,
      max: 80,
      isPrivate: true,
      covers: const ['upiId'],
      words: const [
        'upi',
        'upi id',
        'gpay',
        'phonepe',
        'paytm',
        'google pay',
        'qr code',
      ],
      none: 'I do not use UPI',
      need: 'billing',
      get: (s) => s.bill.upiId,
      clean: (t) =>
          // "sharma@gmail.com" is an email. Cut to "sharma@gmail" it was a UPI ID
          // of somebody else, printed on every bill.
          RegExp(r'[\w.\-]{2,}@[a-zA-Z]{2,}(?!\.?\w)').stringMatch(t) ?? t,
      check: (t, _) => UpiPaymentHelper.isValidVpa(t)
          ? null
          : 'A UPI ID looks like shop@okaxis. You find it in your UPI app.',
      set: (s, t) => s.changeBill((now) => now.copyWith(upiId: t)),
    ),
    ..._series.first.options.take(1),
    TextOption(
      id: 'bill.lastLine',
      part: SetupPart.bills,
      title: 'Last line of the bill',
      ask: 'What should the last line of the bill say?',
      why:
          'It is printed under the total. Without one the small bill says '
          '"Thank you!".',
      icon: Icons.format_quote_rounded,
      picture: OptionPicture.bill,
      hint: 'Thank you, visit again',
      capitals: TextCapitalization.sentences,
      max: 200,
      covers: const ['invoiceFooter'],
      words: const [
        'last line',
        'bill footer',
        'footer',
        'last line of the bill',
      ],
      none: 'That is fine',
      noneShown: 'Thank you!',
      need: 'billing',
      get: (s) => s.bill.invoiceFooter,
      set: (s, t) => s.changeBill((now) => now.copyWith(invoiceFooter: t)),
    ),
    TextOption(
      id: 'bill.note',
      part: SetupPart.bills,
      title: 'Note on every full-page bill',
      ask: 'Is there a note you want on every full-page bill?',
      why: 'Such as "Goods once sold are not taken back".',
      icon: Icons.notes_rounded,
      asked: false,
      hint: 'Goods once sold are not taken back',
      capitals: TextCapitalization.sentences,
      max: 400,
      lines: 3,
      covers: const ['defaultNotes'],
      words: const ['bill note', 'note on the bill', 'terms and conditions'],
      need: 'billing',
      get: (s) => s.bill.defaultNotes,
      set: (s, t) => s.changeBill((now) => now.copyWith(defaultNotes: t)),
    ),
    TextOption(
      id: 'bill.signature',
      part: SetupPart.bills,
      title: 'Words above the signature',
      ask: 'What should be written above the signature?',
      why: 'At the bottom of a full-page bill, where you sign.',
      icon: Icons.draw_rounded,
      asked: false,
      hint: 'Authorized Signatory',
      capitals: TextCapitalization.words,
      max: 60,
      covers: const ['signatoryLabel'],
      words: const ['signature', 'signatory'],
      need: 'billing',
      get: (s) => s.bill.signatoryLabel,
      set: (s, t) => s.changeBill((now) => now.copyWith(signatoryLabel: t)),
    ),
    TextOption(
      id: 'bank.name',
      part: SetupPart.bills,
      title: 'Bank',
      ask: 'Which bank is your shop\'s account in?',
      why: 'Printed on full-page bills, for people who pay to the bank.',
      icon: Icons.account_balance_rounded,
      asked: false,
      isPrivate: true,
      hint: 'State Bank of India',
      capitals: TextCapitalization.words,
      covers: const ['bankName'],
      words: const ['bank', 'bank name'],
      need: 'billing',
      get: (s) => s.bill.bankName,
      set: (s, t) => s.changeBill((now) => now.copyWith(bankName: t)),
    ),
    TextOption(
      id: 'bank.holder',
      part: SetupPart.bills,
      title: 'Name on the bank account',
      ask: 'Whose name is on the bank account?',
      why: 'Printed with the account number.',
      icon: Icons.person_rounded,
      asked: false,
      isPrivate: true,
      capitals: TextCapitalization.words,
      covers: const ['bankAccountHolder'],
      words: const ['account holder', 'name on the account'],
      need: 'billing',
      get: (s) => s.bill.bankAccountHolder,
      set: (s, t) => s.changeBill((now) => now.copyWith(bankAccountHolder: t)),
    ),
    TextOption(
      id: 'bank.account',
      part: SetupPart.bills,
      title: 'Bank account number',
      ask: 'What is the bank account number?',
      why: 'It is in your passbook and on your cheques.',
      icon: Icons.numbers_rounded,
      asked: false,
      isPrivate: true,
      keyboard: TextInputType.number,
      max: 24,
      covers: const ['bankAccountNumber'],
      words: const ['account number', 'bank account', 'bank account number'],
      need: 'billing',
      get: (s) => s.bill.bankAccountNumber,
      // "1234 5678 90" is one number. In a sentence it is the long one: "SBI
      // 1234567890 branch 0456".
      clean: (t) {
        final said = latinDigits(t);
        final parts = RegExp(r'\p{L}', unicode: true).hasMatch(said)
            ? RegExp(
                r'\d[\d\s\-]*',
              ).allMatches(said).map((m) => m.group(0)!).toList()
            : [said];
        final numbers = [
          for (final part in parts) part.replaceAll(RegExp(r'\D'), ''),
        ]..sort((a, b) => b.length.compareTo(a.length));
        return numbers.firstOrNull ?? '';
      },
      check: (t, _) =>
          t.length >= 6 ? null : 'This account number is too short.',
      set: (s, t) => s.changeBill((now) => now.copyWith(bankAccountNumber: t)),
    ),
    TextOption(
      id: 'bank.ifsc',
      part: SetupPart.bills,
      title: 'IFSC',
      ask: 'What is the IFSC of the bank?',
      why:
          'The code of your bank branch. It is in your passbook and on your '
          'cheques.',
      icon: Icons.tag_rounded,
      asked: false,
      isPrivate: true,
      hint: 'SBIN0001234',
      capitals: TextCapitalization.characters,
      covers: const ['bankIfsc'],
      words: const ['ifsc', 'ifsc code'],
      need: 'billing',
      get: (s) => s.bill.bankIfsc,
      clean: (t) {
        final tight = t.toUpperCase().replaceAll(RegExp(r'\s+'), '');
        return RegExp(r'[A-Z]{4}0[A-Z0-9]{6}').stringMatch(tight) ?? tight;
      },
      check: (t, _) => RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$').hasMatch(t)
          ? null
          : 'An IFSC has 11 letters and numbers, like SBIN0001234.',
      set: (s, t) => s.changeBill((now) => now.copyWith(bankIfsc: t)),
    ),
    ..._series.first.options.skip(1),
    for (final series in _series.skip(1)) ...series.options,
    TextOption(
      id: 'bill.moneySign',
      part: SetupPart.bills,
      title: 'Money sign',
      ask: 'Which money sign do you use?',
      why: 'Shown before every amount in the app.',
      icon: Icons.currency_rupee_rounded,
      asked: false,
      max: 6,
      hint: Money.fallbackSymbol,
      covers: const ['currencySymbol'],
      words: const [
        'money sign',
        'currency',
        'currency symbol',
        'currency sign',
      ],
      get: (s) => Money.symbolOrFallback(s.bill.currencySymbol),
      set: (s, t) => s.changeBill((now) => now.copyWith(currencySymbol: t)),
    ),

    // ------------------------------------------------------------------ stock
    ListOption(
      id: 'stock.categories',
      part: SetupPart.stock,
      title: 'Product categories',
      ask: 'What kinds of things do you sell?',
      why: 'These are your categories. They make a product quick to find.',
      icon: Icons.category_rounded,
      picture: OptionPicture.categories,
      one: 'category',
      capital: true,
      words: const [
        'category', 'categories', 'product category', 'product categories', //
        'product group', 'product groups', 'kinds of things',
      ],
      items: (s) => [for (final c in s.categories.categories) c.name],
      add: (s, names) => s.addCategories(names),
      remove: (s, name) => s.removeCategory(name),
      suggest: (s) => _kindOf(s).categories,
    ),
    ListOption(
      id: 'stock.units',
      part: SetupPart.stock,
      title: 'Units you count in',
      ask: 'How do you count your stock?',
      why: 'Pieces, kilos, boxes: whatever you say in the shop.',
      icon: Icons.straighten_rounded,
      picture: OptionPicture.units,
      one: 'unit',
      words: const ['unit', 'units'],
      // Until it is edited every shop has the app's own list.
      settled: (s) => s.settings.rawSettings?['units'] is List,
      items: (s) => s.settings.units,
      sameAs: _sameUnit,
      add: (s, names) => _addEach(names, s.settings.units, s.settings.addUnit),
      remove: (s, name) => s.settings.removeUnit(name),
      suggest: (s) => _kindOf(s).units,
    ),
    ListOption(
      id: 'stock.places',
      part: SetupPart.stock,
      title: 'Where you keep stock',
      ask: 'Where do you keep your stock?',
      why: 'One place is fine. Add a godown or a second shop if you have one.',
      icon: Icons.location_on_rounded,
      picture: OptionPicture.places,
      one: 'place',
      mostWords: 5,
      capital: true,
      words: const [
        'place', 'places', 'location', 'locations', 'shelf', 'shelves', //
        'godown', 'branch',
      ],
      // With more than one place, the name of the first is half an answer.
      settled: (s) =>
          s.settings.locations.length > (s.hasNeed('locations') ? 1 : 0),
      items: (s) => s.settings.locations,
      add: (s, names) =>
          _addEach(names, s.settings.locations, s.settings.addLocation, true),
      remove: (s, name) => s.settings.removeLocation(name),
      suggest: (s) =>
          {_kindOf(s).defaultLocation, 'Shop', 'Godown', 'Home'}.toList(),
    ),
    ListOption(
      id: 'stock.brands',
      part: SetupPart.stock,
      title: 'Companies you sell',
      ask: 'Which companies do you sell? Tata, Parle…',
      why: 'Then you can see how much of each company you sold.',
      icon: Icons.sell_rounded,
      one: 'company',
      none: 'I do not need companies',
      words: const ['brand', 'brands', 'company', 'companies'],
      items: (s) => s.settings.companies,
      add: (s, names) =>
          _addEach(names, s.settings.companies, s.settings.addCompany, true),
      remove: (s, name) => s.settings.removeCompany(name),
      suggest: (_) => const [],
    ),
    _need('variants', SetupPart.stock),
    ListOption(
      id: 'stock.sizes',
      part: SetupPart.stock,
      title: 'Sizes and types',
      ask: 'Which sizes do you have?',
      why: 'You pick one when you add a product.',
      icon: Icons.format_size_rounded,
      one: 'size',
      none: 'I do not need sizes',
      words: const [
        'size list',
        'sizes list',
        'sub category',
        'sub categories',
      ],
      when: (s) => s.hasNeed('variants') || s.settings.sizes.isNotEmpty,
      items: (s) => s.settings.sizes,
      add: (s, names) => _addEach(names, s.settings.sizes, s.settings.addSize),
      remove: (s, name) => s.settings.removeSize(name),
      suggest: (s) => _kindOf(s).sizes.isEmpty
          ? const ['S', 'M', 'L', 'XL', 'XXL']
          : _kindOf(s).sizes,
    ),
    ChoiceOption(
      id: 'stock.lowLimit',
      part: SetupPart.stock,
      title: 'When stock counts as low',
      ask: 'When should I say "buy more"?',
      why: 'For new products. You can change it on any product.',
      icon: Icons.trending_down_rounded,
      picture: OptionPicture.lowStock,
      choices: const {
        2: '2 left',
        5: '5 left',
        10: '10 left',
        20: '20 left',
        50: '50 left',
      },
      unit: ' left',
      other: _count,
      otherHint: 'Another number, like 15',
      words: const [
        'low stock limit',
        'low stock',
        'minimum stock',
        'low limit',
      ],
      settled: (s) => s.settings.rawSettings?['lowStockDefault'] is num,
      get: (s) => s.settings.lowStockDefault,
      set: (s, v) => s.settings.setLowStockDefault((v as num).toInt()),
    ),
    _need('barcode', SetupPart.stock),
    _need('expiry', SetupPart.stock),
    ChoiceOption(
      id: 'stock.expiryDays',
      part: SetupPart.stock,
      title: 'Warn before expiry',
      ask: 'How early should I warn you about expiry?',
      why: 'So there is time to sell it. Only on this phone or computer.',
      icon: Icons.event_busy_rounded,
      onThisPhone: true,
      picture: OptionPicture.alerts,
      choices: {
        for (final d in NotificationPrefs.expiryDayOptions) d: '$d days before',
      },
      unit: ' days',
      words: const ['expiry warning', 'expiry days', 'warn before expiry'],
      need: 'expiry',
      get: (s) => s.alerts.prefs.expiryWarningDays,
      set: (s, v) async {
        await s.alerts.updatePrefs(
          s.alerts.prefs.copyWith(expiryWarningDays: (v as num).toInt()),
        );
        return true;
      },
    ),
    _need('serials', SetupPart.stock),
    _need('locations', SetupPart.stock),
    _need('wastage', SetupPart.stock),
    _need('counting', SetupPart.stock),
    _need('reserve', SetupPart.stock),
    PageOption(
      id: 'stock.packs',
      part: SetupPart.stock,
      title: 'Boxes and pieces',
      ask: 'Do you buy in boxes and sell in pieces?',
      why: 'Say once that 1 box is 10 pieces, and the app does the counting.',
      icon: Icons.autorenew_rounded,
      asked: false,
      button: 'Set it up',
      route: AppRoutes.unitConversions,
      status: (s) => s.settings.unitConversions.isEmpty
          ? ''
          : '${s.settings.unitConversions.length} set',
      words: const [
        'unit conversion', 'unit conversions', 'box to pieces', //
        'boxes and pieces', 'pack size',
      ],
    ),

    // ----------------------------------------------------------------- buying
    _need('suppliers', SetupPart.buying),
    _need('approvals', SetupPart.buying),
    _need('repairs', SetupPart.buying),
    _need('manufacturing', SetupPart.buying),
    _need('job_work', SetupPart.buying),
    SwitchOption(
      id: 'buy.autoOrder',
      part: SetupPart.buying,
      title: 'Also write a list for every supplier bill',
      ask: 'Should every supplier bill also be kept as a list you sent?',
      why: 'Only if you compare each bill with a list. Most shops do not.',
      icon: Icons.move_to_inbox_rounded,
      asked: false,
      covers: const ['autoCreatePurchaseOrderForStandaloneBills'],
      words: const [
        'list for every supplier bill', 'automatic list', //
        'purchase order for every supplier bill', 'automatic purchase order',
      ],
      need: 'suppliers',
      when: (s) => s.hasNeed('billing'),
      get: (s) => s.bill.autoCreatePurchaseOrderForStandaloneBills,
      set: (s, on) => s.changeBill(
        (now) => now.copyWith(autoCreatePurchaseOrderForStandaloneBills: on),
      ),
    ),

    // ------------------------------------------------------------------ money
    _need('profit', SetupPart.money),
    _need('expenses', SetupPart.money),
    _need('commission', SetupPart.money),
    _need('planning', SetupPart.money),
    SwitchOption(
      id: 'money.prices',
      part: SetupPart.money,
      title: 'Show prices',
      ask: 'Should the app show prices?',
      why:
          'Buying and selling prices on products and reports. For everyone '
          'who works here.',
      icon: Icons.currency_rupee_rounded,
      asked: false,
      words: const ['prices', 'show prices', 'pricing'],
      get: (s) => s.settings.pricingEnabled,
      set: (s, on) => s.settings.togglePricing(on),
    ),

    // ------------------------------------------------------------------ phone
    SwitchOption(
      id: 'phone.alerts',
      part: SetupPart.phone,
      title: 'Alerts at the top of the phone',
      ask: 'Shall I show alerts at the top of your phone?',
      why:
          'What is running out, and which bills are late. I look a few times a '
          'day, when you open the app.',
      icon: Icons.notifications_rounded,
      onThisPhone: true,
      picture: OptionPicture.alerts,
      words: const ['alert', 'alerts', 'notification', 'notifications'],
      when: (_) => LocalNotificationService.instance.isSupported,
      get: (s) => s.alerts.prefs.systemEnabled,
      set: (s, on) async {
        await s.alerts.updatePrefs(s.alerts.prefs.copyWith(systemEnabled: on));
        if (on) await LocalNotificationService.instance.ensurePermission();
        return true;
      },
    ),
    ChoiceOption(
      id: 'phone.textSize',
      part: SetupPart.phone,
      title: 'Size of the words',
      ask: 'How big should the words be?',
      why: 'Try one. The app changes at once.',
      icon: Icons.format_size_rounded,
      onThisPhone: true,
      picture: OptionPicture.textSize,
      choices: {for (final t in TextSize.values) t.name: t.label},
      words: const [
        'text size', 'word size', 'size of the words', 'font size', //
        'letter size', 'big words', 'the words', 'the letters', 'the text',
        'words', 'letters',
        'bada',
      ],
      get: (s) => s.theme.textSize.name,
      set: (s, v) async {
        await s.theme.setTextSize(TextSize.values.byName('$v'));
        return true;
      },
    ),
    ChoiceOption(
      id: 'phone.theme',
      part: SetupPart.phone,
      title: 'Light or dark',
      ask: 'Do you like it light or dark?',
      why: 'Dark is easier on the eyes at night.',
      icon: Icons.dark_mode_rounded,
      onThisPhone: true,
      picture: OptionPicture.theme,
      choices: const {
        'light': 'Light',
        'dark': 'Dark',
        'system': 'Same as my phone',
      },
      words: const [
        'theme',
        'dark mode',
        'light mode',
        'night mode',
        'dark',
        'light',
      ],
      get: (s) => s.theme.themeMode.name,
      set: (s, v) async {
        await s.theme.setThemeMode(ThemeMode.values.byName('$v'));
        return true;
      },
    ),
    SwitchOption(
      id: 'phone.hideAmounts',
      part: SetupPart.phone,
      title: 'Hide amounts',
      ask: 'Can customers see your screen? I can hide your sales and profit.',
      why: 'Tap the eye on Home to see them.',
      icon: Icons.visibility_off_rounded,
      onThisPhone: true,
      picture: OptionPicture.hideAmounts,
      yes: 'Hide them',
      no: 'Show them',
      words: const [
        'hide amounts', 'hide sales', 'hide my sales', 'hide money', //
        'hide my profit', 'hide profit',
      ],
      get: (s) => s.amountsHidden,
      set: (s, on) => s.hideAmounts(on),
    ),
    PageOption(
      id: 'phone.home',
      part: SetupPart.phone,
      title: 'Buttons on Home',
      ask: 'Do you want to choose the buttons on Home?',
      why: 'I put the ones you need most there already.',
      icon: Icons.dashboard_customize_rounded,
      asked: false,
      button: 'Choose them',
      route: AppRoutes.homeCustomization,
      words: const [
        'home screen',
        'home buttons',
        'shortcuts',
        'quick actions',
      ],
    ),
    for (final type in AlertType.all) _alert(type),
    for (final section in HomeCustomizationProvider.sectionInfo.keys)
      _homeSection(section),

    // ---------------------------------------------------------------- helpers
    PageOption(
      id: 'helpers.invite',
      part: SetupPart.helpers,
      title: 'People who work with you',
      ask: 'Does somebody work with you?',
      why:
          'Give them a key of their own. They see only what you allow, and you '
          'see who did what.',
      icon: Icons.group_add_rounded,
      picture: OptionPicture.helpers,
      button: 'Give a key',
      none: 'No, I work alone',
      route: AppRoutes.giveKey,
      words: const [
        'helper', 'helpers', 'staff', 'user', 'users', 'employee', //
        'employees', 'team',
      ],
      when: (s) => s.visibility.has(AppPermissions.manageUsers),
    ),
    PageOption(
      id: 'helpers.roles',
      part: SetupPart.helpers,
      title: 'What each helper may do',
      ask: 'Do you want to choose what each helper may do?',
      why: 'For example: may sell, but may not see profit.',
      icon: Icons.admin_panel_settings_rounded,
      asked: false,
      button: 'Choose',
      route: AppRoutes.roles,
      words: const ['role', 'roles', 'permission', 'permissions'],
      when: (s) => s.visibility.has(AppPermissions.manageRoles),
    ),

    // --------------------------------------------------------------- products
    PageOption(
      id: 'products.add',
      part: SetupPart.products,
      title: 'Add your products',
      ask: 'Shall we put your products in?',
      why: 'Fastest is a video: walk along your shelves and say the prices.',
      icon: Icons.add_shopping_cart_rounded,
      picture: OptionPicture.addProducts,
      button: 'Add products',
      route: null,
      status: (s) => s.products.totalProducts == 0
          ? ''
          : '${s.products.totalProducts} so far',
      settled: (s) => s.products.totalProducts >= 10,
      isOpenStill: (s) => s.products.totalProducts == 0,
      words: const ['add products', 'products', 'items', 'saamaan'],
      when: (s) => s.visibility.has(AppPermissions.addProducts),
    ),
  ];

  static final Map<String, ShopOption> _byId = {for (final o in all) o.id: o};

  static ShopOption? byId(String id) => _byId[id];

  static List<ShopOption> inPart(SetupPart part) => [
    for (final o in all)
      if (o.part == part) o,
  ];

  /// Bill settings that are nobody's choice, with why.
  static const Map<String, String> notChoices = {
    'billingEnabled': 'the "Make bills for customers" need',
    'enableTax': 'the "Charge GST" need',
    'taxLabel': 'always GST in this app, except for shops moved from abroad',
    'baseCurrencyCode': 'comes with the country of the shop',
    'enablePaymentTracking': 'always on',
    'accountOpeningBalances': 'typed on the payments page, per account',
  };

  static OptionRead _percent(num n) => n < 0 || n > 100
      ? const OptionRead.wrong('Write a number up to 100.')
      : OptionRead(n.toDouble());

  static OptionRead _days(num n) => n < 0 || n > 365 || n != n.roundToDouble()
      ? const OptionRead.wrong('Write the number of days, up to 365.')
      : OptionRead(n.toInt());

  static OptionRead _count(num n) =>
      n < 0 || n > 100000 || n != n.roundToDouble()
      ? const OptionRead.wrong('Write a whole number, like 15.')
      : OptionRead(n.toInt());

  /// Adds the names a list does not have yet. All of them start at once, each
  /// from the list as the one before left it: with no internet the first would
  /// wait, and the others never be made.
  static Future<bool> _addEach(
    List<String> names,
    List<String> have,
    Future<bool> Function(String name) add, [
    // "godown" becomes "Godown"; a unit such as "kg" stays as it is said.
    bool capital = false,
  ]) async {
    final known = {for (final h in have) h.trim().toLowerCase()};
    final saved = await Future.wait([
      for (final name in names.map((n) => n.trim()))
        if (known.add(name.toLowerCase())) add(capital ? _capital(name) : name),
    ]);
    return saved.every((ok) => ok);
  }
}
