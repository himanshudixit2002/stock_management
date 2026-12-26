import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/routes.dart';
import '../config/theme.dart';
import '../providers/auth_provider.dart';
import 'animations.dart';
import 'brand/toy_elephant.dart';

/// Wraps a child widget and only shows it when the user has the required permission.
/// Shows a fallback (or a default "no permission" scaffold) otherwise.
class PermissionGate extends StatelessWidget {
  final String permission;
  final Widget child;
  final Widget? fallback;
  final String? featureName;

  const PermissionGate({
    super.key,
    required this.permission,
    required this.child,
    this.fallback,
    this.featureName,
  });

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    if (user != null && user.hasPermission(permission)) {
      return child;
    }
    return fallback ?? _NoPermissionScaffold(featureName: featureName);
  }
}

/// Checks ANY of the listed permissions and shows the child if at least one passes.
class AnyPermissionGate extends StatelessWidget {
  final List<String> permissions;
  final Widget child;
  final Widget? fallback;
  final String? featureName;

  const AnyPermissionGate({
    super.key,
    required this.permissions,
    required this.child,
    this.fallback,
    this.featureName,
  });

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    if (user != null && user.hasAnyPermission(permissions)) {
      return child;
    }
    return fallback ?? _NoPermissionScaffold(featureName: featureName);
  }
}

class _NoPermissionScaffold extends StatelessWidget {
  final String? featureName;
  const _NoPermissionScaffold({this.featureName});

  @override
  Widget build(BuildContext context) {
    // Someone who logged out and pressed Back is not short of a permission, and
    // has no admin to ask.
    final auth = context.watch<AuthProvider>();
    final signedOut = auth.currentUser == null;
    final page = featureName ?? 'this page';
    return ClosedRoom(
      name: featureName ?? 'Not allowed',
      title: signedOut ? 'Sign in first' : 'This room is closed',
      text: signedOut
          ? 'Sign in to open $page.'
          : '${page[0].toUpperCase()}${page.substring(1)} is not open '
                'for you.\n${auth.askOwner} if you need it.',
      next: signedOut
          ? ShimmerButton(
              label: 'Sign in',
              fullWidth: false,
              onPressed: () => Navigator.of(context)
                ..popUntil((route) => route.isFirst)
                ..pushNamed(AppRoutes.login),
            )
          : null,
    );
  }
}

/// A page in the place of one that is not open: why, and the way on.
class ClosedRoom extends StatelessWidget {
  const ClosedRoom({
    super.key,
    required this.name,
    required this.title,
    required this.text,
    this.next,
    this.below,
  });

  /// What the page is called that is not open.
  final String name;
  final String title;
  final String text;

  /// What to do about it. Without it the button goes back.
  final Widget? next;

  /// Under the button: how to reach somebody.
  final Widget? below;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(name)),
    backgroundColor: AppTheme.bg(context),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // It keeps its eyes shut: what is behind here is not for this
              // person, or not yet.
              const ToyElephant(width: 168, eyesShut: true),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 6),
              Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  color: AppTheme.textSec(context),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 22),
              next ??
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 50),
                    ),
                    onPressed: () {
                      final nav = Navigator.of(context);
                      if (nav.canPop()) nav.maybePop();
                    },
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('Go back'),
                  ),
              if (below case final below?) ...[
                const SizedBox(height: 22),
                below,
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// Inline visibility helper: hides its child if the user lacks the permission.
class PermissionVisible extends StatelessWidget {
  final String permission;
  final Widget child;

  const PermissionVisible({
    super.key,
    required this.permission,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    if (user != null && !user.hasPermission(permission)) {
      return const SizedBox.shrink();
    }
    return child;
  }
}
