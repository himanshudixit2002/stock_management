import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/company_model.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/feedback_model.dart';
import 'package:stock_management/models/platform_person_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/plan_catalog_provider.dart';
import 'package:stock_management/providers/platform_news_provider.dart';
import 'package:stock_management/providers/super_admin_provider.dart';
import 'package:stock_management/providers/theme_provider.dart';
import 'package:stock_management/screens/super_admin/super_admin_shell.dart';
import 'package:stock_management/services/plan_catalog_service.dart';
import 'package:stock_management/services/platform_api.dart';
import 'package:stock_management/services/platform_news_service.dart';
import 'package:stock_management/services/super_admin_service.dart';
import 'package:stock_management/utils/desk.dart';

/// The longest name a company has in these tests. Real ones are typed by people.
const longCompanyName =
    'Shri Venkateshwara Provision Stores, General Merchants and Wholesale '
    'Suppliers of Household Goods';

/// Who looks at the console in these tests.
const root = 'root';

/// The server, which only writes down what it is asked.
class PretendApi extends PlatformApi {
  PretendApi() : super(idToken: () async => 'token');

  final List<String> asked = [];

  /// What every call is answered with, when it is not to work.
  PlatformException? refuse;

  List<SignInAccount> people = const [];

  /// Whom the platform belongs to.
  Set<String> owners = const {};

  /// What the next answers wait for, and the one about the accounts.
  Future<void>? slow, slowAccounts;

  /// How somebody gets in for whom an account was made.
  AccountWas was = AccountWas.fresh;
  String link = 'https://link.test/first';

  /// The ids that new companies were sent with, and what the server does then.
  final List<String> ids = [];
  Future<void> Function(String id, String name)? opens;

  /// What the server does when somebody claims the platform.
  Future<void> Function()? claims;

  /// How far a repair comes, round by round.
  List<RepairSum>? rounds;
  PlatformCheckup found = const PlatformCheckup();
  AiMonth month = const AiMonth(month: '202612');
  PlatformStanding now = const PlatformStanding();

  Future<T> _say<T>(String what, T answer) async {
    asked.add(what);
    await slow;
    if (refuse case final no?) throw no;
    return answer;
  }

  @override
  Future<PlatformStanding> standing() async => now;

  @override
  Future<PlatformStanding> claim() async {
    await claims?.call();
    return _say('claim', const PlatformStanding(admin: true, level: 'full'));
  }

  @override
  Future<AllAccounts> accounts() async {
    await slowAccounts;
    if (refuse case final no?) throw no;
    return AllAccounts(people, owners: owners);
  }

  @override
  Future<NewAccount> newPerson({
    required String name,
    required String email,
    String phone = '',
    String companyId = '',
    String roleId = 'staff',
  }) => _say(
    'new person $name $email $phone $companyId $roleId',
    NewAccount(uid: 'new-person', link: link, was: was),
  );

  @override
  Future<void> editPerson(
    String uid, {
    String? name,
    String? phone,
    String? email,
  }) => _say('edit $uid name=$name phone=$phone email=$email', null);

  @override
  Future<void> block(String uid, {required bool blocked, String note = ''}) =>
      _say('block $uid $blocked $note'.trim(), null);

  @override
  Future<void> signOut(String uid) => _say('sign out $uid', null);

  @override
  Future<NewPassword> newPassword(
    String uid, {
    PasswordWay how = PasswordWay.link,
  }) => _say(
    'password $uid ${how.name}',
    how == PasswordWay.link
        ? const NewPassword(link: 'https://link.test/again')
        : const NewPassword(password: 'mango-river-42'),
  );

  @override
  Future<void> deletePerson(String uid) => _say('delete $uid', null);

  @override
  Future<void> putIn(String uid, String companyId, String roleId) =>
      _say('put $uid into $companyId as $roleId', null);

  @override
  Future<void> giveJob(String uid, String companyId, String roleId) =>
      _say('job $uid in $companyId: $roleId', null);

  @override
  Future<bool> takeOut(String uid, String companyId) =>
      _say('take $uid out of $companyId', false);

