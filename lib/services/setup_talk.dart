import 'package:flutter/services.dart' show TextInputType;

import '../config/business_needs.dart';
import '../config/shop_options.dart';
import '../screens/ai/actions/nova_yes_no.dart';
import 'shop_settings.dart';

/// One setting somebody asked to change, not saved yet.
class SetupChange {
  const SetupChange(this.option, this.value);

  final ShopOption option;
  final Object value;

  @override
  bool operator ==(Object other) =>
      other is SetupChange &&
      other.option.id == option.id &&
      '${other.value}' == '$value';

  @override
  int get hashCode => Object.hash(option.id, '$value');

  @override
  String toString() => '${option.id} = $value';
}

/// What somebody meant by a line they typed or said.
sealed class SetupHeard {
  const SetupHeard();
}

/// The answer to the question they were asked.
class HeardAnswer extends SetupHeard {
  const HeardAnswer(this.value);
  final Object value;
}

/// An answer to it that cannot be right, and why.
class HeardWrong extends SetupHeard {
  const HeardWrong(this.problem);
  final String problem;
}

/// Other settings they want changed.
class HeardChanges extends SetupHeard {
  const HeardChanges(this.changes, {this.missed = const []});
  final List<SetupChange> changes;

  /// What they wanted as well, in their words, and could not be read.
  final List<String> missed;
}

/// They want to know what something is, or where.
class HeardAbout extends SetupHeard {
  const HeardAbout(this.options);
  final List<ShopOption> options;
}

/// They have none of what was asked for. That is an answer: not asked again.
class HeardNone extends SetupHeard {
  const HeardNone();
}

/// They want to go on without answering, or stop for now.
class HeardSkip extends SetupHeard {
  const HeardSkip();
}

class HeardStop extends SetupHeard {
  const HeardStop();
}

/// Nothing the phone can be sure of. The assistant's server may know.
class HeardNothing extends SetupHeard {
  const HeardNothing();
}

/// The phone has read something, but there is more in the line than that. "The
/// neighbour says GST has ended" is not about this shop, and "atta chawal dal"
/// is not one thing. The assistant is asked first. Without one, what the phone
/// made of it is shown, and not done.
class HeardGuess extends SetupHeard {
  const HeardGuess(this.guess);
  final SetupHeard guess;
}

/// Reads what people say about their settings, on the phone itself.
///
/// It only claims what is plain: a verb it knows, a setting by one of its
/// names, a value of the right kind. Everything else is [HeardNothing], and
/// goes to the assistant when there is one. So the common things work at once
/// and with no internet, and a guess is never saved.
class SetupTalk {
  const SetupTalk(this.shop);

  final ShopSettings shop;

  /// What [text] means while [asking] is the open question.
  SetupHeard hear(String text, {ShopOption? asking}) {
    final heard = _read(text, asking);
    final words = _plain(text).split(' ').length;
    // "It is in the file at home" is no GST number with letters too many. But a
    // phone number with a digit too few is not for anybody else to read.
    if (heard is HeardWrong &&
        asking is TextOption &&
        !asking.isPrivate &&
        !asking.id.startsWith('numbers.') &&
        words > 2 &&
        RegExp(r'\p{Nd}', unicode: true).allMatches(text).length < 3) {
      return const HeardNothing();
    }
    final unsure = switch (heard) {
      // "No GST on exports" takes one word more to mean something else.
      HeardChanges(:final changes) => _hasMore(
        text,
        changes,
        than: changes.any((c) => c.value == false) ? 0 : 1,
      ),
      HeardAnswer(:final List value) when asking is ListOption =>
        asking.isDoubtful(value),
      HeardAnswer() when asking is SwitchOption => _hasMore(text, [
        ...changesIn(text).where((c) => c.option.id == asking.id),
      ]),
      // "It was 300, now we give less": the number is there, and not the answer.
      HeardAnswer(:final value) when asking is ChoiceOption => _hasMore(text, [
        SetupChange(asking, value),
      ], than: 2),
      HeardWrong() when words > 3 =>
        asking is ChoiceOption || (asking?.id.startsWith('numbers.') ?? false),
      _ => false,
    };
    return unsure ? HeardGuess(heard) : heard;
  }

  /// Whether [text] says more than [changes] do: more words [than] that many
  /// which belong to none of them. A UPI ID or an address never makes it a guess,
  /// for that would send it to the assistant.
  bool _hasMore(String text, List<SetupChange> changes, {int than = 1}) {
    if (changes.isEmpty ||
        changes.any((c) => c.option is TextOption || c.option is ListOption)) {
      return false;
    }
    var rest = _plain(text);
    for (final change in changes) {
      final option = change.option;
      if (option is! SwitchOption) {
        rest = rest.replaceAll(_plain(option.say(change.value, shop)), ' ');
      }
      final name = _nameIn(rest, option);
      if (name.isNotEmpty) rest = rest.replaceFirst(name, ' ');
    }
    rest = rest.replaceAll(_offWords, ' ').replaceAll(_onWords, ' ');
    return rest
            .split(RegExp(r'\s+'))
            .where(
              (w) =>
                  w.isNotEmpty &&
                  !_small.contains(w) &&
                  !_light.contains(w) &&
                  !RegExp(r'^[\d.%]+$').hasMatch(w),
            )
            .length >
        than;
  }

