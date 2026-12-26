import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '../models/platform_person_model.dart';
import '../models/role_model.dart';
import '../utils/error_helpers.dart';
import 'ai_backend.dart';

/// Something the server did not do for the platform, in words for whoever asked.
class PlatformException implements UserFacingException {
  const PlatformException(this.message, {this.code = ''});

  @override
  final String message;
  final String code;

  @override
  String toString() => message;
}

/// Whether whoever is signed in runs the platform, or could.
class PlatformStanding {
  const PlatformStanding({
    this.admin = false,
    this.level = '',
    this.claim = PlatformClaim.no,
  });

  final bool admin;
  final String level;
  final PlatformClaim claim;
}

enum PlatformClaim {
  no,

  /// It is their email, once they have proved that the mailbox is theirs.
  verify,
  ready,
}

/// How long the server takes things, so that nobody types what it refuses.
abstract final class PlatformLengths {
  static const int name = 120;
  static const int email = 200;
  static const int phone = 40;

  /// Why somebody is blocked, or a company stopped.
  static const int reason = 300;

  /// About a plan.
  static const int note = 500;
  static const int trialDays = 3650;
}

/// Everybody who can sign in, and who of them the platform belongs to. An owner
/// of the platform is out of the reach of all the others.
class AllAccounts {
  const AllAccounts(this.all, {this.owners = const {}});

  final List<SignInAccount> all;
  final Set<String> owners;
}

/// What was there already when an account was to be made for somebody.
enum AccountWas {
  /// Nothing, or one nobody ever used.
  fresh,

  /// An account nobody has proved to be theirs. Its old password is gone.
  unproved,

  /// Their own. They sign in as before.
  known;

  static AccountWas _of(Object? said, String link) => switch (said) {
    'new' => fresh,
    'new_password' => unproved,
    'known' => known,
    // A server that does not say it yet.
    _ => link.isEmpty ? known : fresh,
  };
}

/// Somebody who can sign in from now on, and how.
class NewAccount {
  const NewAccount({required this.uid, this.link = '', required this.was});

  final String uid;

  /// Where they choose a password. Empty when they need none, or when it could
  /// not be made.
  final String link;
  final AccountWas was;

  factory NewAccount._from(Map<String, dynamic> said) {
    final link = '${said['link'] ?? ''}';
    return NewAccount(
      uid: '${said['uid'] ?? ''}',
      link: link,
      was: AccountWas._of(said['account'], link),
    );
  }
}

/// How far a repair came: for how many it is [done], how many [records] went, and
/// which are [left].
typedef RepairSum = ({int done, int records, List<String> left});

/// How to give somebody a new password.
enum PasswordWay { link, temporary }

/// What came of a new password. One of them is there.
class NewPassword {
  const NewPassword({this.link = '', this.password = '', this.digits = ''});

  /// A page where they choose one themselves.
  final String link;

  /// One that was made up, to be read out.
  final String password;

  /// For a key.
  final String digits;
}

/// What somebody spent on AI in a month.
class AiSpender {
  const AiSpender({required this.id, required this.rupees, this.calls = 0});

  final String id;
  final double rupees;
  final int calls;
}

class AiMonth {
  const AiMonth({
    required this.month,
    this.total = 0,
    this.calls = 0,
    this.devices = 0,
    this.companies = const [],
    this.people = const [],
    this.usualDevice = 0,
    this.usualPerson = 0,
    this.voiceChars = 0,
    this.voiceLimit = 0,
  });

  /// `202612`.
  final String month;
  final double total;
  final int calls;
  final int devices;
  final List<AiSpender> companies;
  final List<AiSpender> people;

  /// The limits the server has by itself, in rupees a month. 0 is none.
  final double usualDevice;
  final double usualPerson;
  final int voiceChars;
  final int voiceLimit;
}

/// One thing that was looked for, and where it was found.
class PlatformCheck {
  const PlatformCheck({
    required this.id,
    this.count = 0,
    this.items = const [],
  });

  final String id;
  final int count;
  final List<PlatformCheckItem> items;
}

class PlatformCheckItem {
  const PlatformCheckItem({required this.id, this.name = '', this.detail = ''});

  final String id;
  final String name;
  final String detail;
}

