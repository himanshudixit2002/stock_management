import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/widgets/metric_card.dart';

void main() {
  Future<void> pumpMetric(
    WidgetTester tester,
    String value, {
    bool disableAnimations = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnimations),
            child: MetricCard(
              label: 'Revenue',
              value: value,
              icon: Icons.payments_rounded,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('preserves commas and decimals for currency figures', (
    tester,
  ) async {
    await pumpMetric(tester, '₹1,234.50');
    expect(find.text('₹1,234.50'), findsOneWidget);
  });

  testWidgets('preserves compact suffix and single decimal', (tester) async {
    await pumpMetric(tester, '₹12.5k');
    expect(find.text('₹12.5k'), findsOneWidget);
  });

  testWidgets('preserves negative values and whole integers', (tester) async {
    await pumpMetric(tester, '−₹42');
    expect(find.text('−₹42'), findsOneWidget);
  });

  testWidgets('preserves Indian comma grouping and leaves non-metrics intact', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                MetricCard(
                  label: 'Sales',
                  value: '₹1,23,456.50',
                  icon: Icons.payments_rounded,
                ),
                MetricCard(
                  label: 'Annual',
                  value: '₹1,23,45,678.50',
                  icon: Icons.payments_rounded,
                ),
                MetricCard(
                  label: 'Loss',
                  value: '−₹1,234.50',
                  icon: Icons.payments_rounded,
                ),
                MetricCard(
                  label: 'Top SKU',
                  value: 'SKU-42',
                  icon: Icons.qr_code_rounded,
                ),
                MetricCard(
                  label: 'Batch',
                  value: '0042',
                  icon: Icons.tag_rounded,
                ),
                MetricCard(
                  label: 'Date',
                  value: '2026-04-01',
                  icon: Icons.event_rounded,
                ),
                MetricCard(
                  label: 'Time',
                  value: '12:30',
                  icon: Icons.schedule_rounded,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('₹1,23,456.50'), findsOneWidget);
    expect(find.text('₹1,23,45,678.50'), findsOneWidget);
    expect(find.text('−₹1,234.50'), findsOneWidget);
    expect(find.text('SKU-42'), findsOneWidget);
    expect(find.text('0042'), findsOneWidget);
    expect(find.text('2026-04-01'), findsOneWidget);
    expect(find.text('12:30'), findsOneWidget);
  });
}
