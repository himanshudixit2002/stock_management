import '../utils/parse_helpers.dart';
import '../utils/person_key.dart';
import 'user_model.dart';

/// What the sign-in service knows of somebody. Only the server can read it.
class SignInAccount {
  const SignInAccount({
    required this.uid,
    this.email = '',
    this.name = '',
    this.blocked = false,
    this.verified = false,
    this.madeAt,
    this.signedInAt,
    this.seenAt,
  });

  final String uid;
  final String email;
  final String name;
  final bool blocked;

  /// The mailbox was proved to be theirs.
  final bool verified;
  final DateTime? madeAt;

  /// When they last gave their password.
  final DateTime? signedInAt;

  /// When an app of theirs was last open, to within an hour.
  final DateTime? seenAt;

  /// One row of `/api/platform/accounts`: a list, because there are many.
  static SignInAccount? fromRow(Object? row) {
    if (row is! List || row.length < 8) return null;
    DateTime? at(Object? ms) =>
        ms is num ? DateTime.fromMillisecondsSinceEpoch(ms.toInt()) : null;
    return SignInAccount(
      uid: '${row[0]}',
      email: safeString(row[1]),
      name: safeString(row[2]),
      blocked: row[3] == true,
      verified: row[4] == true,
      madeAt: at(row[5]),
      signedInAt: at(row[6]),
      seenAt: at(row[7]),
    );
  }
}

/// Everything the platform knows of one person: their record, and what the
/// sign-in service says. Either can be missing, and that is worth seeing.
class PlatformPerson {
  PlatformPerson({required this.uid, this.record, this.account})
    : _user = record == null
          ? null
          : UserModel.fromMap({...record, 'uid': uid});

  final String uid;

  /// `users/{uid}`, as it is stored.
  final Map<String, dynamic>? record;
  final SignInAccount? account;
  final UserModel? _user;

  bool get hasRecord => record != null;

  /// What they sign in with: the email of the account. The one on their record is
  /// a copy, and stands in only where the account is not known.
  String get email {
    final own = account?.email ?? '';
    return own.isEmpty ? recordEmail : own;
  }

  String get recordEmail => _user?.email.trim() ?? '';

  /// Their record names another email than the one they sign in with.
  bool get hasOtherEmail =>
      recordEmail.isNotEmpty &&
      recordEmail.toLowerCase() != email.toLowerCase();

  /// The number of the key they come in with, or null for a real email.
  String? get keyNumber => PersonKey.numberOf(email);

  /// "asha@shop.in", or "Key KX7M 2QPA".
  String get signInWords => PersonKey.signInWords(email);

  /// Their name, else what they sign in with.
  String get name {
    final own = (_user?.name ?? account?.name ?? '').trim();
    if (own.isNotEmpty) return own;
    return email.isEmpty ? 'No name' : signInWords;
  }

  String get phone => _user?.phone.trim() ?? '';
  bool get blocked => record?['blocked'] == true || (account?.blocked ?? false);
  String get blockedNote => safeString(record?['blockedNote']);

  String get companyId => _user?.companyId ?? '';
  String get companyName => _user?.companyName ?? '';
  String get role => _user?.role ?? '';
  String get roleId => _user?.roleId ?? '';

  /// The companies on their own list, the one that is open first. They write that
  /// list themselves: only the company knows whether it is so, and what is no id
  /// of a company is passed over.
  List<CompanyMembership> get shops {
    final all = [
      for (final m in _user?.companyMemberships ?? const <CompanyMembership>[])
        if (m.companyId.isNotEmpty && !m.companyId.contains('/')) m,
    ];
    return [
      for (final m in all)
        if (m.companyId == companyId) m,
      for (final m in all)
        if (m.companyId != companyId) m,
    ];
  }

  DateTime? get madeAt =>
      account?.madeAt ??
      (record?['createdAt'] == null
          ? null
          : safeTimestamp(record!['createdAt']));

  /// When they last had the app open: as the sign-in service knows it, or as the
  /// app has written it down, which it does at once for somebody new.
  DateTime? get seenAt {
    final said = account?.seenAt;
    final noted = _app['at'] == null ? null : safeTimestamp(_app['at']);
    return said == null || noted != null && noted.isAfter(said) ? noted : said;
  }

  Map<String, dynamic> get _app => safeMap(record?['app']);

  /// The version of the app they last opened, "1.0.48 on Android". Empty for
  /// apps from before it was written down.
  String get appWords {
    final app = _app;
    final version = safeString(app['version']);
    if (version.isEmpty) return '';
    return switch (safeString(app['on'])) {
      'android' => '$version on Android',
      'web' => '$version on the web',
      final other when other.isNotEmpty => '$version on $other',
      _ => version,
    };
  }
}
