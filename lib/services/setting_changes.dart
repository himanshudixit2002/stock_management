import 'dart:async';

import '../config/shop_options.dart';
import 'setup_talk.dart';
import 'shop_settings.dart';
import 'unsent_changes.dart';

/// A few settings changed together, all of them or none, and put back again.
///
/// Used wherever settings are changed by saying so: the setup talk and Nova's
/// own chat.
class SettingChanges {
  SettingChanges(this.shop, this.changes, {this.refused})
    : before = [for (final c in changes) c.option.value(shop())],
      _answered = shop().settings.guideAnswered;

  /// The settings as they are at this moment.
  final ShopSettings Function() shop;
  final List<SetupChange> changes;

  /// What each was, in the same order, to show and to put back.
  final List<Object?> before;

  /// The setup questions that had been answered before this.
  final Set<String> _answered;

  /// Told when one that was kept for the internet is refused after all.
  final void Function(ShopOption option)? refused;

  /// Whether anything here can be put back. A bill number cannot.
  bool get canUndo => changes.any((c) => c.option.canGoBack);

  /// What [undo] had to leave as it is: a bill number, or a choice that there
  /// is no way back from. Looked up rather than assumed, so that "put back as it
  /// was" is only said of what was.
  List<ShopOption> get stays => [
    for (final (i, c) in changes.indexed)
      if (c.option is! ListOption &&
          '${c.option.value(shop()) ?? ''}' != '${before[i] ?? ''}')
        c.option,
  ];

  /// Saves all of them. When one fails, those before it are put back.
  Future<bool> make() async {
    for (final (i, change) in changes.indexed) {
      if (await _save(change.option, change.value)) continue;
      await _putBack(i);
      return false;
    }
    unawaited(
      shop().settings.markGuideAnswered([
        for (final change in changes) change.option.id,
      ]),
    );
    return true;
  }

  Future<bool> undo() async {
    final ok = await _putBack(changes.length);
    unawaited(
      shop().settings.forgetGuideAnswered([
        for (final change in changes)
          if (change.option.canGoBack && !_answered.contains(change.option.id))
            change.option.id,
      ]),
    );
    return ok;
  }

  Future<bool> _save(ShopOption option, Object value) =>
      _keep(option, option.save(shop(), value));

  Future<bool> _keep(ShopOption option, Future<bool> save) =>
      UnsentChanges.instance.keep(save, refused: () => refused?.call(option));

  /// Puts back the first [count], the last one first: a need brings others
  /// along, so the way back is the way it came.
  Future<bool> _putBack(int count) async {
    var ok = true;
    for (var i = count - 1; i >= 0; i--) {
      final option = changes[i].option;
      final was = before[i];
      if (!option.canGoBack) continue;
      if (option is ListOption) {
        final had = {
          for (final name in (was as List?) ?? const []) '$name'.toLowerCase(),
        };
        for (final name in changes[i].value as List) {
          if (had.contains('$name'.toLowerCase())) continue;
          ok = await _keep(option, option.remove(shop(), '$name')) && ok;
        }
      } else if (was != null) {
        ok = await _save(option, was) && ok;
      } else if (option is TextOption) {
        ok = await _save(option, '') && ok;
      } else if (option is ChoiceOption && option.clear != null) {
        ok = await _keep(option, option.clear!(shop())) && ok;
      }
    }
    return ok;
  }

  /// "5% to 18%", or only what it is now when it had no value.
  String describe(int i) {
    final option = changes[i].option;
    final now = shop();
    if (option is ListOption) {
      final had = {
        for (final name in (before[i] as List?) ?? const [])
          '$name'.toLowerCase(),
      };
      final fresh = [
        for (final name in changes[i].value as List)
          if (!had.contains('$name'.toLowerCase())) name,
      ];
      return 'add ${option.say(fresh, now)}';
    }
    final next = option.say(changes[i].value, now);
    final was = option.say(before[i], now);
    return was.isEmpty ? next : '$was to $next';
  }
}
