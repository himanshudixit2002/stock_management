import 'package:flutter/material.dart';

import '../../../config/theme.dart';

/// The one question on a page, in the letters of the logo.
class BigQuestion extends StatelessWidget {
  const BigQuestion(this.text, {super.key, this.note});

  final String text;
  final String? note;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        container: true,
        header: true,
        child: Text(
          text,
          style: AppTheme.display(
            24,
            height: 1.15,
            color: AppTheme.textPri(context),
          ),
        ),
      ),
      if (note case final note?)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            note,
            style: TextStyle(
              fontSize: 15,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
        ),
    ],
  );
}

/// An answer as big as a hand: words on the left, what it comes to on the right.
class BigAnswer extends StatelessWidget {
  const BigAnswer({
    super.key,
    required this.title,
    this.sub,
    this.picture,
    this.result,
    required this.onTap,
  });

  final String title;
  final String? sub;
  final Widget? picture;

  /// "64", when that is what the answer makes.
  final String? result;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Material(
      color: AppTheme.card(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        side: BorderSide(color: AppTheme.dividerStrongC(context), width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                if (picture case final picture?) ...[
                  picture,
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 17,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      if (sub case final sub?)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            sub,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.35,
                              color: AppTheme.textSec(context),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (result case final result?) ...[
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 110),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        result,
                        style: AppTheme.display(
                          28,
                          color: AppTheme.primary(context),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// One value of a row as a price tag, to be picked. White in both themes, as
/// paper is.
class ValueTag extends StatelessWidget {
  const ValueTag({
    super.key,
    required this.value,
    this.heading = '',
    this.chosen = false,
    required this.onTap,
  });

  final String value;

  /// The heading of its column, for who knows it.
  final String heading;

  /// What the app had taken.
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: chosen,
    label: heading.isEmpty ? value : '$value, $heading',
    excludeSemantics: true,
    onTap: onTap,
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        side: BorderSide(
          color: chosen ? AppTheme.leaf : AppTheme.dividerStrong,
          width: chosen ? 3 : 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 62, minWidth: 84),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 9, 14, 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The hole for the string.
                Container(
                  width: 9,
                  height: 9,
                  decoration: const BoxDecoration(
                    color: AppTheme.creamShade,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 9),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.display(20, color: AppTheme.toyInk),
                      ),
                      if (heading.isNotEmpty)
                        Text(
                          heading,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppTheme.textTertiary,
                          ),
                        ),
                    ],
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

/// The other lists of a file that has them all: "Customers", "Suppliers".
class OtherLists extends StatelessWidget {
  const OtherLists(this.names, {super.key, required this.onOpen});

  final List<String> names;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => names.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Also in this file:',
                style: TextStyle(
                  fontSize: 15,
                  color: AppTheme.textSec(context),
                ),
              ),
              for (final name in names)
                ActionChip(label: Text(name), onPressed: () => onOpen(name)),
            ],
          ),
        );
}

/// "Toor Dal is no longer in the file. It stays in your shop."
String goneFromFile(List<String> names, {bool people = false}) =>
    names.length == 1
    ? '${names.single} is no longer in the file. '
          '${people ? 'They stay' : 'It stays'} in your shop.'
    : '${names.length} are no longer in the file, and stay in your shop: '
          '${[...names.take(3), if (names.length > 3) '${names.length - 3} more'].join(', ')}.';
