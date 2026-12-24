import 'dart:convert';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_management/config/shop_type_presets.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/workspace_setup_plan.dart';
import 'package:stock_management/services/workspace_setup_applier.dart';
import 'package:stock_management/services/workspace_setup_service.dart';
import 'package:stock_management/services/workspace_usage_probe.dart';

const _reply = {
  'business_type': 'pharmacy',
  'business_label': 'Medical store',
  'summary': 'You run a medical store in Pune.',
  'details': {'business_name': 'Sharma Medical', 'gstin': '27ABCDE1234F1Z0'},
  'tax_rate': 12,
  'needs': ['billing', 'expiry', 'gst', 'from_the_future'],
  'unsure': ['credit', 'expiry'],
  'categories': ['Tablets', 'Syrups'],
  'units': ['strip'],
  'sizes': <String>[],
  'locations': <String>[],
  'brands': ['Cipla'],
  'items': [
    {'name': 'Crocin', 'category': 'Tablets', 'price': 30, 'quantity': 50},
    {'name': ''},
  ],
};

WorkspaceSetupService _service(
  Future<http.Response> Function(http.Request request) handler,
) => WorkspaceSetupService(
  client: MockClient(handler),
  headers: () async => {'x-company-id': 'c1'},
);

ShopTypePreset _preset(String id) => shopTypePresetById(id)!;

