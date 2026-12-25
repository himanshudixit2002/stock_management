import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../utils/responsive.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../widgets/animations.dart';
import '../../widgets/neumorphic.dart';
import '../../utils/dialogs.dart';
import '../../utils/person_key.dart';
import '../../utils/validators.dart';
import 'widgets/auth_frame.dart';
import 'widgets/shop_front.dart';
import 'opened_link.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _passwordFocus = FocusNode();
  bool _showPassword = false;

  /// Came here with the link of an invite.
  final _invited = OpenedLink.hasJoin;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _showForgotPasswordDialog() {
    showModalBottomSheet<void>(
      context: context,
      constraints: Responsive.sheetConstraints(context),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ForgotPasswordSheet(
        initialEmail: _emailController.text.trim(),
        hostContext: context,
      ),
    );
  }

  Future<void> _login() async {
    // The number of a key, typed where the email goes.
    if (PersonKey.read(_emailController.text) case final number?) {
      return _openWithKey(number);
    }
    if (!_formKey.currentState!.validate()) return;

    final authProvider = context.read<AuthProvider>();
    final success = await authProvider.login(
      email: _emailController.text.trim(),
      password: _passwordController.text,
      takeInvite: OpenedLink.takeJoin,
    );

    if (success && mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  void _openWithKey([String? number]) {
    context.read<AuthProvider>().clearError();
    Navigator.pushReplacementNamed(
      context,
      AppRoutes.openWithKey,
      arguments: number,
    );
  }

  void _openRegister() {
    context.read<AuthProvider>().clearError();
    Navigator.pushReplacementNamed(context, AppRoutes.register);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return AuthFrame(
      onBack: () => Navigator.pop(context),
      scene: ListenableBuilder(
        listenable: _passwordFocus,
        builder: (context, _) => ShopFront(
          // It looks away while the password is typed, unless it is on show.
          eyesShut: _passwordFocus.hasFocus && !_showPassword,
        ),
      ),
      child: AutofillGroup(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                container: true,
                header: true,
                child: Text(
                  _invited ? 'You are invited' : 'Welcome back',
                  style: AppTheme.display(30, color: AppTheme.textPri(context)),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _invited
                    ? 'Sign in, then you can come into the shop.'
                    : 'Your shop is as you left it.',
                style: TextStyle(
                  fontSize: 15.5,
                  color: AppTheme.textSec(context),
                ),
              ),
              const SizedBox(height: 22),
              AuthError(auth.errorMessage),
              NeumorphicTextField(
                controller: _emailController,
                label: 'Email address',
                hint: 'you@shop.com',
                prefixIcon: Icons.mail_outline_rounded,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _passwordFocus.requestFocus(),
                validator: validateEmail,
              ),
              const SizedBox(height: 14),
              NeumorphicTextField(
                controller: _passwordController,
                focusNode: _passwordFocus,
                label: 'Password',
                hint: 'Enter your password',
                prefixIcon: Icons.lock_outline_rounded,
                obscureText: !_showPassword,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _login(),
                suffix: PasswordEye(
                  shown: _showPassword,
                  onPressed: () =>
                      setState(() => _showPassword = !_showPassword),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Write your password';
                  }
                  if (value.length < 6) {
                    return 'Password must be at least 6 characters';
                  }
                  return null;
                },
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _showForgotPasswordDialog,
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.primaryText(context),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 44),
                  ),
                  child: const Text('Forgot password?'),
                ),
              ),
              const SizedBox(height: 6),
              ShimmerButton(
                label: auth.isLoading ? 'Signing in…' : 'Sign in',
                onPressed: auth.isLoading ? null : _login,
              ),
              const SizedBox(height: 10),
              AuthSwitch(
                question: 'No shop here yet?',
                action: 'Open one',
                onPressed: _openRegister,
              ),
              AuthSwitch(
                question: 'No email?',
                action: 'I have a key',
                onPressed: _openWithKey,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ForgotPasswordSheet extends StatefulWidget {
  final String initialEmail;
  final BuildContext hostContext;

  const _ForgotPasswordSheet({
    required this.initialEmail,
    required this.hostContext,
  });

  @override
  State<_ForgotPasswordSheet> createState() => _ForgotPasswordSheetState();
}

class _ForgotPasswordSheetState extends State<_ForgotPasswordSheet> {
  late final TextEditingController _emailController = TextEditingController(
    text: widget.initialEmail,
  );
  final _formKey = GlobalKey<FormState>();
  bool _isSending = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSending = true);
    final authProvider = widget.hostContext.read<AuthProvider>();
    final success = await authProvider.resetPassword(
      _emailController.text.trim(),
    );
    if (mounted) Navigator.pop(context);
    if (!widget.hostContext.mounted) return;
    if (success) {
      showSuccessSnackBar(
        widget.hostContext,
        'Password reset email sent! Check your inbox.',
      );
    } else {
      showErrorSnackBar(
        widget.hostContext,
        authProvider.errorMessage ?? 'Could not send reset email',
      );
    }
    authProvider.clearError();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SlideUpSheet(
        title: 'Reset Password',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Enter your email. We will send you a link to set a new password.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppTheme.textSec(context),
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 18),
                NeumorphicTextField(
                  controller: _emailController,
                  label: 'Email address',
                  hint: 'you@company.com',
                  prefixIcon: Icons.mail_outline_rounded,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  validator: validateEmail,
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isSending
                            ? null
                            : () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 14,
                          ),
                        ),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _isSending ? null : _submit,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 14,
                          ),
                        ),
                        child: _isSending
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppTheme.isDark(context)
                                      ? AppTheme.bg(context)
                                      : Colors.white,
                                ),
                              )
                            : const Text('Send Reset Link'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
