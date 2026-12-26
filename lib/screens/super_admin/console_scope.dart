import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/company_plan_model.dart';
import '../../providers/platform_news_provider.dart';
import '../../providers/super_admin_provider.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../widgets/show_sheet.dart';
import 'console_data.dart';

/// One page of the console's menu.
enum ConsolePage {
  home('Home', Icons.home_rounded),
  companies('Companies', Icons.storefront_rounded),
  people('People', Icons.people_alt_rounded),
  invitations('Invitations', Icons.confirmation_number_rounded),
  features('Features', Icons.toggle_on_rounded),
  plans('Plans', Icons.sell_rounded),
  messages('Messages', Icons.forum_rounded),
  ai('AI', Icons.savings_rounded),
  health('Health', Icons.monitor_heart_rounded),
  log('Log', Icons.history_rounded),
  settings('Settings', Icons.tune_rounded);

  const ConsolePage(this.label, this.icon);

  final String label;
  final IconData icon;

  /// The four at the bottom of a phone. The others are under "More".
  static const first = [home, companies, people, messages];

  /// Whether it has a line in the menu and in the search. While everything is free for
  /// everyone nobody needs the plans, and the only way to them is in the settings.
  bool get isListed => this != plans || !PlanCatalog.freeForAll;
}

/// A part of the page of one company.
enum CompanyTab {
  overview('Overview'),
  people('People'),
  features('Features'),
  settings('Settings'),
  records('Records'),
  log('Log');

  const CompanyTab(this._label);

  final String _label;

  String get label => this == features && !PlanCatalog.freeForAll
      ? 'Plan and features'
      : _label;
}

/// The ways through the console. The frame around its pages goes them.
abstract interface class ConsoleNav {
  /// Opens a page of the menu. [ask] is what to show there: a filter.
  void go(ConsolePage page, {Object? ask});

  void openCompany(String id, {CompanyTab tab = CompanyTab.overview});

  void openPerson(String uid);

  /// One feature: for all shops, and which ones have it another way.
  void openFeature(String id);

  /// Finds a company, a person or a page.
  void search();

  /// The pages of the console, for what goes on after a wait. What was pressed
  /// can be gone by then: the first company takes the place away that it was
  /// opened from. Null when the console is closed.
  BuildContext? get inside;
}

/// Hands the data and the ways through the console to its pages.
class ConsoleScope extends InheritedWidget {
  const ConsoleScope({
    super.key,
    required this.data,
    required this.nav,
    required super.child,
  });

  final ConsoleData data;
  final ConsoleNav nav;

  static ConsoleScope of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ConsoleScope>()!;

  @override
  bool updateShouldNotify(ConsoleScope old) =>
      old.data != data || old.nav != nav;
}

extension ConsoleContext on BuildContext {
  ConsoleData get console => ConsoleScope.of(this).data;
  ConsoleNav get consoleNav => ConsoleScope.of(this).nav;

  /// Whether whoever looks at this may also change things.
  bool get mayChange => select<SuperAdminProvider, bool>((a) => a.mayChange);

  /// Whether each shop has a plan now. While everything is free for everyone the
  /// console does not speak of plans either.
  bool get plansCount =>
      select<PlatformNewsProvider, bool>((news) => !news.config.freeForAll);
}

/// A window over the whole console: in the middle on a computer, from below on a
/// phone. What is in it knows the console, although it does not lie in it.
Future<T?> showConsoleSheet<T>(
  BuildContext context,
  Widget child, {
  double width = 560,
}) {
  final scope = ConsoleScope.of(context);
  return showSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: Desk.of(context) ? BoxConstraints(maxWidth: width) : null,
    builder: (context) => ConsoleScope(
      data: scope.data,
      nav: scope.nav,
      // The keyboard of a phone lies over a sheet.
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: child,
      ),
    ),
  );
}

/// A form over the whole console, mostly a `ConsoleEditor`.
Future<T?> showConsoleForm<T>(BuildContext context, Widget form) {
  final scope = ConsoleScope.of(context);
  return showDialog<T>(
    context: context,
    // Half a form is lost with one wrong tap beside it.
    barrierDismissible: false,
    builder: (_) => ConsoleScope(data: scope.data, nav: scope.nav, child: form),
  );
}

/// Waits for [work] with the console shut, so that nothing is pressed twice. What
/// takes longer says [words], or how far it is ([now]).
Future<T> showWorking<T>(
  BuildContext context,
  String words,
  Future<T> Function() work, {
  ValueListenable<String>? now,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = RawDialogRoute<void>(
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (_, _, _) =>
        _Working(now ?? AlwaysStoppedAnimation<String>(words)),
  );
  unawaited(navigator.push(route));
  try {
    return await work();
  } finally {
    if (route.isActive) navigator.removeRoute(route);
  }
}

class _Working extends StatefulWidget {
  const _Working(this.words);

  final ValueListenable<String> words;

  @override
  State<_Working> createState() => _WorkingState();
}

class _WorkingState extends State<_Working> {
  bool _slow = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: !_slow
        ? const SizedBox.expand()
        : ColoredBox(
            color: Colors.black.withValues(alpha: .3),
            child: Center(
              child: Material(
                color: AppTheme.card(context),
                borderRadius: BorderRadius.circular(AppTheme.radiusLG),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 20,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                      const SizedBox(width: 16),
                      Flexible(
                        child: ValueListenableBuilder(
                          valueListenable: widget.words,
                          builder: (context, words, _) => Text(
                            words,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
  );
}

/// Does something for the platform and says how it went. True when it worked.
Future<bool> act(
  BuildContext context,
  Future<bool> Function(SuperAdminProvider admin) work, {
  required String done,
  String working = 'One moment',
}) async {
  final admin = context.read<SuperAdminProvider>();
  final nav = context.consoleNav;
  final ok = await showWorking(context, working, () => work(admin));
  // The row it was pressed on can be gone, because of just this.
  final here = context.mounted ? context : nav.inside;
  if (here == null || !here.mounted) return ok;
  if (ok) {
    showSuccessSnackBar(here, done, replaces: true);
  } else {
    showProblem(
      here,
      admin,
      again: (context) => act(context, work, done: done, working: working),
    );
  }
  return ok;
}

/// Says why the last thing did not work, or [words]. Where only nobody answered,
/// it can be done [again] as it was, with all that was typed for it. The words
/// stay until somebody presses, and by then they can be on another page.
void showProblem(
  BuildContext context,
  SuperAdminProvider admin, {
  String? words,
  void Function(BuildContext context)? again,
}) {
  final nav = context.consoleNav;
  showErrorSnackBar(
    context,
    words ?? whyNot(admin),
    onRetry: again == null || !admin.nobodyAnswered
        ? null
        : () {
            final here = context.mounted ? context : nav.inside;
            if (here != null && here.mounted) again(here);
          },
  );
}

/// Why the last thing did not work, in words.
String whyNot(SuperAdminProvider admin) =>
    admin.errorMessage ?? 'That did not work. Try again.';