void main() {
  group('asking the assistant', () {
    test('sends the description and reads the answer', () async {
      late http.Request sent;
      final plan = await _service((request) async {
        sent = request;
        return http.Response(jsonEncode(_reply), 200);
      }).propose('medical store in Pune', businessName: 'Sharma Medical');

      expect(sent.url.path, '/api/setup/plan');
      expect(jsonDecode(sent.body), {
        'description': 'medical store in Pune',
        'business_name': 'Sharma Medical',
      });
      expect(plan.source, SetupSource.ai);
      expect(plan.label, 'Medical store');
      // An id this version does not know is ignored, not shown.
      expect(plan.needs, {'billing', 'expiry', 'gst'});
      // Already on, so there is nothing to ask.
      expect(plan.ask, ['credit']);
      expect(plan.details.state, 'Maharashtra');
      expect(plan.taxRate, 12);
      expect(plan.items.single.name, 'Crocin');
      expect(plan.items.single.quantity, 50);
      // Left empty by the assistant, filled from the kind of business.
      expect(plan.locations, ['Dispensary']);
    });

    test('works it out on the device when the assistant fails', () async {
      final failures = <Future<http.Response> Function(http.Request)>[
        (_) async => http.Response('{"detail": {}}', 503),
        (_) async => http.Response('<html>', 200),
        (_) async => http.Response('[]', 200),
        (_) async => throw http.ClientException('offline'),
      ];
      for (final fail in failures) {
        final plan = await _service(
          fail,
        ).propose('kirana shop, udhaar dete hai');
        expect(plan.source, SetupSource.words);
        expect(plan.preset.id, 'kirana');
        expect(plan.needs, contains('credit'));
      }
    });

    test('fills a phone number the assistant missed', () async {
      final plan = await _service(
        (_) async => http.Response(jsonEncode(_reply), 200),
      ).propose('medical store, 9876543210');
      expect(plan.details.phone, '9876543210');
      expect(plan.details.businessName, 'Sharma Medical');
    });

    test('waking it never throws', () {
      _service((_) async => throw http.ClientException('offline')).wake();
    });
  });

  group('the owner changes the plan', () {
    final plan = WorkspaceSetupPlan.fromAi(_reply);

    test('yes adds the need and drops the question', () {
      final next = plan.withNeed('credit', true);
      expect(next.needs, contains('credit'));
      expect(next.ask, isEmpty);
    });

    test('removing billing removes what needs it', () {
      expect(plan.withNeed('billing', false).needs, {'expiry'});
    });

    test('a corrected answer keeps their changes', () {
      final edited = plan
          .withNeed('expiry', false)
          .withNeed('locations', true)
          .copyWith(
            categories: ['Tablets', 'Ayurvedic'],
            details: plan.details.copyWith(businessName: 'Sharma & Sons'),
          )
          .withTaxRate(null);
      final fresh = WorkspaceSetupPlan.fromAi({
        ..._reply,
        'needs': ['billing', 'expiry', 'gst', 'repairs'],
        'categories': ['Tablets', 'Syrups', 'Devices'],
        'details': {
          'business_name': 'Sharma Medical',
          'gstin': '27ABCDE1234F1Z0',
          'phone': '9876543210',
        },
      }).carryingEdits(proposed: plan, edited: edited);

      expect(fresh.needs, {'billing', 'gst', 'locations', 'repairs'});
      expect(fresh.categories, ['Tablets', 'Devices', 'Ayurvedic']);
      expect(fresh.details.businessName, 'Sharma & Sons');
      expect(fresh.details.phone, '9876543210');
      expect(fresh.taxRate, isNull);
    });

    test('something newly said wins over an earlier edit', () {
      final edited = plan.copyWith(
        details: plan.details.copyWith(businessName: 'Typo Medical'),
      );
      final fresh = WorkspaceSetupPlan.fromAi({
        ..._reply,
        'details': {'business_name': 'Verma Medical'},
      }).carryingEdits(proposed: plan, edited: edited);
      expect(fresh.details.businessName, 'Verma Medical');
    });

    test('a question answered no is not asked again', () {
      final edited = plan.copyWith(ask: const []);
      final fresh = WorkspaceSetupPlan.fromAi(
        _reply,
      ).carryingEdits(proposed: plan, edited: edited);
      expect(fresh.ask, isEmpty);
    });
  });

  group('saving business details', () {
    test('writes what was reviewed and leaves the rest', () {
      final next = WorkspaceSetupApplier.billingFor(
        WorkspaceSetupPlan.fromAi(_reply),
        const BillingSettings(businessPhone: '111', invoicePrefix: 'SM'),
      )!;
      expect(next.businessName, 'Sharma Medical');
      expect(next.taxId, '27ABCDE1234F1Z0');
      expect(next.businessState, 'Maharashtra');
      expect(next.defaultTaxRate, 12);
      expect(next.enableTax, isTrue);
      expect(next.businessPhone, '111');
      expect(next.invoicePrefix, 'SM');
    });

    test('never turns a saved GST number or rate into nothing', () {
      final next = WorkspaceSetupApplier.billingFor(
        WorkspaceSetupPlan.fromPreset(_preset('kirana')),
        const BillingSettings(taxId: '27ABCDE1234F1Z0', defaultTaxRate: 18),
      )!;
      expect(next.taxId, '27ABCDE1234F1Z0');
      expect(next.defaultTaxRate, 18);
      expect(next.enableTax, isFalse);
    });

    test('a wrong GST number or UPI ID is never saved', () {
      final next = WorkspaceSetupApplier.billingFor(
        WorkspaceSetupPlan.fromAi(_reply).copyWith(
          details: const SetupDetails(
            businessName: 'Sharma Medical',
            gstin: '27ABCDE1234F1',
            upiId: 'sharma@gmail.com',
          ),
        ),
        const BillingSettings(taxId: '27AAPFU0939F1ZV'),
      )!;
      expect(next.businessName, 'Sharma Medical');
      expect(next.taxId, '27AAPFU0939F1ZV');
      expect(next.upiId, isEmpty);
    });

    test('says nothing changed when nothing did', () {
      expect(
        WorkspaceSetupApplier.billingFor(
          WorkspaceSetupPlan.fromPreset(_preset('pharmacy')),
          const BillingSettings(),
        ),
        isNull,
      );
    });
  });

  test('only the steps with something to do are shown', () {
    final preset = WorkspaceSetupPlan.fromPreset(_preset('kirana'));
    expect(WorkspaceSetupApplier.stepsFor(preset), [
      SetupStep.screens,
      SetupStep.details,
      SetupStep.categories,
    ]);
    expect(WorkspaceSetupApplier.stepsFor(preset.withoutStarterLists()), [
      SetupStep.screens,
      SetupStep.details,
    ]);
    expect(
      WorkspaceSetupApplier.stepsFor(WorkspaceSetupPlan.fromAi(_reply)),
      isNot(contains(SetupStep.settings)),
    );
    expect(
      WorkspaceSetupApplier.stepsFor(
        WorkspaceSetupPlan.fromAi({
          ..._reply,
          'settings': [
            {'id': 'sell.creditDays', 'value': '15 days'},
          ],
        }),
      ),
      SetupStep.values,
    );
  });

  group('what a company already uses', () {
    late FakeFirebaseFirestore db;
    setUp(() => db = FakeFirebaseFirestore());

    Future<void> add(String collection, Map<String, dynamic> data) =>
        db.collection('companies/c1/$collection').add(data);
    Future<Set<String>> inUse(Set<String> current) =>
        WorkspaceUsageProbe(firestore: db).needsInUse('c1', current: current);

    test('is found from its records', () async {
      await add('invoices', {'total': 1});
      await add('batches', {'expiry': 1});
      await add('transactions', {'type': 'transfer'});
      expect(await inUse({}), {'billing', 'expiry', 'locations'});
    });

    test('ignores features that are on but never used', () async {
      expect(await inUse({'repairs', 'manufacturing', 'commission'}), isEmpty);
    });

    test('tells sizes and colours from ordinary products', () async {
      await add('products', {'name': 'Soap', 'itemGroupId': ''});
      expect(await inUse({'variants'}), isEmpty);
      await add('products', {'name': 'Shirt M', 'itemGroupId': 'g1'});
      expect(await inUse({}), {'variants'});
    });

    test('keeps what records cannot settle', () async {
      expect(await inUse({'profit', 'barcode'}), {'profit', 'barcode'});
    });

    test(
      'does not take an order filed by an invoice for taking orders',
      () async {
        await add('salesOrders', {'status': 'dispatched'});
        expect(await inUse({}), isEmpty);
        await add('salesOrders', {'status': 'confirmed'});
        expect(await inUse({}), {'orders'});
      },
    );

    test("never reads another company's records", () async {
      await db.collection('companies/c2/invoices').add({'total': 1});
      expect(await inUse({}), isEmpty);
    });
  });
}
