import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/home_customization_provider.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/show_sheet.dart';
import '../home/home_tab.dart';

/// The first page of the app as [person] sees it with [rights], on a phone in
/// one's hand. The sentences say what somebody may do; this shows it, also
/// before it is saved.
Future<void> showTheirEyes(
  BuildContext context, {
  required UserModel person,
  required Map<String, bool> rights,
}) => showSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: Responsive.sheetConstraints(context),
  backgroundColor: Colors.transparent,
  builder: (_) => SlideUpSheet(
    title: person.name.trim().isEmpty
        ? 'What they see'
        : 'What ${person.name.trim()} sees',
    child: TheirPhone(person: person.copyWith()..resolvedPermissions = rights),
  ),
);

/// A phone with the first page of [person] on it. It can be scrolled, and
/// nothing on it can be tapped.
class TheirPhone extends StatelessWidget {
  const TheirPhone({super.key, required this.person});

  final UserModel person;

  static const Size _screen = Size(390, 844);

  /// Longer than the page of most helpers. The page itself decides how much of
  /// it there is.
  static const double _length = 1500;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
        child: Text(
          'Their first page, as it is now. Nothing on it can be tapped here.',
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
      ),
      Flexible(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 330),
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 20),
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                // At night the sheet is as dark as a phone.
                color: AppTheme.isDark(context)
                    ? AppTheme.peacockLit
                    : AppTheme.toyInk,
                borderRadius: BorderRadius.circular(34),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(27),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final small = math.min(1.0, box.maxWidth / _screen.width);
                    return SingleChildScrollView(
                      child: SizedBox(
                        height: _length * small,
                        child: FittedBox(
                          fit: BoxFit.fitWidth,
                          alignment: Alignment.topCenter,
                          child: _page(context),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _page(BuildContext context) => SizedBox(
    width: _screen.width,
    height: _length,
    child: MediaQuery(
      data: MediaQuery.of(context).copyWith(
        size: _screen,
        padding: const EdgeInsets.only(top: 12),
        viewPadding: EdgeInsets.zero,
        textScaler: TextScaler.noScaling,
      ),
      child: DeskScope(
        menu: false,
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>(create: (_) => _As(person)),
            // The shortcuts a new phone has. Which ones they chose on theirs is
            // known only there.
            ChangeNotifierProvider(create: (_) => HomeCustomizationProvider()),
          ],
          child: ExcludeFocus(
            child: IgnorePointer(
              child: Material(
                color: AppTheme.bg(context),
                child: const HomeTab(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _As extends AuthProvider {
  _As(this.person);

  final UserModel person;

  @override
  UserModel? get currentUser => person;

  @override
  UserModel? get signedInUser => person;
}