class PlatformCheckup {
  const PlatformCheckup({this.checked = const {}, this.found = const []});

  /// How many of each there are: `companies`, `people`, `accounts`.
  final Map<String, int> checked;
  final List<PlatformCheck> found;
}

/// The control room on the server (`rag_backend/platform_api.py`): everything
/// that touches a sign-in account, or many records in one step.
///
/// It decides by itself who may ask. What it refuses it says in words, and those
/// are shown as they are.
class PlatformApi {
  PlatformApi({http.Client? client, Future<String?> Function()? idToken})
    : _client = client ?? http.Client(),
      _idToken = idToken ?? _signedIn;

  final http.Client _client;
  final Future<String?> Function() _idToken;

  static Future<String?> _signedIn() async =>
      FirebaseAuth.instance.currentUser?.getIdToken();

  /// Erasing goes on for 25 seconds, and the server may have to wake up first.
  static const Duration timeout = Duration(seconds: 75);

  static const _notReached = PlatformException(
    'The server did not answer. Check the internet and try again.',
    code: 'offline',
  );

  Future<Map<String, dynamic>> _ask(
    String path, {
    Map<String, Object?>? body,
    Map<String, String>? query,
  }) async {
    final token = await _idToken();
    if (token == null) {
      throw const PlatformException('Sign in again.', code: 'signed_out');
    }
    final url = Uri.parse(
      '${AiBackend.baseUrl}/api/platform/$path',
    ).replace(queryParameters: query);
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
    final http.Response reply;
    try {
      reply =
          await (body == null
                  ? _client.get(url, headers: headers)
                  : _client.post(url, headers: headers, body: jsonEncode(body)))
              .timeout(timeout);
    } catch (e) {
      debugPrint('Platform $path: ${e.runtimeType}');
      throw _notReached;
    }
    Object? said;
    try {
      said = jsonDecode(utf8.decode(reply.bodyBytes));
    } on FormatException {
      said = null;
    }
    if (reply.statusCode == 200 && said is Map<String, dynamic>) return said;
    final detail = said is Map ? said['detail'] : null;
    if (detail is Map && '${detail['message'] ?? ''}'.isNotEmpty) {
      throw PlatformException(
        '${detail['message']}',
        code: '${detail['error'] ?? ''}',
      );
    }
    debugPrint('Platform $path: ${reply.statusCode}');
    throw switch (reply.statusCode) {
      // A server from before the control room.
      404 => const PlatformException(
        'The server is older than this page and cannot do this yet.',
        code: 'old_server',
      ),
      // It answered, and said no without a reason.
      >= 400 && < 500 => const PlatformException(
        'The server did not take this. Something may be too long, or written '
        'in another way than it should be.',
        code: 'bad_request',
      ),
      _ => _notReached,
    };
  }

  // --- Who is there ---------------------------------------------------------

  static PlatformStanding _standing(Map<String, dynamic> said) =>
      PlatformStanding(
        admin: said['admin'] == true,
        level: '${said['level'] ?? ''}',
        claim:
            PlatformClaim.values
                .where((c) => c.name == said['claim'])
                .firstOrNull ??
            PlatformClaim.no,
      );

  Future<PlatformStanding> standing() async => _standing(await _ask('me'));

  Future<PlatformStanding> claim() async =>
      _standing(await _ask('claim', body: const {}));

  Future<AllAccounts> accounts() async {
    final said = await _ask('accounts');
    return AllAccounts(
      [
        if (said['accounts'] case final List<dynamic> rows)
          for (final row in rows) ?SignInAccount.fromRow(row),
      ],
      owners: {..._names(said['owners'])},
    );
  }

  static List<String> _names(Object? said) => [
    if (said is List)
      for (final one in said) '$one',
  ];

  // --- One person -----------------------------------------------------------

  Future<NewAccount> newPerson({
    required String name,
    required String email,
    String phone = '',
    String companyId = '',
    String roleId = RoleModel.staffRoleId,
  }) async => NewAccount._from(
    await _ask(
      'people/new',
      body: {
        'name': name,
        'email': email,
        'phone': phone,
        'company_id': companyId,
        'role_id': roleId,
      },
    ),
  );