  @override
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
    ids.add(id);
    await _say(
      'new company $name for $email, $planId, $trialDays days, then '
      '${afterPlanId.isEmpty ? 'the same' : afterPlanId}',
      null,
    );
    await opens?.call(id, name);
    return (id: id, owner: NewAccount(uid: 'u1', link: link, was: was));
  }

  @override
  Future<void> renameCompany(String companyId, String name) =>
      _say('rename $companyId to $name', null);

  @override
  Future<void> makeOwner(String uid, String companyId) =>
      _say('owner of $companyId: $uid', null);

  @override
  Future<String> companyCode(String companyId, {bool off = false}) =>
      _say('code of $companyId${off ? ' off' : ''}', off ? '' : 'NEW234');

  @override
  Future<List<String>> repairCompany(String companyId) =>
      _say('repair $companyId', const ['2 jobs']);

  @override
  Future<void> eraseCompany(
    String companyId, {
    bool withAccounts = false,
    void Function(Map<String, int> gone)? onProgress,
  }) {
    onProgress?.call(const {'products': 12});
    return _say('erase $companyId accounts=$withAccounts', null);
  }

  @override
  Future<void> addAdmin(String email, {required bool full}) =>
      _say('admin $email full=$full', null);

  @override
  Future<void> setLevel(String uid, {required bool full}) =>
      _say('level $uid full=$full', null);

  @override
  Future<void> removeAdmin(String uid) => _say('no admin $uid', null);

  @override
  Future<PlatformCheckup> checkup() async {
    if (refuse case final no?) throw no;
    return found;
  }

  @override
  Future<RepairSum> repair(
    String what,
    List<String> ids, {
    void Function(RepairSum sum)? onProgress,
  }) async {
    await _say('repair $what: ${ids.join(' ')}', null);
    RepairSum sum = (done: ids.length, records: 0, left: const []);
    for (final round in rounds ?? [sum]) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      onProgress?.call(sum = round);
    }
    return sum;
  }

  @override
  Future<AiMonth> aiMonth([String month = '']) async {
    if (refuse case final no?) throw no;
    return this.month;
  }
}

/// Only what the console asks of whoever is signed in.
class PretendAuth extends ChangeNotifier implements AuthProvider {
  String? inside;
  bool? works;
  bool signedOut = false;

  @override
  UserModel? get currentUser => UserModel(
    uid: root,
    email: 'root@platform.test',
    name: 'Meera Root',
    role: 'admin',
    companyId: '',
    createdAt: DateTime(2026),
  );

  @override
  void beginInspection({
    required String companyId,
    required String companyName,
    bool work = false,
    Future<void> Function(String name)? rename,
  }) {
    inside = companyId;
    works = work;
  }

  @override
  void endInspection() => inside = null;

  @override
  Future<void> logout() async => signedOut = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A database in memory that can stop to answer, as a phone without internet.
class PretendStore extends FakeFirebaseFirestore {
  bool silent = false;

  @override
  WriteBatch batch() => silent ? _NoAnswerYet() : super.batch();
}

class _NoAnswerYet implements WriteBatch {
  @override
  Future<void> commit() => Completer<void>().future;

  @override
  void delete(DocumentReference document) {}

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {}

  @override
  void update<T>(DocumentReference<T> document, T data) {}
}

/// What the console reads itself, with lists that can fail.
class PretendService extends SuperAdminService {
  PretendService(FirebaseFirestore db) : super(firestore: db);

  Object? noCompanies;
  Object? noLetters;

  @override
  Stream<List<ShopFeedback>> watchFeedback({int limit = 300}) =>
      switch (noLetters) {
        null => super.watchFeedback(limit: limit),
        final why => Stream.error(why),
      };

  @override
  Stream<List<CompanyModel>> watchCompanies() => switch (noCompanies) {
    null => super.watchCompanies(),
    final why => Stream.error(why),
  };
}

/// A platform in memory: the database, the server, and whoever looks at it.
class Platform {
  Platform({this.level = 'full'});

  final String level;
  final db = PretendStore();
  final auth = PretendAuth();
  late final api = PretendApi()
    ..opens = _opens
    ..claims = () => db.doc('superAdmins/$root').update({'level': 'full'});

  Future<void> _opens(String id, String name) => db.doc('companies/$id').set({
    'companyName': name,
    'adminUid': 'u1',
    'createdAt': Timestamp.fromDate(today),
  });
  late final service = PretendService(db);
  late final admin = SuperAdminProvider(
    service: service,
    api: api,
    passEmail: () async => 'root@platform.test',
  );

  DateTime get today => DateTime.now();

  /// The lines of the log, by what was done.
  Future<List<String>> logged() async => [
    for (final doc in (await db.collection('platformAuditLogs').get()).docs)
      '${doc.data()['action']}',
  ];

  /// What is stored under [path], or nothing.
  Future<Map<String, dynamic>> doc(String path) async =>
      (await db.doc(path).get()).data() ?? const {};

  Future<Map<String, dynamic>> company(String id) => doc('companies/$id');

  /// Everything is not free any more: the plan of each company counts.
  Future<void> plansCount() =>
      db.doc('publicConfig/platform').set({'freeForAll': false});

