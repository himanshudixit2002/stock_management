import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/app_navigation.dart';
import '../../config/routes.dart';
import '../../config/shop_type_presets.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/glass_panel.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  ShopTypePreset? _selected;
  bool _seeding = false;
  bool _showFirstItem = false;

  Future<void> _markComplete() async {
    final user = context.read<AuthProvider>().currentUser;
    if (user != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarding_completed_${user.companyId}', true);
    }
  }

  Future<void> _finish() async {
    await _markComplete();
    if (mounted) {
      context.goAppRoute(AppRoutes.home);
    }
  }

  Future<void> _applyPreset(ShopTypePreset preset) async {
    if (_seeding) return;
    setState(() {
      _selected = preset;
      _seeding = true;
    });

    final settings = context.read<SettingsProvider>();
    final categories = context.read<CategoryProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final existingCategories = {
      for (final c in categories.categories) c.name.trim().toLowerCase(),
    };
    final failures = <String>[];

    Future<void> runStep(String label, Future<bool> Function() step) async {
      try {
        if (!await step()) failures.add(label);
      } catch (_) {
        failures.add(label);
      }
    }

    await runStep('shop type', () => settings.setShopType(preset.id));
    await runStep(
      'location',
      () => settings.addLocation(preset.defaultLocation),
    );
    for (final name in preset.categories) {
      if (existingCategories.contains(name.trim().toLowerCase())) continue;
      try {
        final created = await categories.addCategory(
          name,
          userId: user?.uid ?? '',
          userName: user?.name ?? '',
        );
        if (created == null) {
          failures.add('category "$name"');
        } else {
          existingCategories.add(name.trim().toLowerCase());
        }
      } catch (_) {
        failures.add('category "$name"');
      }
    }
    for (final unit in preset.units) {
      await runStep('unit "$unit"', () => settings.addUnit(unit));
    }
    for (final size in preset.sizes) {
      await runStep('size "$size"', () => settings.addSize(size));
    }

    if (!mounted) return;
    if (failures.isNotEmpty) {
      setState(() => _seeding = false);
      showErrorSnackBar(
        context,
        'Could not save some defaults (${failures.take(3).join(', ')}). '
        'Please retry or skip for now.',
      );
      return;
    }
    setState(() {
      _seeding = false;
      _showFirstItem = true;
    });
  }

  Future<void> _scanFirstItem() async {
    final code = await Navigator.pushNamed(
      context,
      AppRoutes.barcodeScanner,
      arguments: const BarcodeScannerArgs(captureOnly: true),
    );
    if (!mounted) return;
    if (code is String && code.trim().isNotEmpty) {
      await Navigator.pushNamed(
        context,
        AppRoutes.addProduct,
        arguments: code.trim(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: Responsive.formMaxWidth(context),
              ),
              child: _showFirstItem
                  ? _buildFirstItemStep()
                  : _buildShopTypeStep(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildShopTypeStep() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _seeding ? null : _finish,
              child: const Text('Skip for now'),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Pick your shop type',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'We will add starter categories, units, and a default location.',
            style: TextStyle(color: AppTheme.textSec(context)),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          Expanded(
            child: ListView.separated(
              itemCount: kShopTypePresets.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final preset = kShopTypePresets[index];
                final selected = _selected?.id == preset.id;
                return _ShopTypeCard(
                  preset: preset,
                  selected: selected,
                  enabled: !_seeding,
                  onTap: () => _applyPreset(preset),
                );
              },
            ),
          ),
          if (_seeding) ...[
            const SizedBox(height: 12),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
      ),
    );
  }

  Widget _buildFirstItemStep() {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (constraints.maxHeight - 32).clamp(0, double.infinity),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _finish,
                      child: const Text('Skip for now'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Icon(
                    Icons.inventory_2_rounded,
                    size: 48,
                    color: AppTheme.primary(context),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Add your first item',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _selected == null
                        ? 'Scan a barcode, import a spreadsheet, or add one item by hand.'
                        : '${_selected!.label} defaults are ready. Add the first item to start billing.',
                    style: TextStyle(color: AppTheme.textSec(context)),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  _FirstItemAction(
                    icon: Icons.qr_code_scanner_rounded,
                    label: 'Scan Barcode',
                    subtitle: 'Use the camera or type a code',
                    onTap: _scanFirstItem,
                  ),
                  const SizedBox(height: 10),
                  _FirstItemAction(
                    icon: Icons.upload_file_outlined,
                    label: 'Import Excel',
                    subtitle: 'Bring in your existing item list',
                    onTap: () =>
                        Navigator.pushNamed(context, AppRoutes.excelImport),
                  ),
                  const SizedBox(height: 10),
                  _FirstItemAction(
                    icon: Icons.edit_outlined,
                    label: 'Manual',
                    subtitle: 'Type the item name, price, and stock',
                    onTap: () =>
                        Navigator.pushNamed(context, AppRoutes.addProduct),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: ElevatedButton(
                  onPressed: _finish,
                  child: const Text('Go to Dashboard'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShopTypeCard extends StatelessWidget {
  final ShopTypePreset preset;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _ShopTypeCard({
    required this.preset,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.primary(context);
    return GlassPanel(
      borderRadius: 16,
      useContentVariant: true,
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppTheme.tint(context, accent),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(preset.icon, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        preset.label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        preset.subtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.chevron_right_rounded,
                  color: selected ? accent : AppTheme.iconMute(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FirstItemAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;

  const _FirstItemAction({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      borderRadius: 14,
      useContentVariant: true,
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          onTap: onTap,
          leading: Icon(icon, color: AppTheme.primary(context)),
          title: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
        ),
      ),
    );
  }
}