  /// Words that say nothing by themselves, besides those in [_small].
  static const _light = {
    'we', 'i', 'us', 'me', 'you', 'have', 'has', 'also', 'too', 'then', //
    'there', 'here', 'with', 'by', 'at', 'from', 'as', 'all', 'any', 'some',
    'want', 'need', 'like', 'would', 'will', 'can', 'use', 'does', 'dont',
    'not', 'no', 'yes', 'ok', 'very', 'just', 'really', 'this', 'that', 'them',
    'they', 'one', 'give', 'take', 'sell', 'charge', 'customers', 'customer',
    'people', 'shop', 'store', 'every', 'date', 'dates', 'bill', 'bills',
    'feature', 'setting', 'settings', 'page', 'month', 'months', 'week',
    'weeks', 'time', 'get', 'pay', 'left', 'when', 'only', 'about', 'upto',
    'din', 'hafte', 'hafta', 'mahina', 'mahine', 'tak', 'jab', 'bache', 'sirf',
    'milta', 'milte', 'lagta', 'lagte', 'hamare', 'hamari', 'yahan', 'yaha',
    'hum', 'ham', 'main',
    'mai', 'mein', 'mujhe', 'hame', 'hamein', 'ye', 'yeh', 'wo', 'woh', 'voh',
    'jo', 'na', 'toh', 'bhi', 'hi', 'par', 'pe', 'per', 'se', 'ab', 'abhi',
    'aap', 'haan', 'han', 'ha', 'ji', 'nahi', 'nahin', 'nhi', 'nai', 'chahiye',
    'karna', 'karni', 'karte', 'karta', 'karti', 'kare', 'karein', 'kariye',
    'kijiye', 'dete', 'deta', 'dena', 'lete', 'leta', 'lena', 'rakhna',
    'rakhte', 'hota', 'hote', 'hoti', 'hain', 'h', 'he', 'ho', 'wala', 'wale',
    'wali', 'suno', 'acha', 'achha', 'accha', 'umm', 'bhai', 'jaldi', 'ek',
    'phir', 'fir', 'lagao', 'laga', 'lagana', 'hatao', 'hata', 'hatana', //
    'bilkul', 'completely', 'fully', 'anymore', 'again', 'longer', 'these',
    'those', 'things', 'thing', 'option', 'button', 'karwao', 'wapas',
    'लगाओ', 'हम', 'मुझे', 'है', 'हैं', 'का', 'की', 'के', 'में', 'से', 'पर',
    'नहीं', 'नही', 'मत', 'करना', 'करते', 'चाहिए', 'यह', 'ये', 'वो',
  };

  SetupHeard _read(String text, ShopOption? asking) {
    // "Haan likho Gupta General Store": the name begins after "write".
    final said = asking is TextOption
        ? text.trim().replaceFirst(_writeIt, '')
        : text.trim();
    if (said.isEmpty) return const HeardNothing();
    final low = _plain(said);
    if (_stops.contains(low)) return const HeardStop();
    if (saysLater(said)) return const HeardSkip();

    // A question about something is never an answer: "what is a UPI ID?" must
    // not be saved as one. "When 5 are left" is one, to a question that asks
    // when.
    final asks =
        _asksAbout(said) &&
        !(asking is ChoiceOption &&
            low.startsWith('when ') &&
            asking.read(low, shop).isAnswer);
    if (asks) {
      final about = optionsNamedIn(low);
      if (about.isNotEmpty) return HeardAbout(about.take(2).toList());
      if (asking != null && low.split(' ').length <= 6) {
        return HeardAbout([asking]);
      }
      return const HeardNothing();
    }

    if (asking != null && _saysNone(low, asking)) return const HeardNone();
    if (asking is ChoiceOption) {
      // Word for word one of the answers. "No discount" is one, and else an order.
      if (asking.named(low) case final value?) return HeardAnswer(value);
    }
    final changes = changesIn(said);
    if (asking == null) {
      return changes.isEmpty
          ? const HeardNothing()
          : HeardChanges(changes, missed: _missedIn(said, changes));
    }

    // "Is GST inside them?" has two answers of its own, and yes and no are the
    // same two.
    if (asking is ChoiceOption && asking.choices.containsKey(true)) {
      if (novaSaidYes(said)) return const HeardAnswer(true);
      if (novaSaidNo(said)) return const HeardAnswer(false);
    }

    // A plain yes or no belongs to the question. To one that wants a name or a
    // number, "no" means there is none.
    if (novaSaidNo(said)) {
      // "Wait", "wrong", "leave it for now" are a no to being asked just now,
      // and not to the thing itself.
      final no = switch (asking) {
        SwitchOption() => false,
        ChoiceOption(:final forNo) => forNo,
        _ => null,
      };
      if (no != null) {
        final words = low.split(' ');
        return _plainNos.any(words.contains) && !_now.any(words.contains)
            ? HeardAnswer(no)
            : const HeardSkip();
      }
      return asking.none.isNotEmpty ? const HeardNone() : const HeardSkip();
    }
    if (asking is SwitchOption || asking is PageOption) {
      if (novaSaidYes(said) || _isYes(low)) return const HeardAnswer(true);
    }

    final own = changes.where((c) => c.option.id == asking.id).firstOrNull;
    if (own != null) {
      return changes.length == 1
          ? HeardAnswer(own.value)
          : HeardChanges(changes, missed: _missedIn(said, changes));
    }
    if (asking is SwitchOption && _denies(said, asking)) {
      return const HeardAnswer(false);
    }
    final open = asking is TextOption || asking is ListOption;
    if (open) {
      // Whatever is said here would do for a name or a line on the bill, and a
      // shop was called "Ask me later". So first what is said to Nova herself.
      if (_asItIs.contains(low) || novaSaidYes(said)) {
        final now = asking.value(shop);
        if (now != null) {
          return HeardAnswer(asking is ListOption ? const <String>[] : now);
        }
        return asking.none.isNotEmpty && asking.id == 'bill.lastLine'
            ? const HeardNone()
            : const HeardNothing();
      }
      if (changes.isEmpty &&
          (_toNova.hasMatch(low) ||
              (asking is ListOption && _takesOff.hasMatch(low)) ||
              // "The address is not on the bill" says nothing about where it is.
              (_leads(low, asking) && _faulty.hasMatch(low)))) {
        return const HeardNothing();
      }
    }
    final read = asking.read(said, shop);
    if (changes.isNotEmpty) {
      // Anything at all can be a shop's name or its street, so at those only a
      // plain command is taken for one, or a line with a setting and nothing
      // else in it: "GST 18%". What cannot be the answer never hides one.
      if (!open ||
          !read.isAnswer ||
          _commands.hasMatch(low) ||
          // An address may have a bank and a phone number in it.
          changes.any((c) => c.option is TextOption && _leads(low, c.option)) ||
          _isOnlySettings(said, asking)) {
        return HeardChanges(changes, missed: _missedIn(said, changes));
      }
    }
    if (read.isAnswer) return HeardAnswer(read.value!);
    if (read.problem case final problem?) return HeardWrong(problem);
    return const HeardNothing();
  }