  /// Five companies, each with something else about it, and their people.
  Future<void> fill() async {
    Timestamp ago(int days) =>
        Timestamp.fromDate(today.subtract(Duration(days: days)));

    Future<void> shop(
      String id,
      String name,
      String owner,
      int days, {
      Map<String, Object?> more = const {},
      int products = 0,
      int bills = 0,
    }) async {
      final ref = db.collection('companies').doc(id);
      await ref.set({
        'companyName': name,
        'adminUid': owner,
        'permanentJoinCode': 'CODE$id'.toUpperCase(),
        'createdAt': ago(days),
        'settings': {
          'billing': {'businessName': name, 'billingEnabled': true},
        },
        ...more,
      });
      for (var i = 0; i < products; i++) {
        await ref.collection('products').add({
          'name': 'Soap $i',
          'updatedAt': ago(i),
        });
      }
      for (var i = 0; i < bills; i++) {
        await ref.collection('invoices').add({
          'invoiceNumber': 'INV-$i',
          'customerName': 'Customer $i',
          'grandTotal': 100 + i,
          'status': 'paid',
          'createdAt': ago(i),
        });
      }
    }

    await shop(
      'c1',
      'Gupta General Store',
      'u1',
      3,
      products: 4,
      bills: 3,
      more: {'invitation': 'KX7M2QPA'},
    );
    await shop(
      'c2',
      longCompanyName,
      'u2',
      40,
      products: 5,
      bills: 1,
      more: {
        'plan': {
          'planId': 'starter',
          'status': 'active',
          'limitOverrides': {'products': 5},
        },
      },
    );
    await shop(
      'c3',
      'Rangoli Textiles',
      'gone',
      60,
      products: 1,
      more: {
        'plan': {
          'planId': 'pro',
          'status': 'active',
          'trialEndsAt': ago(5),
          'afterPlanId': 'starter',
        },
      },
    );
    await shop(
      'c4',
      'Sai Medical & General',
      'u4',
      70,
      more: {
        'status': 'suspended',
        'statusNote': 'The plan is not paid',
        'statusChangedAt': ago(1),
      },
    );
    await shop('c5', 'Old Shop', 'u5', 200, more: {'status': 'deleted'});

    Future<void> invitation(
      String code,
      String name,
      int days, {
      int places = 1,
      int used = 0,
      int? left,
      bool stopped = false,
    }) => db.doc('invitations/$code').set({
      'name': name,
      'places': places,
      'used': used,
      'until': left == null
          ? null
          : Timestamp.fromDate(today.add(Duration(days: left))),
      'stopped': stopped,
      'createdAt': ago(days),
    });

    await invitation('KX7M2QPA', 'Asha from the market', 4, used: 1, left: 26);
    await invitation('GR9UPABC', '', 3, places: 50, used: 12);
    await invitation('PEN2AAAA', longCompanyName, 2, left: 5);
    await invitation('LATE2222', 'Old friend', 90, left: -60);
    await invitation('BACK3333', 'Wrong number', 1, left: 9, stopped: true);

    Future<void> person(
      String uid,
      String name,
      String email, {
      List<(String id, String name, String role)> shops = const [],
      Map<String, Object?> more = const {},
    }) async {
      await db.collection('users').doc(uid).set({
        'uid': uid,
        'name': name,
        'email': email,
        'createdAt': ago(10),
        'companyId': shops.isEmpty ? '' : shops.first.$1,
        'companyName': shops.isEmpty ? '' : shops.first.$2,
        'role': shops.isEmpty ? 'staff' : UserRoles.fieldOf(shops.first.$3),
        'roleId': shops.isEmpty ? '' : shops.first.$3,
        'companyMemberships': [
          for (final (id, name, role) in shops)
            {
              'companyId': id,
              'companyName': name,
              'role': UserRoles.fieldOf(role),
              'roleId': role,
            },
        ],
        ...more,
      });
      for (final (id, _, role) in shops) {
        await db
            .collection('companies')
            .doc(id)
            .collection('members')
            .doc(uid)
            .set({
              'uid': uid,
              'name': name,
              'email': email,
              'role': UserRoles.fieldOf(role),
              'roleId': role,
            });
      }
    }

    await person(
      'u1',
      'Asha Gupta',
      'asha@gupta-store.test',
      shops: [('c1', 'Gupta General Store', 'owner')],
      more: {
        'phone': '+91 98765 43210',
        'app': {'version': '1.0.47', 'build': 52, 'on': 'android'},
      },
    );
    await person(
      'u2',
      'Somebody With A Rather Long Display Name Indeed',
      'somebody.with.a.long.address@example-company.test',
      shops: [
        ('c2', longCompanyName, 'owner'),
        ('c1', 'Gupta General Store', 'staff'),
      ],
    );
    await person('u3', '', 'nobody.in.any.company@example.test');
    await person(
      'u4',
      'Ravi Menon',
      'ravi@sai.test',
      shops: [('c4', 'Sai Medical & General', 'owner')],
      more: {'blocked': true, 'blockedNote': 'Asked us to'},
    );
    await person(
      'u5',
      'Old Owner',
      'old@shop.test',
      shops: [('c5', 'Old Shop', 'owner')],
    );
    await person(
      'k1',
      'Raju',
      'kx7m2qpa@key.smartshelfkart.com',
      shops: [('c1', 'Gupta General Store', 'staff')],
    );
    await person(root, 'Meera Root', 'root@platform.test');

    final now = today;
    api.people = [
      for (final (uid, email, hours) in [
        ('u1', 'asha@gupta-store.test', 2),
        ('u2', 'somebody.with.a.long.address@example-company.test', 90),
        ('u3', 'nobody.in.any.company@example.test', 900),
        ('u4', 'ravi@sai.test', 30),
        ('u5', 'old@shop.test', 3000),
        ('k1', 'kx7m2qpa@key.smartshelfkart.com', 1),
        (root, 'root@platform.test', 0),
        // Nobody wrote a record for this one.
        ('lost', 'lost@nowhere.test', 5000),
      ])
        SignInAccount(
          uid: uid,
          email: email,
          verified: uid == 'u1',
          blocked: uid == 'u4',
          madeAt: now.subtract(const Duration(days: 300)),
          seenAt: now.subtract(Duration(hours: hours)),
        ),
    ];

    final c1 = db.collection('companies').doc('c1');
    for (final (id, name) in [
      ('owner', 'Owner'),
      ('admin', 'Admin'),
      ('manager', 'Manager'),
      ('staff', 'Staff'),
      ('cashier', 'Counter boy'),
    ]) {
      await c1.collection('roles').doc(id).set({'name': name});
    }
    await c1.collection('auditLogs').add({
      'action': 'price_changed',
      'entityType': 'Product',
      'entityName': 'Soap 1',
      'userName': 'Raju',
      'timestamp': ago(0),
    });
    await c1.collection('feedback').doc('f1').set({
      'message': 'The printer cuts the last line of every bill.',
      'category': 'Bug',
      'userId': 'u1',
      'userName': 'Asha Gupta',
      'userEmail': 'asha@gupta-store.test',
      'createdAt': ago(1),
    });
    await c1.collection('feedback').doc('f2').set({
      'message': 'Thank you for the khata!',
      'category': 'General',
      'userId': 'u1',
      'userName': 'Asha Gupta',
      'createdAt': ago(9),
      'state': 'done',
      'reply': 'Thank you for writing.',
      'repliedAt': ago(8),
      'repliedByName': 'Meera Root',
    });
    await db.collection('announcements').doc('m1').set({
      'title': 'A new page for buying',
      'text': 'It writes the list for your supplier.',
      'tone': 'good',
      'everyone': true,
      'planIds': <String>[],
      'companyId': '',
      'live': true,
      'createdAt': ago(2),
      'createdBy': root,
    });
    await db.collection('superAdmins').doc('helper').set({
      'email': 'helper@platform.test',
      'name': 'Helping Hand',
      'level': 'look',
    });
    await db.collection('platformNotes').doc('c1').set({
      'text': 'Pays by bank on the 5th.',
    });
    await db.collection('platformAuditLogs').add({
      'actorUid': root,
      'actorEmail': 'root@platform.test',
      'action': 'plan.set',
      'targetType': 'company',
      'targetId': 'c2',
      'targetName': longCompanyName,
      'companyId': 'c2',
      'before': {
        'plan': {'planId': 'max', 'status': 'active'},
      },
      'after': {
        'plan': {'planId': 'starter', 'status': 'active'},
      },
      'timestamp': ago(0),
    });
    await db.collection('platformAuditLogs').add({
      'actorUid': root,
      'actorEmail': 'root@platform.test',
      'action': 'person.delete',
      'targetType': 'person',
      'targetId': 'x',
      'targetName': 'Somebody Gone',
      'state': 'failed',
      'timestamp': ago(2),
    });
    await db
        .collection('plans')
        .doc('starter')
        .set(PlanCatalog.starter.toMap());
    await db.collection('plans').doc('max').set({
      ...PlanCatalog.maxTier.toMap(),
      'sortOrder': 3,
    });
    await db.collection('plans').doc('pro').set({
      ...PlanCatalog.pro.toMap(),
      'sortOrder': 2,
    });

    api
      ..found = const PlatformCheckup(
        checked: {
          'companies': 5,
          'people': 7,
          'accounts': 8,
          'codes': 5,
          'keys': 1,
        },
        found: [
          PlatformCheck(
            id: 'account_without_record',
            count: 1,
            items: [PlatformCheckItem(id: 'lost', name: 'lost@nowhere.test')],
          ),
          PlatformCheck(
            id: 'company_without_owner',
            count: 1,
            items: [PlatformCheckItem(id: 'c3', name: 'Rangoli Textiles')],
          ),
          PlatformCheck(id: 'same_code'),
          PlatformCheck(id: 'leftovers'),
        ],
      )
      ..month = const AiMonth(
        month: '202612',
        total: 184.5,
        calls: 420,
        devices: 6,
        companies: [
          AiSpender(id: 'c1', rupees: 150, calls: 400),
          AiSpender(id: 'c2', rupees: 34.5, calls: 20),
          AiSpender(id: 'nobody', rupees: 1),
        ],
        people: [AiSpender(id: 'u1', rupees: 150, calls: 400)],
        usualDevice: 100,
        usualPerson: 300,
        voiceChars: 12000,
        voiceLimit: 1000000,
      );
  }

