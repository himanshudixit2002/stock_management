import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart' show XFile;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/bom_model.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/job_work_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/serial_model.dart';
import 'package:stock_management/models/service_job_model.dart';
import 'package:stock_management/models/unit_conversion_rule.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/providers/audit_log_provider.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/bom_provider.dart';
import 'package:stock_management/providers/brought_lists_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/providers/job_work_provider.dart';
import 'package:stock_management/providers/plan_catalog_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/serial_provider.dart';
import 'package:stock_management/providers/service_job_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/providers/transfer_order_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/services/lists/list_saver.dart';
import 'package:stock_management/services/lists/people_saver.dart';
import 'package:stock_management/services/lists/rate_saver.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/metric_card.dart';
import 'package:stock_management/widgets/record_card.dart';

import '../../helpers/exact_firestore.dart';
import '../../helpers/firebase_test_setup.dart';
import '../products/product_test_app.dart';

/// Sixty letters, as some products are really called.
const longName =
    'Roasted Masala Peanuts With Curry Leaves Family Pack 200 gram';

final _made = DateTime(2026, 11, 2);

DateTime daysAgo(int days) => DateTime.now().subtract(Duration(days: days));

/// The shop's cloth, buttons and shirts, and one thing with a very long name.
List<ProductModel> makeGoods() => [
  shopProduct('cloth', 'Cotton Cloth', at: {'Main': 40}, cost: 90),
  shopProduct('button', 'Shirt Button', at: {'Main': 500}, cost: 2),
  shopProduct('shirt', 'Blue Shirt', at: {'Main': 12}, cost: 300),
  shopProduct('long', longName, at: {'Main': 7}),
];

BomModel recipe(
  String id, {
  String name = 'Blue Shirt',
  String makes = 'shirt',
  String makesName = 'Blue Shirt',
  int each = 1,
  int made = 0,
  BomStatus status = BomStatus.active,
  List<BomComponent> parts = const [
    BomComponent(
      productId: 'cloth',
      productName: 'Cotton Cloth',
      quantity: 2,
      unit: 'metre',
    ),
  ],
}) => BomModel(
  id: id,
  name: name,
  outputProductId: makes,
  outputProductName: makesName,
  outputQuantity: each,
  totalBuilt: made,
  status: status,
  components: parts,
  createdAt: _made,
  updatedAt: _made,
);

/// One product on two lines, as recipes from before the check may have it.
const twins = [
  BomComponent(
    productId: 'cloth',
    productName: 'Cotton Cloth',
    quantity: 2,
    unit: 'metre',
  ),
  BomComponent(
    productId: 'cloth',
    productName: 'Cotton Cloth',
    quantity: 7,
    unit: 'metre',
  ),
];

JobWorkOrderModel job(
  String id, {
  String number = 'JW-0003',
  String product = 'Blue Shirt',
  String vendor = 'Mangal Tailors',
  JobWorkStatus status = JobWorkStatus.issued,
  int toMake = 50,
  int back = 0,
  int sent = 100,
  int used = 0,
  int? sentDaysAgo = 11,
  DateTime? due,
  double charge = 10,
  String unit = 'metre',
}) => JobWorkOrderModel(
  id: id,
  referenceNumber: number,
  vendorId: 'v1',
  vendorName: vendor,
  outputProductId: 'shirt',
  outputProductName: product,
  outputQuantity: toMake,
  receivedQuantity: back,
  jobChargePerUnit: charge,
  issueLocation: 'Main',
  receiveLocation: 'Main',
  status: status,
  expectedAt: due,
  issuedAt: sentDaysAgo == null ? null : daysAgo(sentDaysAgo),
  components: [
    JobWorkComponent(
      productId: 'cloth',
      productName: 'Cotton Cloth',
      unit: unit,
      quantityPerOutput: 2,
      issuedQuantity: sent,
      consumedQuantity: used,
    ),
  ],
  createdAt: _made,
  updatedAt: _made,
);