  /// Whether [said] is about settings and nothing else, and so no answer to the
  /// open question. "Udhaar band hai" is also what many a shop has printed as the
  /// last line of its bills, so there it takes a number: "GST 18%".
  bool _isOnlySettings(String said, ShopOption asking) {
    final only = onlyChangesIn(said);
    return asking.part == SetupPart.bills && asking.none.isNotEmpty
        ? only.any((c) => c.option is ChoiceOption)
        : only.isNotEmpty;
  }

  /// [changes] with everything that comes or goes with them. "GST 18%" in a
  /// shop without GST turns GST on first; cashier shifts need a counter; without
  /// bills there is no counter either. All of it is on the card, so nothing
  /// changes that was not shown, and all of it is undone.
  List<SetupChange> withNeeds(List<SetupChange> changes) {
    final result = <SetupChange>[];
    bool has(String id) =>
        [...result, ...changes].any((c) => c.option.id == id);
    void add(String need, bool on) {
      if (shop.hasNeed(need) == on || has(need)) return;
      result.add(SetupChange(ShopOptions.byId(need)!, on));
    }

    for (final change in changes) {
      final option = change.option;
      final wanted = switch (option) {
        NeedOption() when change.value == true => option.id,
        NeedOption() => null,
        _ => option.need,
      };
      if (wanted != null) {
        // What it stands on first.
        for (final id in _inOrder(BusinessNeeds.withRequirements([wanted]))) {
          if (id != option.id) add(id, true);
        }
      } else if (option is NeedOption) {
        final now = shop.needs.active;
        final gone = now.difference(BusinessNeeds.without(now, option.id));
        for (final id in _inOrder(gone).reversed) {
          if (id != option.id) add(id, false);
        }
      }
      result.add(change);
    }
    return result;
  }

  /// [needs] with each after what it needs.
  static List<String> _inOrder(Set<String> needs) => [
    for (final need in BusinessNeeds.all)
      if (needs.contains(need.id)) need.id,
  ];

  // ---------------------------------------------------------------------------
  // Changes
  // ---------------------------------------------------------------------------

  /// The settings [text] plainly asks to change, each at most once.
  List<SetupChange> changesIn(String text) =>
      _asksAbout(text) ? const [] : withNeeds(_changesIn(text));

  List<SetupChange> _changesIn(String text) {
    final list = _listChange(text);
    if (list != null) return [list];
    final whole = _oneChange(text);
    final parts = text.split(_between);
    if (parts.length < 2) return [?whole];

    // "Turn on expiry and barcode": the verb is only said once.
    final found = <SetupChange>[];
    bool? lastVerb;
    for (final part in parts) {
      final verb = _verbIn(_plain(part));
      final change =
          _oneChange(part) ??
          // Not for "GST 180%", which wants something else than GST turned on.
          (verb == null && lastVerb != null && !_notPlain.hasMatch(_plain(part))
              ? _switchChange(_plain(part), lastVerb)
              : null);
      if (change != null &&
          found.every((c) => c.option.id != change.option.id)) {
        found.add(change);
      }
      // Only a verb that was about a setting goes on to the next one: "we do not
      // have a shop, only home delivery" is no no to delivery.
      if (change != null) lastVerb = verb ?? lastVerb;
    }
    if (found.length > 1) return found;
    // The verb of one half says nothing about a name in the other: "we repair
    // phones, we do not sell".
    if (whole?.option is SwitchOption) return found;
    // "Sharma and Sons" is one name.
    return whole == null ? found : [whole];
  }

  /// What stands between two wishes in one line.
  static final RegExp _between = RegExp(
    r'\s*(?:[,;\n]|\band\b|\baur\b|\bphir\b)\s*',
    caseSensitive: false,
  );

  /// The parts of [text] that sound like a wish and led to none of [changes]:
  /// "GST 180%" in "turn on expiry and GST 180%". They are said back, so that
  /// nobody takes them for done.
  List<String> _missedIn(String text, List<SetupChange> changes) {
    // A name or a list of names may have an "and" in it.
    if (changes.any((c) => c.option is TextOption || c.option is ListOption)) {
      return const [];
    }
    final made = {for (final c in changes) c.option.id};
    return [
      for (final part in text.split(_between).map((p) => p.trim()))
        if (part.isNotEmpty)
          if (optionsNamedIn(_plain(part)) case final named
              when named.isEmpty
                  ? _commands.hasMatch(_plain(part)) && !novaSaidYes(part)
                  : !named.any((o) => made.contains(o.id)))
            part,
    ];
  }

  SetupChange? _oneChange(String text) {
    final low = _plain(text);
    final typed = _typedValue(text, low);
    if (typed != null) return typed;

    final number = ChoiceOption.numberIn(low);
    if (number != null) {
      final change = _numberChange(text, low, number);
      if (change != null) return change;
    }
    final choice = _choiceChange(low);
    if (choice != null) return choice;
    return _switchChange(low, _verbIn(low) ?? (_isPlainNo(low) ? false : null));
  }

  /// "No discounts", "udhaar nahi": the word no and the name of a switch, with
  /// nothing else that would make it a sentence about something.
  bool _isPlainNo(String low) {
    final name = _plainNo.firstMatch(low);
    final said = name?.group(1) ?? name?.group(2);
    if (said == null) return false;
    final option = _best(said, (o) => o is SwitchOption);
    return option != null && _nameIn(said, option) == said;
  }

  /// "Turn on expiry dates", "barcode band karo", "we do not give credit".
  SetupChange? _switchChange(String low, bool? on) {
    // "Remove GST from the bill": the bill is where, and GST is what.
    final option =
        _best(low, (o) => o is SwitchOption && o.id != 'billing') ??
        _best(low, (o) => o is SwitchOption);
    if (option == null) return null;
    // "Turn off GST on credit bills" names two, and means neither as a whole.
    if (optionsNamedIn(
      low,
    ).any((o) => o is SwitchOption && o.id != option.id && o.id != 'billing')) {
      return null;
    }
    // "Hide amounts" is the name of a setting, not an order to turn it off:
    // what is asked is in the words around the name.
    final name = _nameIn(low, option);
    if (_verbIn(name) == null) {
      return on == null ? null : SetupChange(option, on);
    }
    final around = low.replaceFirst(name, ' ');
    return SetupChange(option, _verbIn(around) ?? !_not.hasMatch(around));
  }

