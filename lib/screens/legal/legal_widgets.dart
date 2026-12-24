import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';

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
        ToyBlock(icon: icon, color: AppTheme.primaryColor, size: 48),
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
                      fontWeight: FontWeight.bold,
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
      style: TextStyle(fontSize: 12.5, color: AppTheme.textMute(context)),
    ),
  );
}
