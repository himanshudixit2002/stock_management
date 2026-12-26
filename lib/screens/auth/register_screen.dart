import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/platform_config_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/platform_news_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../utils/signup_defaults.dart';
import '../../utils/validators.dart';
import '../../widgets/animations.dart';
import '../../widgets/neumorphic.dart';
import '../../widgets/promo_banner.dart';
import '../closed/closed_screen.dart' show ReachSupport;
import 'widgets/auth_frame.dart';
import 'widgets/shop_front.dart';

/// Where the website leaves the shop name somebody typed on its first page
/// (seo/shop.mjs), so nobody is asked for it twice.
const kPendingShopNameKey = 'pending_shop_name';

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
  void initState() {
    super.initState();
    _fillNameFromWebsite();
  }

  Future<void> _fillNameFromWebsite() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(kPendingShopNameKey)?.trim() ?? '';
    if (!mounted || name.isEmpty || _companyNameController.text.isNotEmpty) {
      return;
    }
    _companyNameController.text = name;
  }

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
      SharedPreferences.getInstance().then(
        (prefs) => prefs.remove(kPendingShopNameKey),
      );
      // No message here: the next page starts with the road to the open shop,
      // and a message lay over the button of that page for four seconds.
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

  void _openWithKey() {
    context.read<AuthProvider>().clearError();
    Navigator.pushReplacementNamed(context, AppRoutes.openWithKey);
  }

  void _openLogin() {
    context.read<AuthProvider>().clearError();
    Navigator.pushReplacementNamed(context, AppRoutes.login);
  }

  /// Nobody new is taken now. Whoever has an account, or a key, still gets in.
  Widget _closed(BuildContext context, PlatformConfig config) => AuthFrame(
    onBack: () => Navigator.pop(context),
    scene: const ShopFront(name: '', eyesShut: true),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          header: true,
          child: Text(
            'No new shops now',
            style: AppTheme.display(30, color: AppTheme.textPri(context)),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          config.signupsNote.isNotEmpty
              ? config.signupsNote
              : 'We take no new shops at the moment. Write to us, and we tell '
                    'you when it goes on.',
          style: TextStyle(
            fontSize: 15.5,
            height: 1.45,
            color: AppTheme.textSec(context),
          ),
        ),
        const SizedBox(height: 20),
        const ReachSupport(about: 'I want to open a shop'),
        const SizedBox(height: 20),
        AuthSwitch(
          question: 'Already have a shop here?',
          action: 'Sign in',
          onPressed: _openLogin,
        ),
        AuthSwitch(
          question: 'You work in a shop?',
          action: 'Use your key',
          onPressed: _openWithKey,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final platform = context.watch<PlatformNewsProvider?>()?.config;
    if (platform != null && !platform.signupsOpen) {
      return _closed(context, platform);
    }
    final auth = context.watch<AuthProvider>();
    final short = AuthFrame.isShort(context);
    final gap = SizedBox(height: short ? 9 : 14);
    return AuthFrame(
      onBack: () => Navigator.pop(context),
      scene: ListenableBuilder(
        listenable: Listenable.merge([_companyNameController, _passwordFocus]),
        builder: (context, _) => ShopFront(
          name: _companyNameController.text,
          happy: _companyNameController.text.trim().isNotEmpty,
          eyesShut: _passwordFocus.hasFocus && !_showPassword,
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                container: true,
                header: true,
                child: Text(
                  'Open your shop',
                  style: AppTheme.display(30, color: AppTheme.textPri(context)),
                ),
              ),
              if (!short) ...[
                const SizedBox(height: 4),
                Text(
                  'An email and a password. That is all it takes.',
                  style: TextStyle(
                    fontSize: 15.5,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
              SizedBox(height: short ? 12 : 20),
              const PromoBanner(compact: true),
              AuthError(auth.errorMessage),
              NeumorphicTextField(
                controller: _companyNameController,
                label: 'Shop name (optional)',
                hint: 'Sharma Kirana',
                prefixIcon: Icons.storefront_outlined,
                autofillHints: const [AutofillHints.organizationName],
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _emailFocus.requestFocus(),
              ),
              gap,
              NeumorphicTextField(
                controller: _emailController,
                focusNode: _emailFocus,
                label: 'Email address',
                hint: 'you@shop.com',
                prefixIcon: Icons.mail_outline_rounded,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                validator: validateEmail,
                textInputAction: TextInputAction.next,
                onSubmitted: (_) => _passwordFocus.requestFocus(),
              ),
              gap,
              NeumorphicTextField(
                controller: _passwordController,
                focusNode: _passwordFocus,
                label: 'Password',
                hint: 'At least 6 characters',
                prefixIcon: Icons.lock_outline_rounded,
                obscureText: !_showPassword,
                autofillHints: const [AutofillHints.newPassword],
                suffix: PasswordEye(
                  shown: _showPassword,
                  onPressed: () =>
                      setState(() => _showPassword = !_showPassword),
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
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _register(),
              ),
              // Its room is always there. Appearing while somebody types, it
              // pushed the button away from under their thumb.
              SizedBox(
                height: 28,
                child: ListenableBuilder(
                  listenable: _passwordController,
                  builder: (context, _) => _passwordController.text.isEmpty
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: _PasswordStrengthIndicator(
                            password: _passwordController.text,
                          ),
                        ),
                ),
              ),
              if (!short) const SizedBox(height: 6),
              ShimmerButton(
                label: auth.isLoading ? 'Opening your shop…' : 'Open my shop',
                onPressed: auth.isLoading ? null : _register,
              ),
              const SizedBox(height: 10),
              AuthSwitch(
                question: 'Already have a shop here?',
                action: 'Sign in',
                onPressed: _openLogin,
              ),
              // Helpers opened a shop of their own here, and never got into the
              // one they work in.
              AuthSwitch(
                question: 'You work in a shop?',
                action: 'Use your key',
                onPressed: _openWithKey,
              ),
            ],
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