  Future<void> open() async {
    await db.collection('superAdmins').doc(root).set({
      'email': 'root@platform.test',
      'name': 'Meera Root',
      'level': level,
    });
    await admin.resolveSuperAdmin(root, actorName: 'Meera Root');
  }

  Widget app({
    bool night = false,
    double letters = 1,
    Widget home = const SuperAdminShell(),
  }) => MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ChangeNotifierProvider<SuperAdminProvider>.value(value: admin),
      ChangeNotifierProvider(
        create: (_) =>
            PlanCatalogProvider(service: PlanCatalogService(firestore: db))
              ..start(),
      ),
      ChangeNotifierProvider(
        create: (_) => PlatformNewsProvider(
          service: PlatformNewsService(firestore: db),
          build: () async => 0,
        )..start(),
      ),
      ChangeNotifierProvider(create: (_) => ThemeProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: night ? AppTheme.darkTheme : AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(letters)),
        // The app says here that its own menu is not beside the page.
        child: DeskScope(menu: false, child: child!),
      ),
      home: home,
    ),
  );
}

/// The role field of a record goes by the id of the job.
abstract final class UserRoles {
  static String fieldOf(String roleId) => switch (roleId) {
    'owner' || 'admin' => 'admin',
    'manager' || 'viewer' => roleId,
    _ => 'staff',
  };
}

