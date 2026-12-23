import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/routes.dart';
import '../config/theme.dart';
import '../providers/auth_provider.dart';
import 'animations.dart';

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
    final signedOut = context.watch<AuthProvider>().currentUser == null;
    final page = featureName ?? 'this page';
    return Scaffold(
      appBar: AppBar(title: Text(featureName ?? 'Not allowed')),
      backgroundColor: AppTheme.bg(context),
      body: AnimatedGradientBackground(
        colors: [
          (signedOut ? AppTheme.primary(context) : AppTheme.danger(context))
              .withValues(alpha: 0.08),
          AppTheme.bg(context),
        ],
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedIconBadge(
                  icon: signedOut ? Icons.login_rounded : Icons.lock_rounded,
                  color: signedOut
                      ? AppTheme.primary(context)
                      : AppTheme.danger(context),
                  size: 88,
                ),
                const SizedBox(height: 24),
                Text(
                  signedOut ? 'Please sign in' : 'No Permission',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPri(context),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  signedOut
                      ? 'Sign in to open $page.'
                      : 'You are not allowed to open $page.\nAsk your admin.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: AppTheme.textTer(context),
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                if (signedOut)
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context)
                      ..popUntil((route) => route.isFirst)
                      ..pushNamed(AppRoutes.login),
                    icon: const Icon(Icons.login_rounded),
                    label: const Text('Sign in'),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () {
                      final nav = Navigator.of(context);
                      if (nav.canPop()) nav.maybePop();
                    },
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('Go Back'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
