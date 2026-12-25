import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart' show XFile;
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/brought_lists_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/screens/bills/bill_scan_flow.dart';
import 'package:stock_management/screens/excel/bring_list_screen.dart';
import 'package:stock_management/services/bill_scan_service.dart';
import 'package:stock_management/services/lists/list_plan.dart';
import 'package:stock_management/services/lists/list_saver.dart';

import '../helpers/exact_firestore.dart';
import '../helpers/firebase_test_setup.dart';

/// A file as Android's document picker hands it over: a content:// URI, so
/// [path] is null and only the bytes can be read.
final class _ContentFile extends PlatformFile {
  _ContentFile(this.name, this._bytes);

  @override
  final String name;
  final Uint8List _bytes;

  @override
  Uri get uri => Uri.parse('content://documents/1');

  @override
  XFile get xFile => XFile.fromData(_bytes, name: name);

  @override
  int? lengthSync() => _bytes.length;

  @override
  Future<int?> length() async => _bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(_bytes);
}

class _FakePicker extends FilePickerPlatform {
  _FakePicker(this.file);
  final PlatformFile? file;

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

class _FakeAuthProvider extends AuthProvider {
  @override
  UserModel? get currentUser => testOwner();
}

void main() {
  setUpAll(setupFirebaseForTests);

  void usePicker(PlatformFile? file) {
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _FakePicker(file);
    addTearDown(() => FilePickerPlatform.instance = previous);
  }

  Future<void> pumpImport(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(
            value: _FakeAuthProvider(),
          ),
          ChangeNotifierProvider(create: (_) => ProductProvider()),
          ChangeNotifierProvider(create: (_) => CategoryProvider()),
          ChangeNotifierProvider(create: (_) => VendorProvider()),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
          ChangeNotifierProvider(
            create: (_) => BroughtListsProvider(
              saverFor: (_) =>
                  ListSaver(companyId: 'c1', firestore: ExactFirestore()),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: BringListScreen(
            loadShop: () async => ListShop(
              products: const [],
              places: const ['Main'],
              mainPlace: 'Main',
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> pick(WidgetTester tester) async {
    await tester.tap(find.text('Choose a file'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('import reads a picked file that has no path', (tester) async {
    final file = _ContentFile(
      'stock.csv',
      utf8.encode('Product Name,Category,Quantity\nAssam Tea,Tea,20\n'),
    );
    expect(file.path, isNull);
    usePicker(file);

    await pumpImport(tester);
    await pick(tester);

    expect(find.textContaining('Could not read the file'), findsNothing);
    expect(find.text('Assam Tea'), findsOneWidget);
  });

  testWidgets('import stays put when the picker is dismissed', (tester) async {
    usePicker(null);

    await pumpImport(tester);
    await pick(tester);

    expect(find.text('Choose a file'), findsOneWidget);
    expect(find.textContaining('Could not'), findsNothing);
  });

  testWidgets('a bill PDF with no path reaches the scanner', (tester) async {
    final pdf = Uint8List.fromList(utf8.encode('%PDF-1.7 bill'));
    usePicker(_ContentFile('metro.pdf', pdf));

    BillPage? scanned;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => BillScanFlow.start(
                context,
                scanner: (pages) async {
                  scanned = pages.single;
                  throw Exception('stop after the scan');
                },
              ),
              child: const Text('Scan'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PDF'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(scanned?.bytes, pdf);
    expect(scanned?.isPdf, isTrue);
  });
}