ServiceJobModel repair(
  String id, {
  String number = 'SJ-0001',
  String customer = 'Nakoda Stores',
  String product = 'Mixer Grinder 500W',
  String serial = 'MG5-26-0101',
  ServiceJobStatus status = ServiceJobStatus.received,
  List<ServicePart> parts = const [],
  List<ServiceCharge> charges = const [],
  DateTime? promised,
  DateTime? warranty,
}) => ServiceJobModel(
  id: id,
  jobNumber: number,
  customerName: customer,
  customerPhone: customer.isEmpty ? '' : '9811100005',
  productName: product,
  serialNumber: serial,
  status: status,
  faultDescription: 'Light comes on, but it does not turn.',
  parts: parts,
  charges: charges,
  promisedAt: promised,
  warrantyUntil: warranty,
  receivedAt: daysAgo(4),
  createdAt: _made,
  updatedAt: _made,
);

class _Auth extends AuthProvider {
  _Auth(this.user);
  final UserModel user;
  @override
  UserModel? get currentUser => user;
}

class MakeBoms extends BomProvider {
  MakeBoms(this.list);

  List<BomModel> list;
  String? failWith;
  final saved = <BomModel>[];
  final made = <String>[];

  @override
  List<BomModel> get boms => list;
  @override
  String? get errorMessage => failWith;
  @override
  void initialize({required String companyId}) {}
  @override
  void clearError() {
    failWith = null;
    notifyListeners();
  }

  @override
  Future<String?> addBom(BomModel bom) async {
    saved.add(bom);
    return 'new';
  }

  @override
  Future<bool> updateBom(BomModel bom) async {
    saved.add(bom);
    return true;
  }

  @override
  Future<int?> runAssembly({
    required BomModel bom,
    required int runs,
    required String location,
    required String userId,
    required String userName,
    bool reverse = false,
  }) async {
    made.add('${reverse ? 'apart' : 'make'} ${bom.id} $runs $location');
    return bom.outputFor(runs);
  }
}

class MakeJobs extends JobWorkProvider {
  MakeJobs(this.list);

  List<JobWorkOrderModel> list;
  String? failWith;
  int loads = 0;
  final saved = <JobWorkOrderModel>[];
  final calls = <String>[];

  @override
  List<JobWorkOrderModel> get orders => list;
  @override
  List<JobWorkOrderModel> get atVendor => [
    for (final o in list)
      if (o.isOut) o,
  ];
  @override
  List<JobWorkOrderModel> get overdue => [
    for (final o in list)
      if (o.isOverdue) o,
  ];
  @override
  JobWorkOrderModel? byId(String id) =>
      list.where((o) => o.id == id).firstOrNull;
  @override
  String? get errorMessage => failWith;
  @override
  void initialize({required String companyId}) => loads++;
  @override
  void clearError() {
    failWith = null;
    notifyListeners();
  }

  @override
  Future<String?> addOrder(JobWorkOrderModel order) async {
    saved.add(order);
    return 'new';
  }

  @override
  Future<double?> receive({
    required JobWorkOrderModel order,
    required int units,
    required String userId,
    required String userName,
    bool closeShort = false,
  }) async {
    calls.add('back ${order.id} $units${closeShort ? ' and close' : ''}');
    return 190;
  }
}

class MakeRepairs extends ServiceJobProvider {
  MakeRepairs(this.list);

  List<ServiceJobModel> list;
  String? failWith;
  final saved = <ServiceJobModel>[];
  final calls = <String>[];

  @override
  List<ServiceJobModel> get jobs => list;
  @override
  List<ServiceJobModel> get open => [
    for (final j in list)
      if (j.isOpen) j,
  ];
  @override
  List<ServiceJobModel> get overdue => [
    for (final j in list)
      if (j.isOverdue) j,
  ];
  @override
  ServiceJobModel? byId(String id) => list.where((j) => j.id == id).firstOrNull;
  @override
  String? get errorMessage => failWith;
  @override
  void initialize({required String companyId}) {}
  @override
  void clearError() {
    failWith = null;
    notifyListeners();
  }

  @override
  Future<String?> addJob(ServiceJobModel job) async {
    saved.add(job);
    return 'new';
  }

  @override
  Future<int?> issueParts({
    required ServiceJobModel job,
    required String location,
    required String userId,
    required String userName,
  }) async {
    calls.add('take ${job.id} from $location');
    return job.partUnits;
  }

