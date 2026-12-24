import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/signup_defaults.dart';
import '../../utils/validators.dart';
import '../../widgets/animations.dart';
import '../../widgets/branded_splash.dart';
import '../../widgets/neumorphic.dart';
import '../../widgets/promo_banner.dart';

const double _kAuthHeaderMaxWidth = 1180;

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _companyNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _showPassword = false;
  bool _didAttemptSubmit = false;

  @override
  void dispose() {
    _companyNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    setState(() => _didAttemptSubmit = true);
    if (!_formKey.currentState!.validate()) return;

    final email = _emailController.text.trim();
    final authProvider = context.read<AuthProvider>();
    final success = await authProvider.register(
      name: signupDisplayName(email: email),
      email: email,
      password: _passwordController.text,
      companyName: signupCompanyName(_companyNameController.text),
      phone: '',
    );

    if (success && mounted) {
      showSuccessSnackBar(context, 'Account created!');
      final user = authProvider.currentUser!;
      final companyId = user.companyId;
      context.read<ProductProvider>().initialize(companyId: companyId);
      context.read<CategoryProvider>().initialize(companyId: companyId);
      context.read<StockProvider>().initialize(companyId: companyId);
      context.read<VendorProvider>().initialize(companyId: companyId);
      await context.read<SettingsProvider>().initialize(companyId);
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  void _openLogin() {
    context.read<AuthProvider>().clearError();
    Navigator.pushReplacementNamed(context, AppRoutes.login);
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final isWide = screenW >= 820;
    final hPad = Responsive.horizontalPadding(context);
    final isDark = AppTheme.isDark(context);

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: AppTheme.bg(context),
        body: Container(
          decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
          child: SafeArea(
            child: Column(
              children: [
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
                      padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 24),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: (viewport.maxHeight - 36).clamp(
                            0.0,
                            double.infinity,
                          ),
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: isWide ? 480 : 460,
                            ),
                            child: FadeSlideIn(
                              child: Container(
                                padding: EdgeInsets.fromLTRB(
                                  isWide ? 32 : 20,
                                  isWide ? 26 : 20,
                                  isWide ? 32 : 20,
                                  isWide ? 24 : 18,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.surface(context),
                                  borderRadius: BorderRadius.circular(
                                    AppTheme.radiusCardXL,
                                  ),
                                  border: Border.all(
                                    color: isDark
                                        ? const Color(0xFF233040)
                                        : const Color(0xFFD5DDE7),
                                  ),
                                  boxShadow: AppTheme.neuShadow(
                                    context,
                                    level: 3,
                                  ),
                                ),
                                child: AutofillGroup(
                                  child: Form(
                                    key: _formKey,
                                    autovalidateMode: _didAttemptSubmit
                                        ? AutovalidateMode.onUserInteraction
                                        : AutovalidateMode.disabled,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Center(
                                          child: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 320,
                                            ),
                                            child: NeumorphicSegmentedPill(
                                              labels: const ['Sign in', 'Join'],
                                              selectedIndex: 1,
                                              height: 44,
                                              onChanged: (i) {
                                                if (i == 0) _openLogin();
                                              },
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        const Center(
                                          child: ScaleFadeIn(
                                            child: BrandLogo(size: 64),
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Text(
                                          'Create Account',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 24,
                                            fontWeight: FontWeight.w800,
                                            color: AppTheme.textPri(context),
                                            letterSpacing: -0.6,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'Email and password are enough to start. You can add business '
                                          'details later.',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 13,
                                            color: AppTheme.textTer(context),
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        const PromoBanner(compact: true),
                                        Consumer<AuthProvider>(
                                          builder: (context, auth, _) {
                                            if (auth.errorMessage == null ||
                                                auth.errorMessage!.isEmpty) {
                                              return const SizedBox.shrink();
                                            }
                                            return Container(
                                              margin: const EdgeInsets.only(
                                                bottom: 14,
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 14,
                                                    vertical: 10,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: AppTheme.danger(
                                                  context,
                                                ).withValues(alpha: 0.1),
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      AppTheme.radiusMD,
                                                    ),
                                                border: Border.all(
                                                  color: AppTheme.danger(
                                                    context,
                                                  ).withValues(alpha: 0.28),
                                                ),
                                              ),
                                              child: Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Icon(
                                                    Icons.error_outline_rounded,
                                                    color: AppTheme.danger(
                                                      context,
                                                    ),
                                                    size: 18,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Text(
                                                      auth.errorMessage!,
                                                      style: TextStyle(
                                                        color: AppTheme.danger(
                                                          context,
                                                        ),
                                                        fontSize: 13,
                                                        height: 1.35,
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
                                          focusNode: _emailFocus,
                                          label: 'Email address',
                                          hint: 'you@shop.com',
                                          prefixIcon:
                                              Icons.mail_outline_rounded,
                                          keyboardType:
                                              TextInputType.emailAddress,
                                          autofillHints: const [
                                            AutofillHints.email,
                                          ],
                                          validator: validateEmail,
                                          textInputAction: TextInputAction.next,
                                          onSubmitted: (_) =>
                                              _passwordFocus.requestFocus(),
                                        ),
                                        const SizedBox(height: 12),
                                        NeumorphicTextField(
                                          controller: _passwordController,
                                          focusNode: _passwordFocus,
                                          label: 'Password',
                                          hint: 'At least 6 characters',
                                          prefixIcon:
                                              Icons.lock_outline_rounded,
                                          obscureText: !_showPassword,
                                          autofillHints: const [
                                            AutofillHints.newPassword,
                                          ],
                                          suffix: IconButton(
                                            tooltip: _showPassword
                                                ? 'Hide password'
                                                : 'Show password',
                                            icon: Icon(
                                              _showPassword
                                                  ? Icons
                                                        .visibility_off_outlined
                                                  : Icons.visibility_outlined,
                                              size: 19,
                                              color: AppTheme.textTer(context),
                                            ),
                                            onPressed: () {
                                              setState(
                                                () => _showPassword =
                                                    !_showPassword,
                                              );
                                            },
                                          ),
                                          validator: (value) {
                                            if (value == null ||
                                                value.isEmpty) {
                                              return 'Password is required';
                                            }
                                            if (value.length < 6) {
                                              return 'Use at least 6 characters';
                                            }
                                            return null;
                                          },
                                          textInputAction: TextInputAction.next,
                                          onSubmitted: (_) => _register(),
                                        ),
                                        ListenableBuilder(
                                          listenable: _passwordController,
                                          builder: (context, _) {
                                            if (_passwordController
                                                .text
                                                .isEmpty) {
                                              return const SizedBox.shrink();
                                            }
                                            return Padding(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                    4,
                                                    8,
                                                    4,
                                                    0,
                                                  ),
                                              child: _PasswordStrengthIndicator(
                                                password:
                                                    _passwordController.text,
                                              ),
                                            );
                                          },
                                        ),
                                        const SizedBox(height: 12),
                                        NeumorphicTextField(
                                          controller: _companyNameController,
                                          label: 'Business name (optional)',
                                          hint: 'You can add it later',
                                          prefixIcon: Icons.storefront_outlined,
                                          autofillHints: const [
                                            AutofillHints.organizationName,
                                          ],
                                          textInputAction: TextInputAction.done,
                                          onSubmitted: (_) => _register(),
                                        ),
                                        const SizedBox(height: 20),
                                        Consumer<AuthProvider>(
                                          builder: (context, auth, _) {
                                            return ShimmerButton(
                                              label: auth.isLoading
                                                  ? 'Creating Account…'
                                                  : 'Create Account',
                                              icon: auth.isLoading
                                                  ? null
                                                  : Icons.arrow_forward_rounded,
                                              trailingIcon: true,
                                              height: 50,
                                              onPressed: auth.isLoading
                                                  ? null
                                                  : _register,
                                            );
                                          },
                                        ),
                                        const SizedBox(height: 10),
                                        Wrap(
                                          alignment: WrapAlignment.center,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              'Already have an account? ',
                                              style: TextStyle(
                                                color: AppTheme.textSec(
                                                  context,
                                                ),
                                                fontSize: 13,
                                              ),
                                            ),
                                            TextButton(
                                              onPressed: _openLogin,
                                              style: TextButton.styleFrom(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 4,
                                                    ),
                                                minimumSize: const Size(0, 44),
                                              ),
                                              child: Text(
                                                'Sign in',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13,
                                                  color: AppTheme.primaryText(
                                                    context,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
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
}

class _PasswordStrengthIndicator extends StatelessWidget {
  final String password;

  const _PasswordStrengthIndicator({required this.password});

  @override
  Widget build(BuildContext context) {
    final strength = _getStrength(password);
    final label = strength == 0
        ? 'Too short'
        : strength == 1
        ? 'Weak'
        : strength == 2
        ? 'Medium'
        : 'Strong';
    final color = strength <= 1
        ? AppTheme.danger(context)
        : strength == 2
        ? AppTheme.warning(context)
        : AppTheme.success(context);

    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.radiusPill),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: strength / 3),
              duration: const Duration(milliseconds: 260),
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                backgroundColor: AppTheme.well(context),
                valueColor: AlwaysStoppedAnimation<Color>(color),
                minHeight: 4,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }

  int _getStrength(String pw) => passwordStrength(pw);
}

/// 0 too short, 1 weak, 2 medium, 3 strong.
///
/// Length counts most, because it is what makes a password hard to guess. A
/// long one without a capital letter used to be called weak, in red.
int passwordStrength(String password) {
  if (password.length < 6) return 0;
  final kinds = [
    RegExp('[a-z]'),
    RegExp('[A-Z]'),
    RegExp('[0-9]'),
    RegExp('[^a-zA-Z0-9]'),
  ].where(password.contains).length;
  // "aaaaaaaaaaaa" is long and still nothing.
  final different = password.split('').toSet().length;
  if (different < 4) return 1;
  if (password.length >= 12 && kinds >= 2) return 3;
  if (password.length >= 10 && kinds >= 3) return 3;
  if (password.length >= 8 && kinds >= 2) return 2;
  return password.length >= 12 ? 2 : 1;
}
