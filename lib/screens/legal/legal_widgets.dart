import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../utils/responsive.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../settings/settings_page_shell.dart';

/// A page of text to read. On a computer its lines stop where the eye still
/// finds the next one.
class LegalPage extends StatelessWidget {
  const LegalPage({super.key, required this.title, required this.children});

  static const double _width = PageWidths.one;

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PageScaffold(
    maxWidth: _width,
    appBar: AppBar(title: Text(title)),
    body: Container(
      decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
      child: PageWidth(
        width: _width,
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: Responsive.horizontalPadding(context),
            vertical: 12,
          ),
          physics: Responsive.scrollPhysics(context),
          children: children,
        ),
      ),
    ),
  );
}

/// What the document is for and from when it is. Its name is the page's title.
Widget legalHero(
  BuildContext context, {
  required IconData icon,
  required String subtitle,
  List<String> meta = const [],
}) {
  return GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.all(16),
    child: Row(
      children: [
        ToyBlock(icon: icon, color: AppTheme.primaryColor, size: 56),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(subtitle, style: Theme.of(context).textTheme.titleLarge),
              for (final text in meta)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    text,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

Widget legalSection(String title) {
  return Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 10),
    // A Builder, so that the many places that name a section need no context.
    child: Builder(
      builder: (context) => Semantics(
        container: true,
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.titleLarge),
      ),
    ),
  );
}

Widget legalSubSection(BuildContext context, String title) {
  return Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 4),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: AppTheme.textPri(context),
      ),
    ),
  );
}

Widget legalBody(BuildContext context, String text) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 14,
        color: AppTheme.textSec(context),
        height: 1.6,
      ),
    ),
  );
}

Widget legalBulletList(BuildContext context, List<String> items) {
  return Padding(
    padding: const EdgeInsets.only(left: 8, bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: items
          .map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '\u2022  ',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.primary(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      item,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.textSec(context),
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    ),
  );
}

Widget legalFooter(BuildContext context) {
  return Center(
    child: Text(
      '\u00A9 2026 SmartShelfKart. All rights reserved.',
      style: TextStyle(fontSize: 13, color: AppTheme.textMute(context)),
    ),
  );
}