  @override
  Future<bool> setStatus({
    required ServiceJobModel job,
    required ServiceJobStatus status,
    required String userId,
    required String userName,
    String resolution = '',
  }) async {
    calls.add('${job.id} is ${status.name}');
    return true;
  }
}

class MakeSettings extends SettingsProvider {
  @override
  final sizes = <String>['250g', '500g'];
  List<UnitConversionRule> rules = [];

  /// What is switched off in the shop.
  Set<String> off = {};

  @override
  Set<String> get hiddenFeatures => off;

  @override
  String get companyId => 'c1';
  @override
  bool get isInitialized => true;
  @override
  List<String> get locations => const ['Main', 'Godown Near The Station'];
  @override
  List<String> get companies => const ['Acme', 'Tata'];
  @override
  List<String> get units => const ['pcs', 'box', 'carton'];
  @override
  List<UnitConversionRule> get unitConversions => rules;
  @override
  Future<void> reloadUnitSettings() async {}
  @override
  String? errorMessage;
  @override
  Future<bool> addSize(String name) async {
    if (sizes.contains(name)) {
      errorMessage = 'You have "$name" already.';
      return false;
    }
    sizes.add(name);
    return true;
  }

  @override
  Future<bool> removeSize(String name) async => sizes.remove(name);
}

class _Vendors extends VendorProvider {
  @override
  List<VendorModel> get vendors => [
    VendorModel(
      id: 'v1',
      name: 'Mangal Tailors',
      phone: '9811100001',
      createdAt: _made,
      updatedAt: _made,
    ),
  ];
  @override
  List<VendorModel> get activeVendors => vendors;
}

class _Customers extends CustomerProvider {
  @override
  List<CustomerModel> get customers => [
    CustomerModel(
      id: 'c1',
      name: 'Nakoda Stores',
      phone: '9811100005',
      createdAt: _made,
      updatedAt: _made,
    ),
  ];
}

class _Serials extends SerialProvider {
  @override
  List<SerialModel> get serials => const [];
  @override
  void initialize({required String companyId}) {}
}

class _Categories extends CategoryProvider {
  @override
  List<CategoryModel> get categories => [
    CategoryModel(id: 'bev', name: 'Beverages', createdAt: _made),
  ];
}

final class _File extends PlatformFile {
  _File(this.name, this.bytes);

  @override
  final String name;
  final Uint8List bytes;
  @override
  Uri get uri => Uri.parse('content://documents/1');
  @override
  XFile get xFile => XFile.fromData(bytes, name: name);
  @override
  int? lengthSync() => bytes.length;
  @override
  Future<int?> length() async => bytes.length;
  @override
  Future<Uint8List> readAsBytes() async => bytes;
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}

class _Picker extends FilePickerPlatform {
  _Picker(this.file);
  final PlatformFile file;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => file;
}

/// The next file that is asked for is this one.
void willPick(String name, List<int> bytes) {
  final before = FilePickerPlatform.instance;
  FilePickerPlatform.instance = _Picker(_File(name, Uint8List.fromList(bytes)));
  addTearDown(() => FilePickerPlatform.instance = before);
}

/// The pages where things are made, sent out, repaired and brought in from
/// Excel, on a pretend shop.
class MakeTestApp {
  MakeTestApp({
    List<ProductModel>? goods,
    List<BomModel> recipes = const [],
    List<JobWorkOrderModel> jobs = const [],
    List<ServiceJobModel> repairs = const [],
    UserModel? user,
  }) : products = TestProducts(goods ?? makeGoods()),
       boms = MakeBoms(recipes),
       jobs = MakeJobs(jobs),
       repairs = MakeRepairs(repairs),
       user = user ?? testOwner();

  final TestProducts products;
  final MakeBoms boms;
  final MakeJobs jobs;
  final MakeRepairs repairs;
  final settings = MakeSettings();
  final UserModel user;

  /// Where lists that are brought are written to.
  final db = ExactFirestore();
  late final brought = BroughtListsProvider(
    saverFor: (_) => ListSaver(companyId: 'c1', firestore: db),
    ratesFor: (_) => RateSaver(companyId: 'c1', firestore: db),
    peopleFor: (_) => PeopleSaver(companyId: 'c1', firestore: db),
  );

