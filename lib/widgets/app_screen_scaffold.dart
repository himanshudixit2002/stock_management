import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../utils/desk.dart';
import '../utils/responsive.dart';
import 'app_bar_title_row.dart';
import 'glass_panel.dart';
import 'page_scaffold.dart';
import 'shimmer_loading.dart';

/// Standardized scaffold for list and form screens.
///
/// Provides the shared gradient background, an [AppBarTitleRow] header with an
/// optional subtitle, a responsive max-width constraint for web/desktop, and an
/// optional [ShimmerLoading] placeholder while [isLoading] is true. Dark mode is
/// handled automatically via the [AppTheme] context helpers.
class AppScreenScaffold extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? iconColor;
  final List<Widget>? actions;
  final Widget? leading;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;
  final Widget? bottomNavigationBar;

  /// When true, renders a [ShimmerLoading] placeholder instead of [body].
  final bool isLoading;
  final ShimmerLayout shimmerLayout;

  /// When true (default), the body is centered and constrained to a responsive
  /// max width. Set to false for bodies that manage their own width.
  final bool constrainWidth;

  /// How wide the page is at most on a computer, with the room at its sides.
  /// Its head stops there too. Null is as wide as pages get.
  final double? maxWidth;

  /// The list to bring back to its top, with a button for that.
  final ScrollController? toTop;

  /// Optional hero header zone rendered in a [GlassPanel] just below the app
  /// bar (e.g. a summary banner or key stats). Spans the constrained width.
  final Widget? header;

  /// When true (and not loading), [emptyState] is rendered instead of [body].
  /// Lets screens surface a consistent empty/error slot without restructuring.
  final bool isEmpty;
  final Widget? emptyState;

  final Widget body;

  const AppScreenScaffold({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.iconColor,
    this.actions,
    this.leading,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
    this.bottomNavigationBar,
    this.isLoading = false,
    this.shimmerLayout = ShimmerLayout.card,
    this.constrainWidth = true,
    this.maxWidth,
    this.toTop,
    this.header,
    this.isEmpty = false,
    this.emptyState,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    final color = iconColor ?? AppTheme.primary(context);

    final titleWidget = AppBarTitleRow(
      icon: icon,
      color: color,
      title: title,
      subtitle: subtitle,
    );

    final Widget content;
    if (isLoading) {
      content = ShimmerLoading(layout: shimmerLayout);
    } else if (isEmpty && emptyState != null) {
      content = emptyState!;
    } else {
      content = body;
    }

    Widget inner = content;
    if (header != null) {
      inner = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: GlassPanel(
              padding: const EdgeInsets.all(14),
              useContentVariant: true,
              child: header!,
            ),
          ),
          Expanded(child: content),
        ],
      );
    }

    if (constrainWidth) {
      inner = Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth != null && Desk.of(context)
                ? maxWidth!
                : Responsive.contentMaxWidth(context),
          ),
          child: inner,
        ),
      );
    }

    final Widget? fab = floatingActionButton;

    return PageScaffold(
      maxWidth: maxWidth,
      toTop: toTop,
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        leading: leading,
        title: titleWidget,
        actions: actions,
      ),
      floatingActionButton: fab,
      floatingActionButtonLocation: floatingActionButtonLocation,
      bottomNavigationBar: bottomNavigationBar,
      body: SafeArea(child: inner),
    );
  }
}