  Future<void> editPerson(
    String uid, {
    String? name,
    String? phone,
    String? email,
  }) => _ask(
    'people/edit',
    body: {'uid': uid, 'name': ?name, 'phone': ?phone, 'email': ?email},
  );

  Future<void> block(String uid, {required bool blocked, String note = ''}) =>
      _ask(
        'people/block',
        body: {'uid': uid, 'blocked': blocked, 'note': note},
      );

  Future<void> signOut(String uid) =>
      _ask('people/sign-out', body: {'uid': uid});

  Future<NewPassword> newPassword(
    String uid, {
    PasswordWay how = PasswordWay.link,
  }) async {
    final said = await _ask(
      'people/password',
      body: {'uid': uid, 'how': how.name},
    );
    return NewPassword(
      link: '${said['link'] ?? ''}',
      password: '${said['password'] ?? ''}',
      digits: '${said['digits'] ?? ''}',
    );
  }

  Future<void> deletePerson(String uid) =>
      _ask('people/delete', body: {'uid': uid});

  Future<void> putIn(String uid, String companyId, String roleId) => _ask(
    'people/put-in',
    body: {'uid': uid, 'company_id': companyId, 'role_id': roleId},
  );

  Future<void> giveJob(String uid, String companyId, String roleId) => _ask(
    'people/job',
    body: {'uid': uid, 'company_id': companyId, 'role_id': roleId},
  );

  /// Whether the account went too, as it does with a key.
  Future<bool> takeOut(String uid, String companyId) async =>
      (await _ask(
        'people/take-out',
        body: {'uid': uid, 'company_id': companyId},
      ))['account_gone'] ==
      true;

  // --- One company ----------------------------------------------------------

  /// The ready roles as the server wants them. The app is the one that knows
  /// them (`RoleModel.defaultRoles`), and there is no second list.
  static List<Map<String, Object?>> get _roles => [
    for (final role in RoleModel.defaultRoles(''))
      {
        'id': role.id,
        'name': role.name,
        'description': role.description,
        'permissions': role.permissions,
        'isSystem': role.isSystem,
      },
  ];

  /// [id] is made by the form, once. When an answer gets lost and the same is sent
  /// again, the server finds the company that is there and opens no second one.
  Future<({String id, NewAccount owner})> newCompany({
    required String id,
    required String name,
    required String email,
    String owner = '',
    String phone = '',
    String planId = 'max',
    int trialDays = 0,
    String afterPlanId = '',
    String note = '',
    Map<String, Object?> settings = const {},
  }) async {
    final said = await _ask(
      'companies/new',
      body: {
        'id': id,
        'name': name,
        'email': email,
        'owner': owner,
        'phone': phone,
        'plan': {
          'planId': planId,
          'trialDays': trialDays,
          'afterPlanId': afterPlanId,
          'note': note,
        },
        'settings': settings,
        'roles': _roles,
      },
    );
    return (id: '${said['id'] ?? id}', owner: NewAccount._from(said));
  }

  Future<void> renameCompany(String companyId, String name) =>
      _ask('companies/rename', body: {'company_id': companyId, 'name': name});

  Future<void> makeOwner(String uid, String companyId) =>
      _ask('companies/owner', body: {'uid': uid, 'company_id': companyId});

  /// The new code, or empty when there is none any more ([off]).
  Future<String> companyCode(String companyId, {bool off = false}) async =>
      '${(await _ask('companies/code', body: {'company_id': companyId, 'off': off}))['code'] ?? ''}';

  /// What was put back, in a few words each. Empty when nothing was missing.
  Future<List<String>> repairCompany(String companyId) async {
    final said = await _ask(
      'companies/repair',
      body: {'company_id': companyId, 'roles': _roles},
    );
    return _names(said['repaired']);
  }

  /// Deletes a company for good. It takes as many steps as there are records;
  /// [onProgress] hears how many are gone after each.
  Future<void> eraseCompany(
    String companyId, {
    bool withAccounts = false,
    void Function(Map<String, int> gone)? onProgress,
  }) async {
    final all = <String, int>{};
    while (true) {
      final said = await _ask(
        'companies/erase',
        body: {'company_id': companyId, 'accounts': withAccounts},
      );
      if (said['gone'] case final Map<dynamic, dynamic> gone) {
        for (final MapEntry(:key, :value) in gone.entries) {
          if (value is num) {
            all.update(
              '$key',
              (n) => n + value.toInt(),
              ifAbsent: () => value.toInt(),
            );
          }
        }
      }
      onProgress?.call(all);
      if (said['done'] == true) return;
    }
  }