  /// "GST 18%", "make credit days 15", "low stock limit 5".
  SetupChange? _numberChange(String text, String low, num number) {
    final option = _best(
      low,
      (o) =>
          (o is ChoiceOption && o.other != null) ||
          (o is ChoiceOption && o.choices.keys.every((k) => k is num)) ||
          (o is TextOption && o.keyboard == TextInputType.number),
    );
    if (option == null) return null;
    // "GST" alone names both the rate and the switch, and "we had 18 GST bills"
    // is about neither: it takes a % or a word that asks for a change.
    // And "bill number 24" is a bill somebody looks for, not the next one.
    final asksForIt =
        text.contains('%') ||
        _sets.hasMatch(low) ||
        (option.canGoBack
            ? _short(low, option)
            : _past.hasMatch(low) || low.contains('next'));
    if (!asksForIt) return null;
    // Read with the words around it, not as the bare number: "1 month", "the
    // last one was 240", and an account number that begins with zeros.
    final read = option.read(text, shop);
    return read.isAnswer ? SetupChange(option, read.value!) : null;
  }

  /// "Dark mode", "make the words very big".
  SetupChange? _choiceChange(String low) {
    final option = _best(low, (o) => o is ChoiceOption && !o.long);
    if (option is! ChoiceOption) return null;
    // The longest one that is there: "very big" is not "big". Numbers are read
    // elsewhere, but for the one that is said without any: "no limit".
    final hits = [
      for (final MapEntry(:key, :value) in option.choices.entries)
        if (_plain(value) case final label
            when (key is! num || _not.hasMatch(label)) && _has(low, label))
          (label, key),
    ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
    if (hits.isEmpty) return null;
    final (label, value) = hits.first;
    // "Not dark" names what is not wanted. The no in "no limit" is a part of
    // what is.
    final around = low.replaceFirst(label, ' ');
    if (_verbIn(around) == false || _not.hasMatch(around)) return null;
    // "Dark" is a choice and the name of its setting in one. Alone it means the
    // screen; in "we sell dark chocolate" it means the chocolate.
    final name = _nameIn(low, option);
    if (option.choices.values.any((label) => _plain(label) == name) &&
        !_sets.hasMatch(low) &&
        low.replaceFirst(name, ' ').trim().split(RegExp(r'\s+')).length > 1) {
      return null;
    }
    if (!_sets.hasMatch(low) && _verbIn(low) == null && !_short(low, option)) {
      return null;
    }
    return SetupChange(option, value);
  }

  /// "Change the shop name to Sharma Store", "my UPI is sharma@okaxis".
  SetupChange? _typedValue(String text, String low) {
    final named = _best(low, (o) => o is TextOption);
    if (named is! TextOption) return null;
    if (named.keyboard == TextInputType.number) return null;
    final after = _valueAfter(text, named);
    if (after == null) return null;
    final read = named.read(after, shop);
    return read.isAnswer ? SetupChange(named, read.value!) : null;
  }

  /// What follows "to", "is" or ":" after the name of [option].
  static String? _valueAfter(String text, TextOption option) {
    for (final word in _names(option)) {
      final match = RegExp(
        '(?:^|[^\\p{L}\\p{N}])${RegExp.escape(word)}'
        r'(\s*(?:should\s+be|badal\s*kar|ko|to|is|as|hai|:|=|-)\s+|\s*[:=]\s*'
        r'|\s+)(.+)$',
        caseSensitive: false,
        unicode: true,
        dotAll: true,
      ).firstMatch(text);
      // With nothing in between ("GST number 27ABC..."), only a value that can
      // be checked is safe to take.
      if ((match?.group(1)?.trim().isEmpty ?? false) && option.check == null) {
        continue;
      }
      final value = match
          ?.group(2)
          ?.replaceFirst(
            RegExp(
              r'\s+(?:kar\s*(?:do|dijiye)?|karo|please|hai)[.!]*$',
              caseSensitive: false,
            ),
            '',
          )
          .replaceAll(RegExp(r'''^["'“”]+|["'“”.!]+$'''), '')
          .trim();
      if (value == null || value.isEmpty) continue;
      // "The address is wrong" says nothing about the right one, and in
      // "opposite State Bank - MG Road" the dash is no "is".
      if (option.check == null && _complaint.hasMatch(value)) continue;
      if (match?.group(1)?.trim() == '-' && !_leads(_plain(text), option)) {
        continue;
      }
      return value;
    }
    return null;
  }

  static final RegExp _complaint = RegExp(
    r'^(?:not|wrong|missing|galat|changed|same|closed|open|nahi|nahin|old|'
    r'incorrect|too)\b',
    caseSensitive: false,
  );
  static final RegExp _faulty = RegExp(
    r'\b(?:is|are|hai) (?:not|wrong|missing|galat|changed|same|old|incorrect)\b|'
    r'\b(?:galat|wrong|purana|same)(?: hai)?$',
  );

  /// Whether the line begins with [option]: "my phone number is …".
  static bool _leads(String low, ShopOption option) {
    final start = low.replaceFirst(
      RegExp(
        r'^(?:(?:please|change|set|update|the|my|our|mera|meri|hamara|'
        r'hamari|shop|nova|hey) )+',
      ),
      '',
    );
    return _plainNames(option).any(
      (name) =>
          _has(start, name) && start.startsWith(name) ||
          _has(low, name) && low.startsWith(name),
    );
  }

  /// "Add units box and dozen", "add a category called Frozen".
  SetupChange? _listChange(String text) {
    final match = RegExp(
      r'^\s*(?:please\s+)?(?:add|jodo|jod\s+do)\s+(?:an?\s+|the\s+|new\s+|these\s+)*(.+)$',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(text);
    if (match == null) return null;
    final rest = match.group(1)!;
    for (final option in ShopOptions.all.whereType<ListOption>()) {
      if (!option.applies(shop)) continue;
      for (final word in _names(option)) {
        final named = RegExp(
          '^${RegExp.escape(word)}'
          r'\s*(?:called|named|like|:|-)?\s+(.+)$',
          caseSensitive: false,
          dotAll: true,
        ).firstMatch(rest);
        // "Add Frozen to categories."
        final last = RegExp(
          r'^(.+?)\s+(?:to|in|as)\s+(?:my\s+|the\s+|an?\s+)*'
          '${RegExp.escape(word)}[.!]?\$',
          caseSensitive: false,
          dotAll: true,
        ).firstMatch(rest);
        final names = ListOption.namesIn(
          (named ?? last)?.group(1)?.replaceAll(RegExp(r'[.!]+$'), '') ?? '',
        );
        if (names.isNotEmpty) {
          return SetupChange(option, option.tidied(names, shop));
        }
      }
    }
    return null;
  }

  /// [changesIn], only when the line is about settings and nothing else.
  ///
  /// Nova's own chat is about the whole shop. "GST 5%" is a setting there, but
  /// "GST of Tata Salt 5%" is about one product and "add category Frozen" is
  /// something she does already. So whatever is left over once the settings,
  /// their values and the small words are taken out means: not for here.
  List<SetupChange> onlyChangesIn(String text) {
    final now = [
      for (final change in changesIn(text))
        if (!isAlready(change.option, change.value, shop)) change,
    ];
    if (now.isEmpty || now.any((c) => c.option is ListOption)) return const [];
    var rest = _plain(text);
    for (final change in now) {
      if (change.option is TextOption) {
        // Up to the end of the line, however long it was.
        final at = rest.indexOf(_plain('${change.value}'));
        if (at >= 0) rest = rest.substring(0, at);
      } else {
        rest = rest.replaceAll(
          _plain(change.option.say(change.value, shop)),
          ' ',
        );
      }
      for (final name in _plainNames(change.option)) {
        if (_has(rest, name)) rest = rest.replaceFirst(name, ' ');
      }
    }
    final left = [
      for (final word in rest.split(RegExp(r'\s+')))
        if (word.isNotEmpty &&
            !_small.contains(word) &&
            // A number that no setting took is a bill's or an order's.
            !(RegExp(r'^[\d.%]+$').hasMatch(word) &&
                now.any((c) => c.option is! SwitchOption)))
          word,
    ];
    return left.isEmpty ? now : const [];
  }

  /// Words that carry an order without being about anything.
  static const _small = {
    'please', 'the', 'my', 'our', 'a', 'an', 'to', 'is', 'it', 'on', 'off', //
    'turn', 'switch', 'set', 'change', 'make', 'put', 'keep', 'update', 'and',
    'should', 'be', 'enable', 'disable', 'start', 'stop', 'activate', 'show',
    'only', 'default', 'usual', 'new', 'now', 'number',
    'mode', 'in', 'for', 'of', 'app', 'nova', 'hey', 'days', 'day', 'percent',
    'kar', 'karo', 'kardo', 'do', 'ko', 'ka', 'ki', 'ke', 'hai', 'band',
    'chalu', 'shuru', 'rakho', 'aur', 'mera', 'meri', 'hamara', 'badlo',
    'चालू', 'बंद', 'करो', 'कर', 'दो', 'को',
  };

  /// A change somebody else worked out, if it is one that can be made here:
  /// the setting exists and fits this shop, and the value is of its kind.
  ///
  /// Null when it is already so, unless [same] asks for it anyway.
  static SetupChange? changeOf(
    String id,
    Object? raw,
    ShopSettings shop, {
    bool same = false,
  }) {
    final option = ShopOptions.byId(id);
    if (option == null || raw == null || !option.fits(shop)) return null;
    final Object? value = switch (option) {
      SwitchOption() => raw is bool ? raw : option.read('$raw', shop).value,
      // A number is one that was said: "0" for a helper's discount is none at
      // all, though the shop keeps a 0 for "no limit".
      ChoiceOption() when raw is num =>
        option.read(ChoiceOption.plain(raw), shop).value,
      ChoiceOption() =>
        option.choices.keys.where((k) => k == raw).firstOrNull ??
            option.read('$raw', shop).value,
      TextOption() => option.read('$raw', shop).value,
      ListOption() =>
        raw is List
            ? option.tidied([
                for (final name in raw)
                  if ('$name'.trim().isNotEmpty) '$name'.trim(),
              ], shop)
            : option.read('$raw', shop).value,
      PageOption() => null,
    };
    if (value == null || (value is List && value.isEmpty)) return null;
    if (!same && isAlready(option, value, shop)) return null;
    return SetupChange(option, value);
  }

  /// Whether [option] is set to [value] now, so that saving would do nothing.
  static bool isAlready(ShopOption option, Object value, ShopSettings shop) {
    if (option is ListOption) {
      final have = {for (final n in option.items(shop)) n.toLowerCase()};
      return (value as List).every((n) => have.contains('$n'.toLowerCase()));
    }
    return option.value(shop) == value;
  }

  // ---------------------------------------------------------------------------
  // Finding the setting
  // ---------------------------------------------------------------------------

  /// The options [low] names, the longest name first.
  List<ShopOption> optionsNamedIn(String low) {
    final scored =
        <(int, int, ShopOption)>[
          for (final (i, option) in ShopOptions.all.indexed)
            if (_score(low, option) case final n when n > 0) (n, i, option),
        ]..sort(
          (a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : b.$1.compareTo(a.$1),
        );
    // "The words above the signature" has "the words" in it, which are another
    // setting. What a longer name has taken does not name a second one.
    var rest = low;
    final taken = <String>{};
    final named = <ShopOption>[];
    for (final (_, _, option) in scored) {
      final name = _nameIn(low, option);
      if (!taken.contains(name) && _score(rest, option) == 0) continue;
      named.add(option);
      if (taken.add(name)) rest = rest.replaceAll(name, '|');
    }
    return named;
  }

  /// The one option of the right kind that [low] names, or null when two are
  /// named equally well: then only a person can say.
  ShopOption? _best(String low, bool Function(ShopOption o) kind) {
    ShopOption? best;
    var top = 0;
    var tied = false;
    for (final option in ShopOptions.all) {
      // Off because of another one is still something to turn on.
      if (!kind(option) || !option.fits(shop) || !_canHave(option.need)) {
        continue;
      }
      final score = _score(low, option);
      if (score == 0) continue;
      if (score > top) {
        (best, top, tied) = (option, score, false);
      } else if (score == top) {
        tied = true;
      }
    }
    return tied ? null : best;
  }

  /// Whether the plan has anything of [need].
  bool _canHave(String? need) =>
      need == null || ShopOptions.byId(need)!.fits(shop);

  static Iterable<String> _names(ShopOption option) =>
      {...option.words, option.title.toLowerCase()}.toList()
        ..sort((a, b) => b.length.compareTo(a.length));

  /// [_names] the way [_plain] leaves a line, the longest first. Every line is
  /// held against all of them, so they are worked out once.
  static List<String> _plainNames(ShopOption option) =>
      _named[option.id] ??= [for (final name in _names(option)) _plain(name)]
        ..sort((a, b) => b.length.compareTo(a.length));
  static final _named = <String, List<String>>{};

  static int _score(String low, ShopOption option) =>
      _nameIn(low, option).length;

  /// The longest name of [option] that is in [low].
  static String _nameIn(String low, ShopOption option) =>
      _plainNames(option).firstWhere((n) => _has(low, n), orElse: () => '');

  /// Hardly anything is said but the setting and its value: "gst 18".
  static bool _short(String low, ShopOption option) {
    final rest = low.replaceFirst(_nameIn(low, option), ' ').trim();
    return rest.isEmpty || rest.split(RegExp(r'\s+')).length <= 2;
  }

  // ---------------------------------------------------------------------------
  // Words
  // ---------------------------------------------------------------------------

  static String _plain(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r"['’]"), '')
      .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}@.%\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'(?<!\d)\.|\.(?!\d)'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Whether [phrase] is in [text] as whole words. Both are [_plain].
  static bool _has(String text, String phrase) {
    if (phrase.isEmpty) return false;
    bool ends(int at) =>
        at < 0 || at >= text.length || ' @.%|'.contains(text[at]);
    for (
      var at = text.indexOf(phrase);
      at >= 0;
      at = text.indexOf(phrase, at + 1)
    ) {
      if (ends(at - 1) && ends(at + phrase.length)) return true;
    }
    return false;
  }

  static final RegExp _offWords = RegExp(
    r'\b(?:(?:turn|switch)(?: (?!on\b)\w+){0,4} off|disable|deactivate|'
    r'stop|stopped|remove|hide|band|hatao|hata do|no need|not need|'
    r'(?:dont|do not|doesnt|never|no longer) (?:\w+ )?(?:need|want|use|give|do|sell|have|show|make|take|track|charge|keep|accept|turn on|switch on|start|enable)|'
    r'nahi chahiye|nahin chahiye|nahi karte|nahi dete)\b|बंद|नहीं चाहिए|हटाओ',
  );
  static final RegExp _onWords = RegExp(
    r'\b(?:(?:turn|switch)(?: (?!off\b)\w+){0,4} on|enable|activate|start|'
    r'chalu|shuru|on karo|on kar do|laga do|chahiye|i want|we want|i need|'
    r'we need|we also|i also|we do|we give|we take|we sell|we have|we use|'
    r'i give|show)\b|चालू|चाहिए|शुरू',
  );

  /// "The last bill number was 240."
  static final RegExp _past = RegExp(
    r'\b(?:last|previous|was|pichla|pichhla|tha|tak)\b',
  );
  static final RegExp _not = RegExp(
    r'\b(?:dont|doesnt|do not|never|no|not|mat|nahi|nahin|nhi|nai|without|'
    r'cannot|cant)\b|मत|नहीं|नही|बिना',
  );

  /// More in it than the name of a thing.
  static final RegExp _notPlain = RegExp('${_not.pattern}|\\d');

  /// "Only one place", "one size only", "ek hi dukaan". Not more than one, which
  /// is what is asked about places and sizes.
  static final RegExp _onlyOne = RegExp(
    r'\b(?:only|just|sirf|bas) (?:one|1|ek)\b|'
    r'\b(?:one|1|ek) (?:\w+ )?(?:only|hi)\b|सिर्फ एक|एक ही',
  );
  static final RegExp _onlyOneOfIt = RegExp(
    r'\b(?:only|just|sirf|bas) (?:one|1|ek)(?: hi)? '
    r'(?:place|shop|dukaan|dukan|jagah|branch|store|location|size|type)\b|'
    r'\b(?:one|1|ek)(?: hi)? '
    r'(?:place|shop|dukaan|dukan|jagah|branch|store|location|size|type)'
    r' (?:only|hi)\b|\b(?:one|1|ek) hi '
    r'(?:place|shop|dukaan|dukan|jagah|branch|store|location|size|type)\b',
  );
  static final RegExp _plainNo = RegExp(
    r'^no (.+)$|^(.+) (?:nahi|nahin|nahi hai|nahin hai)$',
  );

  /// Whether [low] says that there is none of what [asking] wants: "I do not
  /// have UPI", "koi nahi", "no phone number". Only the words of saying so and
  /// the name of the thing may be in it. "We do not take goods back" is a last
  /// line for a bill, and not the lack of one.
  static bool _saysNone(String low, ShopOption asking) {
    if (asking.none.isEmpty) return false;
    if (low == _plain(asking.none)) return true;
    var rest = low;
    for (final name in _plainNames(asking)) {
      if (_has(rest, name)) rest = rest.replaceFirst(name, ' ');
    }
    final left = rest.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return left.any(_lacking.contains) &&
        left.every((w) => _lacking.contains(w) || _around.contains(w));
  }

  static const _lacking = {
    'no', 'none', 'nothing', 'nil', 'dont', 'not', 'havent', 'without', //
    'blank', 'empty', 'nahi', 'nahin', 'nai', 'bina', 'nobody', 'alone',
    'only', 'just', 'akela', 'akele', 'akeli', 'नहीं', 'नही', 'बिना', 'अकेला',
  };
  static const _around = {
    'i', 'we', 'my', 'our', 'us', 'do', 'have', 'use', 'want', 'need', //
    'keep', 'got', 'has', 'is', 'are', 'there', 'a', 'an', 'any', 'one', 'it',
    'that', 'this', 'the', 'yet', 'number', 'id', 'on', 'leave', 'work', //
    'works', 'working', 'am', 'im', 'myself', 'else', 'here', 'with', 'mere',
    'mera', 'meri', 'mein', 'me', 'hi', 'hoon', 'hun', 'hu', 'hamare',
    'hamara', 'hum', 'main', 'paas', 'koi', 'kuch', 'kuchh', 'hai', 'hain',
    'he', 'ji', 'karte', 'karta', 'rakhte', 'rakhta', 'chahiye', 'please',
    'मेरे', 'पास', 'कोई', 'कुछ', 'है', 'हैं', 'चाहिए',
  };

  /// How an order starts, or ends.
  static final RegExp _commands = RegExp(
    r'^(?:(?:please|(?:i|we) (?:want|need|would like) to) )*'
    r'(?:turn|switch|set|change|make|enable|disable|start|stop|'
    r'activate|remove|hide|we also|i also|we do|we dont|i dont|no need)\b|'
    r'\b(?:karo|kar do|kardo|chalu|chahiye|band)$',
  );
  static final RegExp _sets = RegExp(
    r'\b(?:set|change|make|put|keep|update|should be|to|is|kar do|karo|kardo|'
    r'rakho|rakh do|badlo|badal do|only|allow|give)\b|करो|कर दो|रखो|बदलो',
  );

  /// Whether [low] asks to turn something on or off, or null for neither.
  ///
  /// Null as well when it says both, or has a "not" that belongs to neither: "we
  /// have no GST number" once turned GST on. What is not sure goes to the
  /// assistant, or is asked again.
  static bool? _verbIn(String low) {
    if (_notYet.hasMatch(low)) return null;
    // "I want to stop credit": what is wanted is to stop.
    final said = low.replaceAll(_wantsTo, ' ');
    final rest = said.replaceAll(_offWords, ' ');
    final off = rest != said;
    final on = _onWords.hasMatch(rest);
    final not = _not.hasMatch(rest) || _onlyOne.hasMatch(rest);
    if (off) return on || not || _yesFirst.hasMatch(low) ? null : false;
    return on && !not ? true : null;
  }

  static final RegExp _wantsTo = RegExp(
    r'\b(?:i|we) (?:(?:also|now|just) )?(?:(?:want|need|like|would like) to|have) '
    r'(?=(?:turn|switch|stop|stopped|remove|removed|hide|disable|disabled|'
    r'deactivate|close|closed)\b)',
  );

  /// "We have applied for GST, not yet got it."
  static final RegExp _notYet = RegExp(
    r'\b(?:not yet|applied|apply kiya|in process|abhi tak nahi|'
    r'abhi tak nahin)\b',
  );

  static final RegExp _yesFirst = RegExp(
    r'^(?:yes|yeah|haan|han|ha|ji)\b|^हाँ|^हां|^जी',
  );

  /// "Yes we do", "haan dete hain": a yes with more behind it, and no "but".
  static bool _isYes(String low) =>
      _yesFirst.hasMatch(low) &&
      !_not.hasMatch(low) &&
      !_offWords.hasMatch(low) &&
      !_but.hasMatch(low);

  static final RegExp _but = RegExp(r'\b(?:but|lekin|magar|only)\b|लेकिन|मगर');

  /// Whether [said] says that there is none of [option] here: "we sell only
  /// cash, not on credit", "GST chalu nahi hai". The "not" has to stand by its
  /// name, in the same part of the sentence.
  static bool _denies(String said, SwitchOption option) {
    final low = _plain(said);
    if (_notYet.hasMatch(low)) return false;
    if (const {'locations', 'variants'}.contains(option.id) &&
        _onlyOneOfIt.hasMatch(low)) {
      return true;
    }
    if (RegExp(r'^(?:no|nope|nahi|nahin|nhi|nai)\b|^नहीं').hasMatch(low) &&
        !RegExp(r'\b(?:problem|issue|doubt|tension)\b').hasMatch(low) &&
        !_onWords.hasMatch(low.replaceAll(_offWords, ' '))) {
      return true;
    }
    if (_but.hasMatch(low.replaceAll('only', ' '))) return false;
    for (final part in said.split(RegExp(r'[,;.\n]'))) {
      final words = _plain(part).split(' ');
      if (_offWords.hasMatch(words.join(' '))) continue;
      for (final name in _plainNames(option)) {
        final at = _placeOf(name.split(' '), words);
        if (at < 0) continue;
        final from = at - 3 < 0 ? 0 : at - 3;
        final to = at + name.split(' ').length + 3;
        if (words
            .sublist(from, to > words.length ? words.length : to)
            .any(_nots.contains)) {
          return true;
        }
      }
    }
    return false;
  }

  static int _placeOf(List<String> name, List<String> words) {
    for (var i = 0; i + name.length <= words.length; i++) {
      var j = 0;
      while (j < name.length && words[i + j] == name[j]) {
        j++;
      }
      if (j == name.length) return i;
    }
    return -1;
  }

  static const _nots = {
    'no', 'not', 'nahi', 'nahin', 'nhi', 'nai', 'without', 'never', 'dont', //
    'doesnt', 'mat', 'bina', 'नहीं', 'नही', 'मत', 'बिना',
  };
  static const _plainNos = {
    'no', 'nope', 'nahi', 'nahin', 'nhi', 'nai', 'na', 'naa', 'mat', 'dont', //
    'band', 'नहीं', 'नही', 'ना', 'नो', 'मत', 'बंद',
  };

  /// "Not now" is not a no.
  static const _now = {'abhi', 'now', 'अभी'};

  static final RegExp _about = RegExp(
    r'^(?:what|whats|how|where|wheres|why|which|when|who|explain|tell me about|'
    r'show me|is there|can i|can it|does it|do you have|kya|'
    r'kaise|kahan|kidhar|kyu|kyun|kyon|'
    r'(?:ye|yeh|yah|is|iska|isko|isme|isse) (?:kya|kyu|kyun|kyon))\b|'
    r'\b(?:kyu|kyun|kyon) (?:chahiye|zaroori|puch|pooch)\w*|'
    r'\b(?:kya hai|kya hota hai|kya he|kahan hai|kidhar hai|kaise (?:kare|karu|'
    r'karna|chalta|hota)\w*|meaning)\b|'
    // "Matlab" alone is "I mean", and starts half of what is said out loud.
    r'\b(?:ka|ki|ke|kya|iska|uska) matlab\b|\bmatlab (?:kya|batao|bataiye|'
    r'samjhao|samjhaiye)\b|क्या है|कहाँ|कैसे|का मतलब|मतलब क्या|क्यों',
  );

  /// "Ok", "done", "same": it is right the way it is.
  static bool saysAsItIs(String text) =>
      _asItIs.contains(_plain(text)) || novaSaidYes(text);

  /// What stands on the button of a card, and the ways to say it.
  static bool saysChangeIt(String text) => const {
    'change it', 'change', 'yes change it', 'change it please', 'do it', //
    'change karo', 'change kar do', 'badal do', 'badlo', 'kar do', 'karo',
    'बदल दो', 'बदलो', 'कर दो',
  }.contains(_plain(text));

  /// "Later", "leave it", "not now": nothing for the moment.
  static bool saysLater(String text) {
    final low = _plain(text);
    return _skips.contains(low) || _later.hasMatch(low);
  }

  static bool _asksAbout(String text) =>
      text.trim().endsWith('?') || _about.hasMatch(_plain(text));

  /// "Later", in more words than the plain ones below. The whole line has to be
  /// it: "Buy now, pay later" is a last line for a bill, and Later Cafe a shop.
  static final RegExp _later = RegExp(
    r'^(?:(?:please|abhi|ok|okay|no|i will|we will|will|ill|maybe|let me) )*'
    r'(?:(?:ask|tell|do|fill|write|add|decide|say|give|check)'
    r'(?: me| you| it| this| that)* )?'
    r'(?:later|tomorrow)(?: on| please)*$|'
    r'^(?:(?:main|mai|mein|hum|ye|yeh|isko|abhi) )*'
    r'(?:baad me(?:in)?|kal|phir kabhi|thodi der me(?:in)?)'
    r'(?: (?:karo|kar\w*|bata\w*|dekh\w*|likh\w*|denge|dunga|dungi|puch\w*|'
    r'pooch\w*|hu|hai|hain|please))*$|'
    r'^skip(?: it| this| that| karo| kar do| kardo| please| for now)*$|'
    r'^next(?: question| one| wala| please)*$|'
    r'^(?:(?:mujhe|hame|abhi) )*(?:nahi|nhi|nahin) pata(?: hai| abhi)*$|'
    r'^(?:(?:mujhe|hame|abhi) )*pata (?:nahi|nhi|nahin)(?: hai| abhi)*$|'
    r'^(?:abhi )?yaad (?:nahi|nhi|nahin)(?: hai)?$|'
    r'^(?:i )?(?:dont|do not) (?:know|remember)(?: it| yet| now)*$|'
    r'^(?:(?:i am|im|i have|we have) )?not (?:decided|sure|ready)(?: yet| now)*$|'
    r'^(?:abhi )?(?:rehne|jane|chhod) do(?: abhi)?$|'
    r'^बाद में(?: \S+)?$|^(?:मुझे )?पता नहीं$|^याद नहीं$|^कल(?: \S+)?$',
  );

  /// It is right the way it is.
  static const _asItIs = {
    'same', 'same as now', 'same as before', 'keep it', 'keep that', 'keep', //
    'no change', 'no change needed',
    'as it is', 'its fine', 'it is fine', 'fine', 'thats fine', 'wahi',
    'wahi rakho', 'theek hai', 'thik hai', 'all of them', 'all', 'sab',
    'only one', 'only one place', 'done', 'save', 'ok save',
  };

  static final RegExp _writeIt = RegExp(
    r'^(?:(?:haan|han|ha|haa|ji|yes|ok|okay|achh?a|accha|umm*|hmm*|toh?|so|'
    r'well|theek hai|thik hai)[,.\s]+)*(?:likho|likh\s+(?:lo|do|dijiye|dena)|'
    r'likhiye|likhna|write(?!\s+to\b)|note\s+(?:karo|kar\s+lo))\s*[:,-]?\s+'
    r'(?=\S)',
    caseSensitive: false,
  );

  /// Said to Nova, and not to be printed on a bill. "Change within 7 days" is
  /// just what many a shop wants printed.
  static final RegExp _toNova = RegExp(
    r'^(?:(?:please|bolo|speak|talk|in) )*(?:hindi|english)'
    r'(?: (?:me|mein|main|bolo|please))*(?: (?:bolo|batao|likho))?$|'
    r'^(?:go )?back$|^undo(?: it| that| this| karo)*$|'
    r'\b(?:dont|do not|didnt|cant|cannot) understand\b|'
    r'\bsamajh (?:me(?:in)? )?(?:nahi|nhi|nahin)\b|'
    r'^(?:ye|yeh|yah|isme|isse|iska|isko) (?:kya|kyu|kyun|kyon|kitn\w+)\b|'
    r'\bhai kya$|\bzaroori hai(?: kya)?$|^why do you\b|'
    // "You write something nice": that is not what the bill should say.
    r'\b(?:aap|tum|you|nova) (?:hi|khud|decide|choose|suggest|pick|write|'
    r'likho|likh do|likh dijiye|batao|bataiye|bata do)\b|\bup to you\b|'
    r'^(?:suggest|something (?:nice|good)|kuch (?:bhi|accha|achha|acha|'
    r'badhiya))\b|'
    r'^(?:change|remove|delete|correct|hatao|badlo) (?:my |the |our |mera |meri )?'
    r'(?:shop|store|dukaan|dukan|name|phone|number|address|upi|gst|bill|email|it)'
    r'(?: (?:name|number|id|address))?$|'
    r'\b(?:galat hai|is wrong)$|^(?:galat|wrong)$|'
    r'^(?:यह|ये) (?:क्या|क्यों)|समझ (?:में )?नहीं|गलत है$',
  );

  /// "Remove snacks" is no new category of that name.
  static final RegExp _takesOff = RegExp(
    r'^(?:remove|delete|hatao|nikalo)\b|\b(?:hatao|hata do|nikalo|nikal do)$|'
    r'हटाओ$|हटा दो$',
  );

  static const _skips = {
    'pakka nahi', 'pakka nahin',
    'skip', 'skip it', 'skip this', 'next', 'next one', 'later', 'not now', //
    'i dont know', 'dont know', 'pata nahi', 'pata nahin', 'baad me', //
    'baad mein', 'not yet', 'abhi nahi', 'abhi nahin', 'ask me later',
    'aage', 'aage badho', 'chhodo', 'chodo', 'rehne do', 'leave it',
    'बाद में', 'आगे',
  };
  static const _stops = {
    'stop', 'stop here', 'bye', 'enough', 'enough for now', 'finish', //
    'exit', 'close', 'go home', 'bas', 'bas karo', 'ruko', 'i will do it later',
    'बस', 'रुको',
  };
}
