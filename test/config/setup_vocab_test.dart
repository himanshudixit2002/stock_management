import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/shop_options.dart';

/// Writes the list again instead of checking it:
/// `flutter test --dart-define=WRITE_VOCAB=true test/config/setup_vocab_test.dart`
const _write = bool.fromEnvironment('WRITE_VOCAB');

/// What the assistant's server is told about one setting.
Map<String, Object> _entry(ShopOption option) => {
  'kind': switch (option) {
    SwitchOption() => 'switch',
    ChoiceOption() => 'choice',
    TextOption(:final keyboard) when '$keyboard'.contains('number') => 'number',
    TextOption() => 'text',
    ListOption() => 'list',
    PageOption() => throw StateError('a page has no value'),
  },
  'about': '${option.title}. ${option.why}'.trim(),
  if (option is ChoiceOption && !option.long)
    'choices': [...option.choices.values],
  // Too many to tell the model, which knows the states of India by itself.
  if (option is ChoiceOption && option.long)
    'names': [...option.choices.values],
  if (option is ChoiceOption && option.other != null) 'any_number': true,
};

void main() {
  test('the assistant may pick from the same settings the app has', () {
    final file = File('rag_backend/setup_vocab.json');
    final vocab = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final settings = {
      for (final option in ShopOptions.all)
        // Needs have their own list. A page is opened, not set. And what is
        // private is only ever read on the phone.
        if (option is! NeedOption && option is! PageOption && !option.isPrivate)
          option.id: _entry(option),
    };
    // Word for word what is on the screen when somebody answers.
    final questions = {
      for (final option in ShopOptions.all)
        if (!option.isPrivate) option.id: option.ask,
    };
    if (_write) {
      file.writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert({...vocab, 'settings': settings, 'questions': questions})}\n',
      );
      return;
    }
    expect(vocab['settings'], settings);
    expect(vocab['questions'], questions);
  });
}