  /// Not for super admins: an owner who deletes their account takes their shop
  /// along, with everything in it. Right after they gave their password.
  Future<void> leave(String companyId) async {
    Map<String, dynamic> said;
    do {
      said = await _ask('leave', body: {'company_id': companyId});
    } while (said['done'] != true);
  }

  // --- The platform ---------------------------------------------------------

  Future<void> addAdmin(String email, {required bool full}) =>
      _ask('admins/add', body: {'email': email, 'level': _level(full)});

  /// For somebody who is one already. By their id, which is always theirs.
  Future<void> setLevel(String uid, {required bool full}) =>
      _ask('admins/level', body: {'uid': uid, 'level': _level(full)});

  static String _level(bool full) => full ? 'full' : 'look';

  Future<void> removeAdmin(String uid) =>
      _ask('admins/remove', body: {'uid': uid});

  Future<PlatformCheckup> checkup() async {
    final said = await _ask('checks');
    return PlatformCheckup(
      checked: {
        if (said['checked'] case final Map<dynamic, dynamic> checked)
          for (final MapEntry(:key, :value) in checked.entries)
            if (value is num) '$key': value.toInt(),
      },
      found: [
        if (said['found'] case final List<dynamic> found)
          for (final one in found)
            if (one is Map)
              PlatformCheck(
                id: '${one['id']}',
                count: one['count'] is num ? (one['count'] as num).toInt() : 0,
                items: [
                  if (one['items'] case final List<dynamic> items)
                    for (final item in items)
                      if (item is Map)
                        PlatformCheckItem(
                          id: '${item['id']}',
                          name: '${item['name'] ?? ''}',
                          detail: '${item['detail'] ?? ''}',
                        ),
                ],
              ),
      ],
    );
  }

  /// Repairs [what] for [ids]. The server stops after a while and says what is
  /// left, so this goes on until nothing is; [onProgress] hears how far it is.
  Future<RepairSum> repair(
    String what,
    List<String> ids, {
    void Function(RepairSum sum)? onProgress,
  }) async {
    RepairSum sum = (done: 0, records: 0, left: ids);
    while (true) {
      final said = await _ask(
        'checks/repair',
        body: {'what': what, 'ids': sum.left},
      );
      int count(String key) =>
          said[key] is num ? (said[key] as num).toInt() : 0;
      final done = count('done'), records = count('records');
      sum = (
        done: sum.done + done,
        records: sum.records + records,
        left: _names(said['left']),
      );
      onProgress?.call(sum);
      // A round that brought nothing would bring nothing the next time either.
      if (sum.left.isEmpty || done == 0 && records == 0) return sum;
    }
  }

  /// [month] is `202612`, or empty for this one.
  Future<AiMonth> aiMonth([String month = '']) async {
    final said = await _ask(
      'ai',
      query: month.isEmpty ? null : {'month': month},
    );
    double sum(Object? value) => value is num ? value.toDouble() : 0;
    List<AiSpender> spenders(Object? rows) => [
      if (rows is List)
        for (final row in rows)
          if (row is Map)
            AiSpender(
              id: '${row['id']}',
              rupees: sum(row['rupees']),
              calls: sum(row['calls']).toInt(),
            ),
    ];
    final usual = said['usual'] is Map ? said['usual'] as Map : const {};
    final voice = said['voice'] is Map ? said['voice'] as Map : const {};
    return AiMonth(
      month: '${said['month'] ?? month}',
      total: sum(said['total']),
      calls: sum(said['calls']).toInt(),
      devices: sum(said['devices']).toInt(),
      companies: spenders(said['companies']),
      people: spenders(said['people']),
      usualDevice: sum(usual['deviceRupees']),
      usualPerson: sum(usual['personRupees']),
      voiceChars: sum(voice['chars']).toInt(),
      voiceLimit: sum(voice['limit']).toInt(),
    );
  }

  void dispose() => _client.close();
}