/// Gives the screen a size, until the test is over.
void screenOf(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Lets the database answer and the pages come in.
Future<void> settle(WidgetTester tester, [int times = 6]) async {
  for (var i = 0; i < times; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

SuperAdminShellState shell(WidgetTester tester) =>
    tester.state<SuperAdminShellState>(find.byType(SuperAdminShell));

Future<void> tap(WidgetTester tester, Finder what) async {
  // The page still moves to a field that was typed in just before.
  await settle(tester, 2);
  // In the middle: at the edge of a form its buttons would lie over it.
  await Scrollable.ensureVisible(tester.element(what), alignment: .5);
  await tester.pump();
  await tester.tap(what);
  await settle(tester, 4);
}

/// The button of the form that is open.
Finder yes(String label) => find.widgetWithText(FilledButton, label);

/// The button of the question that is open.
Finder sure(String label) => find.widgetWithText(ElevatedButton, label);

Finder field(String label) => find.widgetWithText(TextField, label);

/// The button of the browser, or of the phone.
Future<void> goBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settle(tester);
}

/// The console on a filled platform, on a screen of [size].
Future<Platform> openConsole(
  WidgetTester tester, {
  Size size = const Size(1440, 900),
  bool night = false,
  double letters = 1,
  String level = 'full',
  bool filled = true,
  Widget Function(Widget app)? wrap,

  /// What is different this time, before anybody looks.
  Future<void> Function(Platform platform)? before,
}) async {
  SharedPreferences.setMockInitialValues({});
  addTearDown(PlanCatalog.resetToSeed);
  addTearDown(() => PlanCatalog.freeForAll = true);
  screenOf(tester, size);
  final platform = Platform(level: level);
  await tester.runAsync(() async {
    if (filled) await platform.fill();
    await before?.call(platform);
    await platform.open();
  });
  final app = platform.app(night: night, letters: letters);
  await tester.pumpWidget(wrap == null ? app : wrap(app));
  await settle(tester);
  return platform;
}
