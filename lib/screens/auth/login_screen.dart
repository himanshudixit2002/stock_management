import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../utils/responsive.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../widgets/animations.dart';
import '../../widgets/branded_splash.dart';
import '../../widgets/neumorphic.dart';
import '../../widgets/promo_banner.dart';
import '../../utils/dialogs.dart';
import '../../utils/validators.dart';

const double _kAuthHeaderMaxWidth = 1180;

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
    if (!_formKey.currentState!.validate()) return;

    final authProvider = context.read<AuthProvider>();
    final success = await authProvider.login(
      email: _emailController.text.trim(),
      password: _passwordController.text,
    );

    if (success && mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  void _openRegister() {
    context.read<AuthProvider>().clearError();
    Navigator.pushReplacementNamed(context, AppRoutes.register);
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final isSplitDesktop = screenW >= 920;
    final hPad = Responsive.horizontalPadding(context);

    final formCard = _buildFormCard(context, compact: !isSplitDesktop);

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: AppTheme.bg(context),
        body: Container(
          decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
          child: SafeArea(
            child: Column(
              children: [
                // Unified header bar matching Landing & Register
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: _kAuthHeaderMaxWidth,
                    ),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          NeumorphicCircleButton(
                            size: 42,
                            tooltip: 'Back',
                            onPressed: () => Navigator.pop(context),
                            child: Icon(
                              Icons.arrow_back_rounded,
                              size: 19,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                          const NeumorphicThemeToggle(),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, viewport) => SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 20),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: (viewport.maxHeight - 32).clamp(
                            0.0,
                            double.infinity,
                          ),
                        ),
                        child: Center(
                          child: isSplitDesktop
                              ? ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 920,
                                  ),
                                  child: _buildSplitDesktopCard(
                                    context,
                                    formCard,
                                  ),
                                )
                              : ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 420,
                                  ),
                                  child: formCard,
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSplitDesktopCard(BuildContext context, Widget formCard) {
    final isDark = AppTheme.isDark(context);
    return FadeSlideIn(
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.surface(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusCardXL),
          border: Border.all(
            color: isDark ? const Color(0xFF233040) : const Color(0xFFD5DDE7),
          ),
          boxShadow: AppTheme.neuShadow(context, level: 3),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusCardXL),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 5,
                  child: Container(
                    padding: const EdgeInsets.all(36),
                    decoration: BoxDecoration(
                      gradient: AppTheme.heroGrad(context),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const NeumorphicEmblem(
                          outerSize: 72,
                          innerSize: 58,
                          circular: false,
                          darkCore: true,
                          onDarkSurface: true,
                          child: BrandLogo(size: 44),
                        ),
                        const SizedBox(height: 22),
                        const Text(
                          'SmartShelfKart',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.7,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Precision stock control, counter-speed billing, and live business analytics in one calm workspace.',
                          style: TextStyle(
                            fontSize: 14.5,
                            color: Colors.white.withValues(alpha: 0.86),
                            height: 1.55,
                          ),
                        ),
                        const SizedBox(height: 28),
                        const _BrandBullet('Real-time multi-location tracking'),
                        const SizedBox(height: 12),
                        const _BrandBullet('Fast POS and GST-ready invoices'),
                        const SizedBox(height: 12),
                        const _BrandBullet('Role-based security & audit trail'),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  flex: 5,
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: formCard,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFormCard(BuildContext context, {required bool compact}) {
    final isDark = AppTheme.isDark(context);
    final innerForm = AutofillGroup(
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NeumorphicSegmentedPill(
              labels: const ['Sign in', 'Join'],
              selectedIndex: 0,
              height: compact ? 44 : 46,
              onChanged: (i) {
                if (i == 1) _openRegister();
              },
            ),
            SizedBox(height: compact ? 18 : 24),
            if (compact) ...[
              const Center(
                child: ScaleFadeIn(
                  child: NeumorphicEmblem(
                    outerSize: 72,
                    innerSize: 58,
                    circular: false,
                    darkCore: true,
                    child: BrandLogo(size: 44),
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],
            Text(
              'Welcome back',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: compact ? 24 : 26,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPri(context),
                letterSpacing: -0.6,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Sign in to your workspace',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                color: AppTheme.textTer(context),
              ),
            ),
            SizedBox(height: compact ? 14 : 18),
            const PromoBanner(compact: true),
            Consumer<AuthProvider>(
              builder: (context, auth, _) {
                if (auth.errorMessage == null) {
                  return const SizedBox.shrink();
                }
                return Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.danger(context).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                    border: Border.all(
                      color: AppTheme.danger(context).withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        color: AppTheme.danger(context),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          auth.errorMessage!,
                          style: TextStyle(
                            color: AppTheme.danger(context),
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            NeumorphicTextField(
              controller: _emailController,
              label: 'Email address',
              hint: 'you@company.com',
              prefixIcon: Icons.mail_outline_rounded,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => _passwordFocus.requestFocus(),
              validator: validateEmail,
            ),
            const SizedBox(height: 12),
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
              suffix: IconButton(
                tooltip: _showPassword ? 'Hide password' : 'Show password',
                icon: Icon(
                  _showPassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 19,
                  color: AppTheme.textTer(context),
                ),
                onPressed: () {
                  setState(() => _showPassword = !_showPassword);
                },
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Please enter your password';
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 44),
                ),
                child: const Text(
                  'Forgot password?',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Consumer<AuthProvider>(
              builder: (context, auth, _) {
                return ShimmerButton(
                  label: auth.isLoading ? 'Signing in…' : 'Sign in',
                  icon: auth.isLoading ? null : Icons.arrow_forward_rounded,
                  trailingIcon: true,
                  height: 50,
                  onPressed: auth.isLoading ? null : _login,
                );
              },
            ),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  "New to SmartShelfKart? ",
                  style: TextStyle(
                    color: AppTheme.textSec(context),
                    fontSize: 13,
                  ),
                ),
                TextButton(
                  onPressed: _openRegister,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(0, 44),
                  ),
                  child: Text(
                    'Create Account',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: AppTheme.primaryText(context),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (!compact) return innerForm;

    return FadeSlideIn(
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
        decoration: BoxDecoration(
          color: AppTheme.surface(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusCardXL),
          border: Border.all(
            color: isDark ? const Color(0xFF233040) : const Color(0xFFD5DDE7),
          ),
          boxShadow: AppTheme.neuShadow(context, level: 3),
        ),
        child: innerForm,
      ),
    );
  }
}

class _BrandBullet extends StatelessWidget {
  final String text;
  const _BrandBullet(this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: const Color(0xFF22D3EE).withValues(alpha: 0.18),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: const Icon(
            Icons.check_rounded,
            size: 14,
            color: Color(0xFF67E8F9),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              color: Colors.white.withValues(alpha: 0.92),
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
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
        authProvider.errorMessage ?? 'Failed to send reset email',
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
                  'Enter your email address and we\'ll send you a link to reset your password.',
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
