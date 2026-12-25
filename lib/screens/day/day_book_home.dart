import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/feature_visibility.dart';
import '../billing/payments_ledger_screen.dart';
import '../register/register_session_list_screen.dart';
import '../reports/day_book_screen.dart';

/// The ways to look into the Day book.
enum DayBookView {
  /// One day as a page of the shop's diary.
  day('By day', 'dayBook'),

  /// One payment, whenever it was.
  payments('Payments', 'paymentsLedger'),

  /// The counts of the cashiers.
  shifts('Shifts', 'registerSessions');

  const DayBookView(this.label, this.featureId);

  final String label;
  final String featureId;
}

/// The Day book: one name for what used to be three places. "What came in today?",
/// "did they pay?" and "was the cash right?" are one question to a shopkeeper.
///
/// The old addresses open it on the view they were about.
class DayBookHome extends StatefulWidget {
  const DayBookHome({super.key, this.view = DayBookView.day});

  final DayBookView view;

  @override
  State<DayBookHome> createState() => _DayBookHomeState();
}

class _DayBookHomeState extends State<DayBookHome> {
  late DayBookView _view = widget.view;

  @override
  Widget build(BuildContext context) {
    final vis = FeatureVisibility.watch(context);
    final views = [
      for (final view in DayBookView.values)
        if (view == _view || vis.allowsId(view.featureId)) view,
    ];
    final tabs = views.length < 2
        ? null
        : _Tabs(
            views: views,
            shown: _view,
            onPick: (view) => setState(() => _view = view),
          );
    return switch (_view) {
      DayBookView.day => DayBookScreen(tabs: tabs),
      DayBookView.payments => PaymentsLedgerScreen(tabs: tabs),
      DayBookView.shifts => RegisterSessionListScreen(tabs: tabs),
    };
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.views, required this.shown, required this.onPick});

  final List<DayBookView> views;
  final DayBookView shown;
  final ValueChanged<DayBookView> onPick;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final view in views)
          ChoiceChip(
            key: Key('day-book-${view.name}'),
            label: Text(view.label),
            selected: view == shown,
            onSelected: (_) {
              HapticFeedback.selectionClick();
              onPick(view);
            },
          ),
      ],
    ),
  );
}