  /// Routes opened, with what was handed over.
  final opened = <(String, Object?)>[];

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    Size size = const Size(390, 844),
    double letters = 1,
    bool dark = false,
    // Stands in the place of the app and of [screen], with the same shop.
    Widget? app,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final home = HomeCustomizationProvider();
    await home.setCompanyId('c1');
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = letters;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MultiProvider(
        // Or the page of the shop before would stay on the screen.
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth(user)),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<BroughtListsProvider>.value(value: brought),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<BomProvider>.value(value: boms),
          ChangeNotifierProvider<JobWorkProvider>.value(value: jobs),
          ChangeNotifierProvider<ServiceJobProvider>.value(value: repairs),
          ChangeNotifierProvider<VendorProvider>(create: (_) => _Vendors()),
          ChangeNotifierProvider<CustomerProvider>(create: (_) => _Customers()),
          ChangeNotifierProvider<SerialProvider>(create: (_) => _Serials()),
          ChangeNotifierProvider<CategoryProvider>(
            create: (_) => _Categories(),
          ),
          ChangeNotifierProvider<StockProvider>(create: (_) => TestStock([])),
          ChangeNotifierProvider.value(value: home),
          ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
          ChangeNotifierProvider(create: (_) => BillingProvider()),
          ChangeNotifierProvider(create: (_) => SalesOrderProvider()),
          ChangeNotifierProvider(create: (_) => TransferOrderProvider()),
          ChangeNotifierProvider(create: (_) => PurchaseOrderProvider()),
          ChangeNotifierProvider(create: (_) => PlanCatalogProvider()),
          ChangeNotifierProvider(create: (_) => AuditLogProvider()),
        ],
        child:
            app ??
            MaterialApp(
              theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
              onGenerateRoute: (settings) {
                if (settings.name == '/') {
                  return MaterialPageRoute<void>(
                    settings: settings,
                    builder: (_) => screen,
                  );
                }
                opened.add((settings.name!, settings.arguments));
                return MaterialPageRoute<void>(
                  settings: settings,
                  builder: (_) => const Scaffold(body: Text('another page')),
                );
              },
            ),
      ),
    );
    app == null ? await tester.pumpAndSettle() : await tester.pump();
  }
}

/// Nothing is wider than the screen. A text drawn smaller to fit counts as it is
/// seen, and what stands beside the screen on purpose (a row of chips one can
/// push along) does not count.
///
/// The words are whole as well, but for the very long name. With big letters
/// that is asked of the short ones: what the main button does, the state of a
/// record, the name of a count.
void expectFits(WidgetTester tester, [String page = '']) {
  expect(tester.takeException(), isNull, reason: page);
  final width = tester.view.physicalSize.width;
  for (final text in find.byType(Text).evaluate()) {
    if (text.findAncestorWidgetOfExactType<SingleChildScrollView>()
        case final v? when v.scrollDirection == Axis.horizontal) {
      continue;
    }
    final box = text.renderObject! as RenderBox;
    final at = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    expect(at.right, lessThanOrEqualTo(width + .5), reason: '$page $text');
  }
  final every = find.byType(RichText);
  final short = {
    for (final type in [ShimmerButton, StatusBadge, MetricCard])
      ...tester.renderObjectList(
        find.descendant(of: find.byType(type), matching: every),
      ),
  };
  final ordinary = tester.platformDispatcher.textScaleFactor == 1;
  for (final text in tester.renderObjectList<RenderParagraph>(every)) {
    final words = text.text.toPlainText();
    if (words.contains(longName) || !(ordinary || short.contains(text))) {
      continue;
    }
    expect(text.didExceedMaxLines, isFalse, reason: '$page $words');
  }
}

/// Every width, size of letters and theme the pages have to work in.
const looks = [
  (width: 320.0, letters: 1.0, dark: false),
  (width: 320.0, letters: 1.4, dark: true),
  (width: 390.0, letters: 1.0, dark: true),
  (width: 390.0, letters: 1.4, dark: false),
];
