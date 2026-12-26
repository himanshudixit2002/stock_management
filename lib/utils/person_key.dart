import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import '../config/flavor.dart';

/// The key a helper gets from the owner, in place of an email and a password.
///
/// A key is a number nobody can guess ("KX7M 2QPA"), which goes along with a
/// link on WhatsApp, and six digits, which the owner tells the person. One is of
/// no use without the other, so they never travel together.
///
/// To Firebase it is an ordinary account: the number becomes an address on a name
/// of ours that has no mailbox, and the digits are the password. So no server is
/// needed for it, and nobody can ask for "a new password" by email.
class PersonKey {
  PersonKey._();

  /// No I, O, 0 and 1: it can be read aloud and typed.
  static const _signs = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static const int length = 8;
  static const int digitCount = 6;

  static final _number = RegExp('^[$_signs]{$length}\$');

  static String newNumber([Random? random]) {
    final rng = random ?? Random.secure();
    return [
      for (var i = 0; i < length; i++) _signs[rng.nextInt(_signs.length)],
    ].join();
  }

  /// Six digits, but none that somebody would try first.
  static String newDigits([Random? random]) {
    final rng = random ?? Random.secure();
    while (true) {
      final digits = [
        for (var i = 0; i < digitCount; i++) rng.nextInt(10),
      ].join();
      if (!isEasy(digits)) return digits;
    }
  }

  /// "111111", "123456", "987654", "121212".
  static bool isEasy(String digits) {
    final signs = digits.codeUnits;
    final steps = {
      for (var i = 1; i < signs.length; i++) signs[i] - signs[i - 1],
    };
    return signs.toSet().length < 3 ||
        steps.length == 1 && steps.single.abs() <= 1;
  }

  /// "KX7M 2QPA".
  static String shown(String number) => number.length == length
      ? '${number.substring(0, 4)} ${number.substring(4)}'
      : number;

  /// What somebody typed, scanned or pasted, as the number of a key. Null when
  /// there is none in it.
  static String? read(String text) {
    final link = Uri.tryParse(text.trim())?.queryParameters['key'];
    final plain = (link ?? text).toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    return _number.hasMatch(plain) ? plain : null;
  }

  // --- The account behind it ----------------------------------------------

  static String get _domain => switch (AppBrand.current) {
    AppBrand.smartshelf => 'key.smartshelfkart.com',
    AppBrand.gpb => 'key.gpbstockinventory.web.app',
  };

  static String addressOf(String number) => '${number.toLowerCase()}@$_domain';

  /// The number behind [email], or null for a real address.
  static String? numberOf(String email) {
    final at = email.lastIndexOf('@');
    if (at < 0 || email.substring(at + 1).toLowerCase() != _domain) return null;
    return read(email.substring(0, at));
  }

  static bool isKey(String email) => numberOf(email) != null;

  /// How somebody signs in, for a page: their email, or "Key KX7M 2QPA". The
  /// address behind a key says nothing to anybody.
  static String signInWords(String email) => switch (numberOf(email)) {
    null => email,
    final number => 'Key ${shown(number)}',
  };

  /// What Firebase takes for the password when [typed] belongs to [email]: the
  /// digits, for a key.
  static String secretOf(String email, String typed) =>
      switch (numberOf(email)) {
        null => typed,
        final number => passwordOf(number, typed),
      };

  /// Longer than the digits, and with one of each kind of sign, so that it stays
  /// good if the project asks for stronger passwords one day.
  static String passwordOf(String number, String digits) =>
      'Key.$digits.${number.toLowerCase()}';

  // --- The way to the app -------------------------------------------------

  /// Opens the app at the place where the digits are typed.
  static Uri linkFor(String number) =>
      _app().replace(queryParameters: {'key': number});
}

/// The link of an invite, for somebody who has an account.
class JoinLink {
  JoinLink._();

  static Uri of(String code) => _app().replace(queryParameters: {'join': code});
}

/// The code of an invitation to open a shop here: "KX7M 2QPA". It has the shape
/// of a key's number, and is as hard to guess.
///
/// Not to be mixed up with an invite into a shop that is there already
/// ([JoinLink]).
class InvitationCode {
  InvitationCode._();

  static const int length = PersonKey.length;

  static String random([Random? random]) => PersonKey.newNumber(random);

  static String shown(String code) => PersonKey.shown(code);

  /// What somebody typed or pasted: the code, the link, or the whole message with
  /// the link in it. Null when there is none in it.
  static String? read(String text) {
    final link = RegExp(r'[?&]invite=([A-Za-z0-9]+)').firstMatch(text);
    return PersonKey.read(link?.group(1) ?? text);
  }

  /// Opens the sign-up with the code already in it.
  static Uri linkFor(String code) =>
      _app().replace(queryParameters: {'invite': code});
}

/// Writes the code of an invitation as it is shown, while somebody types it: "kx7m2" is
/// "KX7M 2". Out of a link or a whole message that is pasted it takes the code.
class InvitationCodeFormatter extends TextInputFormatter {
  const InvitationCodeFormatter();

  static final _other = RegExp('[^A-Za-z0-9]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue old,
    TextEditingValue now,
  ) {
    final text = now.text;
    final signs = text.replaceAll(_other, '').toUpperCase();
    if (text.length > old.text.length + 1) {
      // Pasted. What has no code in it stays as it is, so that they see what it was.
      return switch (InvitationCode.read(text)) {
        final code? => TextEditingValue(
          text: InvitationCode.shown(code),
          selection: TextSelection.collapsed(offset: code.length + 1),
        ),
        null when signs.length > InvitationCode.length => now,
        null => _written(signs, signs.length),
      };
    }
    // There is no ninth sign, but one can be typed over what was pasted.
    if (signs.length > InvitationCode.length) {
      return text.length > old.text.length ? old : now;
    }
    final at = now.selection.end.clamp(0, text.length);
    return _written(signs, text.substring(0, at).replaceAll(_other, '').length);
  }

  /// [signs] in two groups, with the cursor after [before] of them.
  static TextEditingValue _written(String signs, int before) {
    final cut = signs.length > 4;
    return TextEditingValue(
      text: cut ? '${signs.substring(0, 4)} ${signs.substring(4)}' : signs,
      selection: TextSelection.collapsed(
        offset: cut && before > 4 ? before + 1 : before,
      ),
    );
  }
}

/// Where the app lies on the web.
Uri _app() => kIsWeb
    ? Uri(
        scheme: Uri.base.scheme,
        host: Uri.base.host,
        port: Uri.base.hasPort ? Uri.base.port : null,
        path: Uri.base.path,
      )
    : Uri.parse(switch (AppBrand.current) {
        AppBrand.smartshelf => 'https://smartshelfkart.com/app',
        AppBrand.gpb => 'https://gpbstockinventory.web.app/',
      });
