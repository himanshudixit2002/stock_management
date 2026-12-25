import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/brought_list.dart';
import '../../../utils/date_formats.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/brand/tied_bundle.dart';
import '../../../widgets/show_sheet.dart';

/// "25 Dec, 412 products, Asha"
String slipOf(BroughtList list) {
  final (one, more) = switch (list.about) {
    ListAbout.goods => ('product', 'products'),
    ListAbout.rates => ('new price', 'new prices'),
    ListAbout.people => ('person', 'people'),
  };
  return [
    AppDates.day.format(list.at),
    list.count == 1 ? '1 $one' : '${list.count} $more',
    if (list.byName.isNotEmpty) list.byName,
  ].join(', ');
}

/// How a list stands, or empty when it is simply in the shop.
String stateOf(BroughtList list) => list.stopped
    ? 'Stopped at ${list.doneCount} of ${list.count}'
    : list.backStopped
    ? 'Half taken back'
    : list.isBack
    ? 'Taken back${list.backAt == null ? '' : ' on ${AppDates.day.format(list.backAt!)}'}'
    : '';

/// The lists that were brought, as tied bundles with their slips.
class BroughtLists extends StatelessWidget {
  const BroughtLists({super.key, required this.lists, required this.onOpen});

  final List<BroughtList> lists;
  final ValueChanged<BroughtList> onOpen;

  @override
  Widget build(BuildContext context) => RowPanel(
    children: [
      for (final list in lists)
        InkWell(
          key: ValueKey(list.id),
          onTap: () => onOpen(list),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Row(
              children: [
                Opacity(
                  opacity: list.isBack ? .6 : 1,
                  child: TiedBundle(width: 52, tied: !list.isBack),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        list.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        slipOf(list),
                        style: TextStyle(
                          fontSize: 14,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                      if (stateOf(list) case final state when state.isNotEmpty)
                        Text(
                          state,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: list.stopped || list.backStopped
                                ? AppTheme.warning(context)
                                : AppTheme.textSec(context),
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: AppTheme.iconMute(context),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

/// What somebody wants to do with a bundle.
enum BundleWish { carryOn, takeBack }

/// The bundle, big, with its slip and what can be done with it.
Future<BundleWish?> openBundle(BuildContext context, BroughtList list) =>
    showSheet<BundleWish>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) {
        final known = list.count - list.fresh;
        final state = stateOf(list);
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            SheetInMiddle.isHere(context) ? 28 : 4,
            24,
            24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: TiedBundle(width: 148, tied: !list.isBack)),
              const SizedBox(height: 16),
              Text(
                list.title,
                textAlign: TextAlign.center,
                style: AppTheme.display(
                  22,
                  height: 1.2,
                  color: AppTheme.textPri(context),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                slipOf(list),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15.5,
                  color: AppTheme.textSec(context),
                ),
              ),
              if (state.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    state,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
              if (!list.isBack) ...[
                const SizedBox(height: 18),
                Text(
                  list.isRates
                      ? 'Put back, everything costs and sells for what it did '
                            'before this list. What was changed since stays.'
                      : list.about == ListAbout.people
                      ? takenBackPeople(list.fresh, known)
                      : _what(list.fresh, known),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1.45,
                    color: AppTheme.textSec(context),
                  ),
                ),
                const SizedBox(height: 18),
                if (list.stopped)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: FilledButton(
                      onPressed: () =>
                          Navigator.pop(context, BundleWish.carryOn),
                      child: Text(
                        'Carry on with the other '
                        '${list.count - list.doneCount}',
                      ),
                    ),
                  ),
                OutlinedButton(
                  onPressed: () => Navigator.pop(context, BundleWish.takeBack),
                  child: Text(
                    list.isRates
                        ? 'Put the old prices back'
                        : list.backStopped
                        ? 'Go on taking it back'
                        : 'Take it back',
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );

/// What happens to the people of a list when it is taken back.
String takenBackPeople(int fresh, int known) => [
  if (fresh > 0)
    fresh == 1
        ? 'The new one goes out again.'
        : 'The $fresh new ones go out again.',
  if (known > 0)
    known == 1
        ? 'The old balance of the one you had before is as it was.'
        : 'The old balances of the $known you had before are as they were.',
  'Who paid since, or has a bill, stays, and so does their money.',
].join(' ');

String _what(int fresh, int known) => [
  if (fresh > 0)
    'Taken back, ${fresh == 1 ? 'the new one goes' : 'the $fresh new ones go'} '
        'out again.',
  if (known > 0)
    '${fresh > 0 ? '' : 'Taken back, '}'
        '${known == 1 ? 'the one' : 'the $known'} you had before '
        '${known == 1 ? 'is' : 'are'} as '
        '${known == 1 ? 'it was' : 'they were'}.',
  'What was sold since stays true.',
].join(' ');
