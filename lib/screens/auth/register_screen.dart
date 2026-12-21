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
  final _nameController = TextEditingController();
  final _companyNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final _phoneFocus = FocusNode();
  final _nameFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _confirmFocus = FocusNode();
  bool _showPassword = false;
  bool _showConfirmPassword = false;
  bool _didAttemptSubmit = false;

  late final Listenable _passwordMatchListenable = Listenable.merge([
    _passwordController,
    _confirmPasswordController,
  ]);

  @override
  void dispose() {
    _nameController.dispose();
    _companyNameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _phoneFocus.dispose();
    _nameFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    setState(() => _didAttemptSubmit = true);
    if (!_formKey.currentState!.validate()) return;

    final authProvider = context.read<AuthProvider>();
    final success = await authProvider.register(
      name: _nameController.text.trim(),
      email: _emailController.text.trim(),
      password: _passwordController.text,
      companyName: _companyNameController.text.trim(),
      phone: _phoneController.text.trim(),
    );

    if (success && mounted) {
      showSuccessSnackBar(context, 'Account created successfully!');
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
    final isTwoCol = screenW >= 820;
    final hPad = Responsive.horizontalPadding(context);
    final isDark = AppTheme.isDark(context);

    final businessSection = _buildBusinessFields();
    final accountSection = _buildAccountFields();

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: AppTheme.bg(context),
        body: Container(
          decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
          child: SafeArea(
            child: Column(
              children: [
                // Unified header bar matching Landing & Login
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
                              maxWidth: isTwoCol ? 840 : 460,
                            ),
                            child: FadeSlideIn(
                              child: Container(
                                padding: EdgeInsets.fromLTRB(
                                  isTwoCol ? 32 : 20,
                                  isTwoCol ? 26 : 20,
                                  isTwoCol ? 32 : 20,
                                  isTwoCol ? 24 : 18,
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
                                        if (isTwoCol)
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              const NeumorphicEmblem(
                                                outerSize: 48,
                                                innerSize: 38,
                                                circular: false,
                                                darkCore: true,
                                                child: BrandLogo(size: 30),
                                              ),
                                              const SizedBox(width: 12),
                                              Flexible(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      'Create Account',
                                                      style: TextStyle(
                                                        fontSize: 22,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: AppTheme.textPri(
                                                          context,
                                                        ),
                                                        letterSpacing: -0.5,
                                                      ),
                                                    ),
                                                    Text(
                                                      'Set up your workspace in under a minute. All fields are required.',
                                                      style: TextStyle(
                                                        fontSize: 13,
                                                        color: AppTheme.textTer(
                                                          context,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          )
                                        else ...[
                                          const Center(
                                            child: ScaleFadeIn(
                                              child: NeumorphicEmblem(
                                                outerSize: 64,
                                                innerSize: 52,
                                                circular: false,
                                                darkCore: true,
                                                child: BrandLogo(size: 40),
                                              ),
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
                                            'All fields are required.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: AppTheme.textTer(context),
                                            ),
                                          ),
                                        ],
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
                                        if (isTwoCol)
                                          Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Expanded(
                                                child: Container(
                                                  padding: const EdgeInsets.all(
                                                    18,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: AppTheme.bg(
                                                      context,
                                                    ).withValues(alpha: 0.55),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          AppTheme.radiusLG,
                                                        ),
                                                    border: Border.all(
                                                      color: AppTheme.dividerC(
                                                        context,
                                                      ),
                                                    ),
                                                  ),
                                                  child: businessSection,
                                                ),
                                              ),
                                              const SizedBox(width: 18),
                                              Expanded(
                                                child: Container(
                                                  padding: const EdgeInsets.all(
                                                    18,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: AppTheme.bg(
                                                      context,
                                                    ).withValues(alpha: 0.55),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          AppTheme.radiusLG,
                                                        ),
                                                    border: Border.all(
                                                      color: AppTheme.dividerC(
                                                        context,
                                                      ),
                                                    ),
                                                  ),
                                                  child: accountSection,
                                                ),
                                              ),
                                            ],
                                          )
                                        else ...[
                                          businessSection,
                                          const SizedBox(height: 20),
                                          accountSection,
                                        ],
                                        const SizedBox(height: 20),
                                        Center(
                                          child: ConstrainedBox(
                                            constraints: BoxConstraints(
                                              maxWidth: isTwoCol
                                                  ? 340
                                                  : double.infinity,
                                            ),
                                            child: Consumer<AuthProvider>(
                                              builder: (context, auth, _) {
                                                return ShimmerButton(
                                                  label: auth.isLoading
                                                      ? 'Creating Account…'
                                                      : 'Create Account',
                                                  icon: auth.isLoading
                                                      ? null
                                                      : Icons
                                                            .arrow_forward_rounded,
                                                  trailingIcon: true,
                                                  height: 50,
                                                  onPressed: auth.isLoading
                                                      ? null
                                                      : _register,
                                                );
                                              },
                                            ),
                                          ),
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

  Widget _buildBusinessFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _GroupHeading(
          icon: Icons.business_outlined,
          title: 'Business Details',
        ),
        const SizedBox(height: 12),
        NeumorphicTextField(
          controller: _companyNameController,
          label: 'Company / Business name',
          hint: 'e.g. Acme Distributors',
          prefixIcon: Icons.storefront_outlined,
          autofillHints: const [AutofillHints.organizationName],
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return 'Company name is required';
            }
            return null;
          },
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _phoneFocus.requestFocus(),
        ),
        const SizedBox(height: 12),
        NeumorphicTextField(
          controller: _phoneController,
          focusNode: _phoneFocus,
          label: 'Phone number',
          hint: '+91 98765 43210',
          prefixIcon: Icons.phone_outlined,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return 'Phone number is required';
            }
            final digits = value.replaceAll(RegExp(r'[^\d+]'), '');
            if (digits.length < 10) {
              return 'Enter at least 10 digits';
            }
            return null;
          },
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _nameFocus.requestFocus(),
        ),
        const SizedBox(height: 12),
        NeumorphicTextField(
          controller: _nameController,
          focusNode: _nameFocus,
          label: 'Full name',
          hint: 'e.g. Priya Sharma',
          prefixIcon: Icons.badge_outlined,
          autofillHints: const [AutofillHints.name],
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return 'Full name is required';
            }
            return null;
          },
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _emailFocus.requestFocus(),
        ),
      ],
    );
  }

  Widget _buildAccountFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _GroupHeading(
          icon: Icons.lock_outline_rounded,
          title: 'Account Credentials',
        ),
        const SizedBox(height: 12),
        NeumorphicTextField(
          controller: _emailController,
          focusNode: _emailFocus,
          label: 'Email address',
          hint: 'you@company.com',
          prefixIcon: Icons.mail_outline_rounded,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          validator: validateEmail,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _passwordFocus.requestFocus(),
        ),
        const SizedBox(height: 12),
        NeumorphicTextField(
          controller: _passwordController,
          focusNode: _passwordFocus,
          label: 'Password',
          hint: 'At least 6 characters',
          prefixIcon: Icons.lock_outline_rounded,
          obscureText: !_showPassword,
          autofillHints: const [AutofillHints.newPassword],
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
              return 'Password is required';
            }
            if (value.length < 6) {
              return 'Use at least 6 characters';
            }
            return null;
          },
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _confirmFocus.requestFocus(),
        ),
        ListenableBuilder(
          listenable: _passwordController,
          builder: (context, _) {
            if (_passwordController.text.isEmpty) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: _PasswordStrengthIndicator(
                password: _passwordController.text,
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        NeumorphicTextField(
          controller: _confirmPasswordController,
          focusNode: _confirmFocus,
          label: 'Confirm password',
          hint: 'Re-enter your password',
          prefixIcon: Icons.lock_outline_rounded,
          obscureText: !_showConfirmPassword,
          suffix: IconButton(
            tooltip: _showConfirmPassword ? 'Hide password' : 'Show password',
            icon: Icon(
              _showConfirmPassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 19,
              color: AppTheme.textTer(context),
            ),
            onPressed: () {
              setState(() => _showConfirmPassword = !_showConfirmPassword);
            },
          ),
          validator: (value) {
            if (value == null || value.isEmpty) {
              return 'Please confirm your password';
            }
            if (value != _passwordController.text) {
              return 'Passwords do not match';
            }
            return null;
          },
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _register(),
        ),
        ListenableBuilder(
          listenable: _passwordMatchListenable,
          builder: (context, _) {
            if (_confirmPasswordController.text.isEmpty) {
              return const SizedBox.shrink();
            }
            final matches =
                _confirmPasswordController.text == _passwordController.text;
            final color = matches
                ? AppTheme.success(context)
                : AppTheme.danger(context);
            return Padding(
              padding: const EdgeInsets.only(left: 4, top: 8),
              child: Row(
                children: [
                  Icon(
                    matches ? Icons.check_circle_rounded : Icons.cancel_rounded,
                    size: 15,
                    color: color,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    matches ? 'Passwords match' : 'Passwords do not match',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _GroupHeading extends StatelessWidget {
  final IconData icon;
  final String title;

  const _GroupHeading({required this.icon, required this.title});

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.primary(context);
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: AppTheme.primaryTint(context),
            borderRadius: BorderRadius.circular(AppTheme.radiusXS + 2),
          ),
          alignment: Alignment.center,
          child: Icon(icon, color: accent, size: 16),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPri(context),
          ),
        ),
      ],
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

  int _getStrength(String pw) {
    if (pw.length < 6) return 0;
    int score = 1;
    final hasUpper = pw.contains(RegExp(r'[A-Z]'));
    final hasLower = pw.contains(RegExp(r'[a-z]'));
    final hasDigit = pw.contains(RegExp(r'[0-9]'));
    final hasSpecial = pw.contains(RegExp(r'[!@#\$%^&*(),.?":{}|<>]'));

    if (pw.length >= 8 && hasUpper && hasLower) score = 2;
    if (pw.length >= 8 && hasUpper && hasLower && hasDigit && hasSpecial) {
      score = 3;
    }
    return score;
  }
}
