import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppTheme {
  /// Every text style names the bundled font. A style without a family
  /// falls back to the platform default, which on web is Roboto fetched from
  /// fonts.gstatic.com: button labels, tabs and app-bar titles rendered in a
  /// second typeface, and rendered blank when that download was blocked or
  /// the app was opened offline.
  static const String _fontFamily = fontFamily;

  /// The bundled typeface. Needed by hand only where a widget uses a style it
  /// is given as-is instead of merging it with the theme (NavigationRail
  /// labels): without it those fall back to a font fetched from the network.
  static const String fontFamily = 'Inter';

  /// Tabular lining figures so KPI numbers, invoice totals, and ledger columns
  /// align vertically and never jitter while animating.
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  /// System bar styling for the app's edge-to-edge layout.
  ///
  /// Sets icon brightness only, never bar colours, for two reasons. Android 15
  /// deprecated `Window.setStatusBarColor` and `setNavigationBarColor` and
  /// ignores both under edge-to-edge, so passing them earns a Play Console
  /// warning for no effect. And Flutter's own [SystemUiOverlayStyle.light] and
  /// [SystemUiOverlayStyle.dark] presets carry an opaque black
  /// `systemNavigationBarColor`, which painted a black gesture bar on any
  /// screen that used them while the rest of the app stayed transparent.
  ///
  /// Leaving the colours null means Flutter's platform channel skips those
  /// calls entirely rather than passing a transparent value through them.
  static SystemUiOverlayStyle systemBars(bool isDark) => SystemUiOverlayStyle(
    statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
    statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
    systemNavigationBarIconBrightness: isDark
        ? Brightness.light
        : Brightness.dark,
  );

  /// Fallback currency symbol only. The company's configured symbol lives in
  /// [BillingSettingsProvider]; read it through `Money` (lib/utils/currency.dart)
  /// so a company that switched currency sees it on every screen, not just
  /// billing documents.
  static const String currencySymbol = '₹';

  // ---------------------------------------------------------------------------
  // Palette — porcelain slate & precision electric cyan (logo-synced)
  //
  // Matches assets/images/logo.png (slate steel, obsidian core, electric cyan
  // swoosh) while keeping the soft machined elevation and tactile inset wells.
  // Every light/dark pair clears WCAG AA in test/config/theme_tokens_test.dart.
  // ---------------------------------------------------------------------------

  static const Color primaryColor = Color(
    0xFF0E7490,
  ); // precision cyan 700 (5.36:1 w/ white)
  static const Color primaryLight = Color(
    0xFF22D3EE,
  ); // logo electric cyan (10.63:1 w/ darkBg)
  static const Color primaryDark = Color(
    0xFF0C5E75,
  ); // deep cyan ink (5.87-7.31:1 on light clay)
  static const Color accentColor = Color(0xFF0284C7); // steel sky blue
  static const Color _coralGlowLight = Color(
    0xFF0284C7,
  ); // active accent dot / theme indicator
  static const Color _coralGlowDark = Color(0xFF22D3EE);
  static const Color successColor = Color(0xFF047857);
  static const Color warningColor = Color(
    0xFFA15107,
  ); // 4.87:1 on bg, 5.68:1 on card
  static const Color dangerColor = Color(0xFFB91C1C);
  static const Color infoColor = Color(0xFF1D4ED8);

  // Dark counterparts — lifted for crisp readability on #0B0F14.
  static const Color _primaryDarkMode = Color(0xFF22D3EE);
  static const Color _accentDarkMode = Color(0xFF38BDF8);
  static const Color _successDarkMode = Color(0xFF34D399);
  static const Color _warningDarkMode = Color(0xFFFBBF24);
  static const Color _dangerDarkMode = Color(0xFFF87171);
  static const Color _infoDarkMode = Color(0xFF60A5FA);
  static const Color _indigoDarkMode = Color(0xFF818CF8);
  static const Color _violetDarkMode = Color(0xFFA78BFA);

  /// Tinted fill behind an icon or chip in the brand colour.
  static const Color primaryTintLight = Color(0xFFE0F2F7);

  // Neutrals — crisp architectural porcelain & cool slate mist.
  static const Color backgroundColor = Color(0xFFE9EEF3);
  static const Color surfaceColor = Color(0xFFF4F7FA);
  static const Color _cardLight = Color(0xFFFFFFFF);
  static const Color _wellLight = Color(0xFFE1E7EF);
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF334155);
  static const Color textTertiary = Color(0xFF526071);
  static const Color textMuted = Color(0xFF64748B);
  static const Color iconMuted = Color(0xFF64748B);
  static const Color emptyStateIcon = Color(0xFFCBD5E1);
  static const Color dividerColor = Color(0xFFD5DDE7);
  static const Color dividerStrong = Color(0xFFBFCBD9);

  // Section accent extras (cool steel-tuned to stay harmonious with cyan)
  static const Color violetColor = Color(0xFF6D28D9);
  static const Color pinkColor = Color(0xFFBE185D);
  static const Color cyanColor = Color(0xFF0891B2);
  static const Color indigoColor = Color(0xFF4338CA);

  // Stock level colors
  static const Color stockGood = Color(0xFF047857);
  static const Color stockLow = Color(0xFFA15107);
  static const Color stockOut = Color(0xFFB91C1C);

  /// A categorical ramp ordered so adjacent slices alternate hue clearly.
  static const List<Color> chartRampLight = [
    Color(0xFF0E7490),
    Color(0xFFA15107),
    Color(0xFF047857),
    Color(0xFFBE185D),
    Color(0xFF4338CA),
    Color(0xFFB91C1C),
    Color(0xFF0284C7),
    Color(0xFF6D28D9),
    Color(0xFF0F766E),
    Color(0xFF1D4ED8),
    Color(0xFF0891B2),
    Color(0xFF475569),
  ];

  static const List<Color> chartRampDark = [
    Color(0xFF22D3EE),
    Color(0xFFFBBF24),
    Color(0xFF34D399),
    Color(0xFFF472B6),
    Color(0xFF818CF8),
    Color(0xFFF87171),
    Color(0xFF38BDF8),
    Color(0xFFA78BFA),
    Color(0xFF2DD4BF),
    Color(0xFF60A5FA),
    Color(0xFF4ADE80),
    Color(0xFF94A3B8),
  ];

  static List<Color> chartRamp(BuildContext context) =>
      isDark(context) ? chartRampDark : chartRampLight;

  /// Foreground color for text/icons drawn on top of the brand gradient.
  static const Color onGradient = Color(0xFFFFFFFF);

  /// Muted variant of [onGradient] for secondary text on the gradient.
  static const Color onGradientMuted = Color(0xE6FFFFFF);

  /// Foreground for text/icons drawn on a warning fill: white on deep amber
  /// in light mode, near-black on lifted gold in dark mode (12.58:1).
  static Color onWarning(BuildContext context) =>
      isDark(context) ? const Color(0xDD000000) : Colors.white;

  // Spacing scale.
  static const double spacingXS = 4;
  static const double spacingSM = 8;
  static const double spacingMD = 12;
  static const double spacingLG = 16;
  static const double spacingXL = 24;
  static const double spacingXXL = 32;

  /// Corner radius scale — crisp high-tech machined geometry.
  static const double radiusXS = 6;
  static const double radiusSM = 10;
  static const double radiusMD = 14;
  static const double radiusLG = 18;
  static const double radiusXL = 24;
  static const double radiusCardXL = 26;
  static const double radiusPill = 999;

  // Input field colors (machined cool concave wells)
  static const Color inputFillColor = Color(0xFFE1E7EF);
  static const Color inputBorderColor = Color(0xFFCFD8E3);

  // Dark-mode neutrals — carbon obsidian slate (strictly bg < surface < card).
  static const Color _darkBg = Color(0xFF0B0F14);
  static const Color _darkSurface = Color(0xFF121922);
  static const Color _darkCard = Color(0xFF1A232E);
  static const Color _darkWell = Color(0xFF080B0F);
  static const Color _darkText = Color(0xFFF1F5F9);
  static const Color _darkTextSec = Color(0xFFCBD5E1);
  static const Color _darkTextTer = Color(0xFF94A3B8);
  static const Color _darkMuted = Color(0xFF64748B);
  static const Color _darkDivider = Color(0xFF1F2B38);
  static const Color _darkDividerStrong = Color(0xFF2D3C4E);
  static const Color _darkInputFill = Color(0xFF0E141C);

  // Context-aware color getters (automatically pick light/dark)
  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color bg(BuildContext context) =>
      isDark(context) ? _darkBg : backgroundColor;

  static Color surface(BuildContext context) =>
      isDark(context) ? _darkSurface : surfaceColor;

  static Color card(BuildContext context) =>
      isDark(context) ? _darkCard : _cardLight;

  static Color well(BuildContext context) =>
      isDark(context) ? _darkWell : _wellLight;

  static Color coralGlow(BuildContext context) =>
      isDark(context) ? _coralGlowDark : _coralGlowLight;

  static Color textPri(BuildContext context) =>
      isDark(context) ? _darkText : textPrimary;

  static Color textSec(BuildContext context) =>
      isDark(context) ? _darkTextSec : textSecondary;

  static Color textTer(BuildContext context) =>
      isDark(context) ? _darkTextTer : textTertiary;

  static Color dividerC(BuildContext context) =>
      isDark(context) ? _darkDivider : dividerColor;

  static Color inputFill(BuildContext context) =>
      isDark(context) ? _darkInputFill : inputFillColor;

  static Color inputBorder(BuildContext context) =>
      isDark(context) ? _darkDividerStrong : inputBorderColor;

  static Color dividerStrongC(BuildContext context) =>
      isDark(context) ? _darkDividerStrong : dividerStrong;

  static Color emptyIcon(BuildContext context) =>
      isDark(context) ? _darkDividerStrong : emptyStateIcon;

  static Color iconMute(BuildContext context) =>
      isDark(context) ? _darkMuted : iconMuted;

  static Color textMute(BuildContext context) =>
      isDark(context) ? _darkMuted : textMuted;

  static Color onPrimary(BuildContext context) => Colors.white;

  // Semantic colours, theme-aware.
  static Color primary(BuildContext context) =>
      isDark(context) ? _primaryDarkMode : primaryColor;

  /// Accessible cyan ink for body/link text on porcelain/slate surfaces.
  static Color primaryText(BuildContext context) =>
      isDark(context) ? _primaryDarkMode : primaryDark;

  static Color accent(BuildContext context) =>
      isDark(context) ? _accentDarkMode : accentColor;

  static Color success(BuildContext context) =>
      isDark(context) ? _successDarkMode : successColor;

  static Color warning(BuildContext context) =>
      isDark(context) ? _warningDarkMode : warningColor;

  static Color danger(BuildContext context) =>
      isDark(context) ? _dangerDarkMode : dangerColor;

  static Color info(BuildContext context) =>
      isDark(context) ? _infoDarkMode : infoColor;

  static Color indigo(BuildContext context) =>
      isDark(context) ? _indigoDarkMode : indigoColor;

  static Color violet(BuildContext context) =>
      isDark(context) ? _violetDarkMode : violetColor;

  static const Color _pinkDarkMode = Color(0xFFF472B6);
  static const Color _cyanDarkMode = Color(0xFF22D3EE);

  /// Maps bare light-mode accent constants (used inside const catalog tables)
  /// to their high-contrast dark counterparts when rendered in dark mode.
  static Color adaptiveAccent(BuildContext context, Color color) {
    if (!isDark(context)) return color;
    if (color == primaryColor || color == primaryDark) return _primaryDarkMode;
    if (color == accentColor) return _accentDarkMode;
    if (color == successColor) return _successDarkMode;
    if (color == warningColor) return _warningDarkMode;
    if (color == dangerColor) return _dangerDarkMode;
    if (color == infoColor) return _infoDarkMode;
    if (color == indigoColor) return _indigoDarkMode;
    if (color == violetColor) return _violetDarkMode;
    if (color == pinkColor) return _pinkDarkMode;
    if (color == cyanColor) return _cyanDarkMode;
    return color;
  }

  /// Theme-aware stock status color so badges stay readable on dark cards.
  static Color stockColorFor(
    BuildContext context,
    int quantity, {
    int threshold = 10,
  }) {
    if (quantity <= 0) return danger(context);
    if (quantity <= threshold) return warning(context);
    return success(context);
  }

  /// A low-alpha fill of [color] for icon chips and tinted rows.
  static Color tint(BuildContext context, Color color) =>
      color.withValues(alpha: isDark(context) ? 0.16 : 0.10);

  static Color primaryTint(BuildContext context) => isDark(context)
      ? _primaryDarkMode.withValues(alpha: 0.14)
      : primaryTintLight;

  /// Background for a hovered row on web.
  static Color hoverTint(BuildContext context) =>
      primary(context).withValues(alpha: isDark(context) ? 0.10 : 0.05);

  /// Elevation as crisp machined shadows in light mode and nothing in dark
  /// (preserving the theme_tokens contract; dark surfaces separate via
  /// tonal steps `bg < surface < card` plus specular rim borders).
  static List<BoxShadow> shadowFor(BuildContext context, {int level = 1}) {
    if (isDark(context)) return const [];
    return switch (level) {
      0 => const [],
      1 => cardShadow,
      2 => softShadow,
      _ => neuLightLevel3,
    };
  }

  /// Crisp machined dual-shadow elevation for hero cards, toggles, and raised
  /// controls (clean cool slate ambient shadow — zero muddy taupe smudge).
  static List<BoxShadow> neuShadow(BuildContext context, {int level = 1}) {
    if (isDark(context)) {
      return switch (level) {
        0 => const [],
        1 => neuDarkLevel1,
        2 => neuDarkLevel2,
        _ => neuDarkLevel3,
      };
    }
    return switch (level) {
      0 => const [],
      1 => cardShadow,
      2 => softShadow,
      _ => neuLightLevel3,
    };
  }

  static const List<BoxShadow> neuLightLevel3 = [
    BoxShadow(color: Color(0xD9FFFFFF), blurRadius: 16, offset: Offset(-6, -6)),
    BoxShadow(color: Color(0x1F0F172A), blurRadius: 28, offset: Offset(0, 14)),
    BoxShadow(color: Color(0x120F172A), blurRadius: 8, offset: Offset(0, 3)),
  ];

  static const List<BoxShadow> neuDarkLevel1 = [
    BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 4)),
  ];

  static const List<BoxShadow> neuDarkLevel2 = [
    BoxShadow(color: Color(0x80000000), blurRadius: 16, offset: Offset(0, 6)),
    BoxShadow(color: Color(0x1422D3EE), blurRadius: 12, offset: Offset(0, 0)),
  ];

  static const List<BoxShadow> neuDarkLevel3 = [
    BoxShadow(color: Color(0xA6000000), blurRadius: 30, offset: Offset(0, 14)),
    BoxShadow(color: Color(0x1822D3EE), blurRadius: 24, offset: Offset(0, 0)),
  ];

  static LinearGradient scaffoldGrad(BuildContext context) => isDark(context)
      ? const LinearGradient(
          colors: [Color(0xFF0D131A), Color(0xFF0B0F14), Color(0xFF090C10)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        )
      : scaffoldGradient;

  // Machined surface tokens (opaque, zero BackdropFilter)
  static Color glassSurface(BuildContext context) =>
      isDark(context) ? _darkSurface : surfaceColor;

  static Color glassBorder(BuildContext context) =>
      isDark(context) ? const Color(0xFF233040) : const Color(0xFFDCE4EE);

  static Color glassContent(BuildContext context) =>
      isDark(context) ? _darkCard : _cardLight;

  static Color glassBorderCont(BuildContext context) =>
      isDark(context) ? const Color(0xFF233040) : const Color(0xFFDDE5EE);

  // Legacy token aliases
  static Color get glassSurfaceLight => surfaceColor.withValues(alpha: 0.90);
  static Color get glassBorderLight => const Color(0xFFDCE4EE);
  static Color get glassOverlay => surfaceColor.withValues(alpha: 0.65);
  static const double glassBlurSigma = 0;

  // Content-safe surface tokens
  static Color get glassSurfaceContent => _cardLight;
  static Color get glassBorderContent => const Color(0xFFDDE5EE);
  static Color get glassInputBackground => _wellLight;
  static Color get glassOverlaySubtle => surfaceColor.withValues(alpha: 0.5);

  // Gradients — deep carbon obsidian & electric cyan precision.
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [Color(0xFF0C5E75), Color(0xFF0E7490)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient successGradient = LinearGradient(
    colors: [Color(0xFF04684B), Color(0xFF047857)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient dangerGradient = LinearGradient(
    colors: [Color(0xFF991B1B), Color(0xFFB91C1C)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient indigoGradient = LinearGradient(
    colors: [Color(0xFF3730A3), Color(0xFF4338CA)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient warmGradient = LinearGradient(
    colors: [Color(0xFF0C5E75), Color(0xFF0284C7)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient warningGradient = LinearGradient(
    colors: [Color(0xFF92400E), Color(0xFFB45309)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient heroGradient = LinearGradient(
    colors: [Color(0xFF0F172A), Color(0xFF0C5E75), Color(0xFF0E7490)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient scaffoldGradient = LinearGradient(
    colors: [Color(0xFFEEF2F6), Color(0xFFE9EEF3), Color(0xFFE3E9F0)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Dark counterparts — deep ocean-carbon tones so white ink stays strong.
  static const LinearGradient _primaryGradientDark = LinearGradient(
    colors: [Color(0xFF0B4A5E), Color(0xFF0E7490)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient _heroGradientDark = LinearGradient(
    colors: [Color(0xFF0B121B), Color(0xFF0E3B4C), Color(0xFF0E7490)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient _successGradientDark = LinearGradient(
    colors: [Color(0xFF064E3B), Color(0xFF047857)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient _dangerGradientDark = LinearGradient(
    colors: [Color(0xFF7F1D1D), Color(0xFF991B1B)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient _warningGradientDark = LinearGradient(
    colors: [Color(0xFF78350F), Color(0xFF92400E)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static LinearGradient primaryGrad(BuildContext context) =>
      isDark(context) ? _primaryGradientDark : primaryGradient;

  static LinearGradient heroGrad(BuildContext context) =>
      isDark(context) ? _heroGradientDark : heroGradient;

  static LinearGradient successGrad(BuildContext context) =>
      isDark(context) ? _successGradientDark : successGradient;

  static LinearGradient dangerGrad(BuildContext context) =>
      isDark(context) ? _dangerGradientDark : dangerGradient;

  static LinearGradient warningGrad(BuildContext context) =>
      isDark(context) ? _warningGradientDark : warningGradient;

  // Shadow helpers — crisp cool slate lift, never muddy halos.
  static List<BoxShadow> get cardShadow => const [
    BoxShadow(color: Color(0xCCFFFFFF), blurRadius: 8, offset: Offset(-2, -2)),
    BoxShadow(color: Color(0x140F172A), blurRadius: 10, offset: Offset(0, 4)),
    BoxShadow(color: Color(0x0A0F172A), blurRadius: 2, offset: Offset(0, 1)),
  ];

  static List<BoxShadow> get softShadow => const [
    BoxShadow(color: Color(0xD9FFFFFF), blurRadius: 12, offset: Offset(-4, -4)),
    BoxShadow(color: Color(0x1A0F172A), blurRadius: 18, offset: Offset(0, 8)),
  ];

  static List<BoxShadow> coloredShadow(Color color) => [
    BoxShadow(
      color: color.withValues(alpha: 0.28),
      blurRadius: 16,
      offset: const Offset(0, 6),
    ),
    BoxShadow(
      color: color.withValues(alpha: 0.10),
      blurRadius: 4,
      offset: const Offset(0, 1),
    ),
  ];

  // Decoration helpers (rounded machined porcelain/slate cards)
  static BoxDecoration get cardDecoration => BoxDecoration(
    color: surfaceColor,
    borderRadius: BorderRadius.circular(radiusLG),
    boxShadow: cardShadow,
  );

  static BoxDecoration cardDeco(BuildContext context) => BoxDecoration(
    color: card(context),
    borderRadius: BorderRadius.circular(radiusLG),
    boxShadow: shadowFor(context, level: 1),
    border: isDark(context)
        ? Border.all(color: Colors.white.withValues(alpha: 0.06))
        : null,
  );

  static BoxDecoration get elevatedCardDecoration => BoxDecoration(
    color: surfaceColor,
    borderRadius: BorderRadius.circular(radiusLG),
    boxShadow: softShadow,
  );

  static BoxDecoration elevatedCardDeco(BuildContext context) => BoxDecoration(
    color: card(context),
    borderRadius: BorderRadius.circular(radiusLG),
    boxShadow: shadowFor(context, level: 2),
    border: isDark(context)
        ? Border.all(color: Colors.white.withValues(alpha: 0.06))
        : null,
  );

  static BoxDecoration glassDecoration({
    double borderRadius = 20,
    Border? border,
  }) => BoxDecoration(
    color: surfaceColor,
    borderRadius: BorderRadius.circular(borderRadius),
    border: border ?? Border.all(color: glassBorderLight, width: 1),
    boxShadow: cardShadow,
  );

  static BoxDecoration glassDeco(
    BuildContext context, {
    double borderRadius = 20,
    Border? border,
  }) => BoxDecoration(
    color: surface(context),
    borderRadius: BorderRadius.circular(borderRadius),
    border: border ?? Border.all(color: glassBorder(context), width: 1),
    boxShadow: shadowFor(context, level: 1),
  );

  static BoxDecoration glassContentDecoration({
    double borderRadius = 20,
    Border? border,
  }) => BoxDecoration(
    color: surfaceColor,
    borderRadius: BorderRadius.circular(borderRadius),
    border: border ?? Border.all(color: glassBorderContent, width: 1),
    boxShadow: cardShadow,
  );

  static BoxDecoration glassContentDeco(
    BuildContext context, {
    double borderRadius = 20,
    Border? border,
  }) => BoxDecoration(
    color: glassContent(context),
    borderRadius: BorderRadius.circular(borderRadius),
    border: border ?? Border.all(color: glassBorderCont(context), width: 1),
    boxShadow: shadowFor(context, level: 1),
  );

  static Color getStockColor(int quantity, {int threshold = 10}) {
    if (quantity <= 0) return stockOut;
    if (quantity <= threshold) return stockLow;
    return stockGood;
  }

  static String getStockLabel(int quantity, {int threshold = 10}) {
    if (quantity <= 0) return 'Out of Stock';
    if (quantity <= threshold) return 'Low Stock';
    return 'In Stock';
  }

  static IconData getStockIcon(int quantity, {int threshold = 10}) {
    if (quantity <= 0) return Icons.error_rounded;
    if (quantity <= threshold) return Icons.warning_amber_rounded;
    return Icons.check_circle_rounded;
  }

  /// Built once and reused.
  ///
  /// This was a getter, so every rebuild of the `Consumer<ThemeProvider>` that
  /// wraps `MaterialApp` constructed a brand-new [ThemeData] — including a
  /// `ColorScheme.fromSeed`, which runs the Material 3 HCT algorithm to derive
  /// thirteen tonal palettes. Both themes were rebuilt each time, on the
  /// startup path, for a value that never changes.
  /// The full type scale, in Inter.
  ///
  /// Every slot is defined on purpose. Six were previously left null
  /// (`displayLarge/Medium/Small`, `titleSmall`, `labelMedium/Small`) and fell
  /// back to the Material 3 baseline, which ignores these colours — so a
  /// `titleSmall` anywhere in the app rendered in the framework's default ink
  /// rather than the app's.
  ///
  /// Tracking is tuned for Inter specifically: it needs negative letter-spacing
  /// as sizes grow and slightly positive spacing at caption sizes to stay
  /// legible.
  static TextTheme _textTheme({
    required Color ink,
    required Color sec,
    required Color ter,
  }) => TextTheme(
    displayLarge: TextStyle(
      fontSize: 44,
      fontWeight: FontWeight.w700,
      color: ink,
      letterSpacing: -1.2,
      height: 1.1,
    ),
    displayMedium: TextStyle(
      fontSize: 36,
      fontWeight: FontWeight.w700,
      color: ink,
      letterSpacing: -0.9,
      height: 1.15,
    ),
    displaySmall: TextStyle(
      fontSize: 30,
      fontWeight: FontWeight.w700,
      color: ink,
      letterSpacing: -0.7,
      height: 1.2,
    ),
    headlineLarge: TextStyle(
      fontSize: 26,
      fontWeight: FontWeight.w700,
      color: ink,
      letterSpacing: -0.6,
      height: 1.25,
    ),
    headlineMedium: TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w700,
      color: ink,
      letterSpacing: -0.4,
      height: 1.3,
    ),
    headlineSmall: TextStyle(
      fontSize: 19,
      fontWeight: FontWeight.w600,
      color: ink,
      letterSpacing: -0.3,
      height: 1.3,
    ),
    titleLarge: TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      color: ink,
      letterSpacing: -0.2,
    ),
    titleMedium: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: ink,
      letterSpacing: -0.1,
    ),
    titleSmall: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: sec,
    ),
    bodyLarge: TextStyle(fontSize: 16, color: ink, height: 1.5),
    // Secondary, not tertiary, ink: any Text that sets no colour lands here,
    // and that includes invoice totals, party names and card titles across
    // the app, which were rendering in the lightest grey.
    bodyMedium: TextStyle(
      fontSize: 14,
      color: sec,
      height: 1.45,
      letterSpacing: -0.1,
    ),
    bodySmall: TextStyle(fontSize: 12, color: ter, height: 1.4),
    labelLarge: TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: ink,
      letterSpacing: 0.1,
    ),
    labelMedium: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: sec,
      letterSpacing: 0.2,
    ),
    labelSmall: TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      color: ter,
      letterSpacing: 0.4,
    ),
  );

  static final ThemeData lightTheme = _buildLightTheme();

  static ThemeData _buildLightTheme() {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primaryColor,
        brightness: Brightness.light,
        primary: primaryColor,
        secondary: accentColor,
        surface: surfaceColor,
        error: dangerColor,
      ),
      scaffoldBackgroundColor: backgroundColor,
      splashFactory: InkSparkle.splashFactory,

      appBarTheme: AppBarTheme(
        backgroundColor: backgroundColor,
        foregroundColor: textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        titleTextStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: textPrimary,
          letterSpacing: -0.4,
        ),
        iconTheme: const IconThemeData(color: textPrimary, size: 22),
      ),

      fontFamily: _fontFamily,
      textTheme: _textTheme(
        ink: textPrimary,
        sec: textSecondary,
        ter: textTertiary,
      ),

      // ---- Components that previously fell back to raw Material ----
      //
      // TextButton in particular is every dialog's Cancel action, and it was
      // rendering in the framework default rather than the app's ink.
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryColor,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSM),
          ),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMD),
          ),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: textSecondary,
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSM),
          ),
        ),
      ),

      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: textPrimary,
          borderRadius: BorderRadius.circular(radiusSM),
        ),
        textStyle: const TextStyle(
          fontFamily: _fontFamily,
          color: surfaceColor,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surfaceColor,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: surfaceColor,
        clipBehavior: Clip.antiAlias,
        constraints: const BoxConstraints(maxWidth: 560),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radiusXL)),
        ),
        // No global drag handle: SlideUpSheet draws its own, and enabling this
        // gave those sheets two.
      ),

      listTileTheme: ListTileThemeData(
        iconColor: textTertiary,
        textColor: textPrimary,
        titleTextStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: textPrimary,
          letterSpacing: -0.1,
        ),
        subtitleTextStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 13,
          color: textTertiary,
          height: 1.35,
        ),
        // Deliberately no `shape` or `minVerticalPadding`: several screens set
        // `dense`/`visualDensity` on their own tiles, and a global geometry
        // override fights them and changes row heights app-wide.
      ),

      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return textMuted;
          return Colors.white;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return dividerColor;
          return states.contains(WidgetState.selected)
              ? primaryColor
              : _wellLight;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return states.contains(WidgetState.disabled)
              ? dividerColor
              : textMuted;
        }),
      ),

      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return states.contains(WidgetState.selected)
                ? dividerStrong
                : Colors.transparent;
          }
          return states.contains(WidgetState.selected)
              ? primaryColor
              : Colors.transparent;
        }),
        checkColor: WidgetStateProperty.all(Colors.white),
        side: WidgetStateBorderSide.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.disabled)
                ? dividerStrong
                : textMuted,
            width: 1.5,
          ),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),

      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return dividerStrong;
          return states.contains(WidgetState.selected)
              ? primaryColor
              : textMuted;
        }),
      ),

      tabBarTheme: TabBarThemeData(
        labelColor: primaryColor,
        unselectedLabelColor: textTertiary,
        indicatorColor: primaryColor,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: Colors.transparent,
        labelStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primaryColor,
        linearTrackColor: dividerColor,
        circularTrackColor: Colors.transparent,
        linearMinHeight: 4,
      ),

      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: primaryColor.withValues(alpha: 0.14),
          selectedForegroundColor: primaryColor,
          foregroundColor: textTertiary,
          side: BorderSide(color: dividerColor),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSM),
          ),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      popupMenuTheme: PopupMenuThemeData(
        color: _cardLight,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          side: const BorderSide(color: dividerColor),
        ),
        textStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14,
          color: textPrimary,
        ),
      ),

      expansionTileTheme: ExpansionTileThemeData(
        iconColor: primaryColor,
        collapsedIconColor: textTertiary,
        textColor: textPrimary,
        collapsedTextColor: textPrimary,
        shape: const Border(),
        collapsedShape: const Border(),
      ),

      badgeTheme: BadgeThemeData(
        backgroundColor: dangerColor,
        textColor: Colors.white,
        textStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),

      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surfaceColor,
        indicatorColor: primaryColor.withValues(alpha: 0.14),
        selectedIconTheme: IconThemeData(color: primaryColor, size: 24),
        unselectedIconTheme: IconThemeData(color: textTertiary, size: 24),
        selectedLabelTextStyle: TextStyle(
          fontFamily: _fontFamily,
          color: primaryColor,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: _fontFamily,
          color: textTertiary,
          fontSize: 12,
        ),
      ),

      sliderTheme: SliderThemeData(
        activeTrackColor: primaryColor,
        inactiveTrackColor: dividerColor,
        thumbColor: primaryColor,
        overlayColor: primaryColor.withValues(alpha: 0.12),
      ),

      materialTapTargetSize: MaterialTapTargetSize.padded,

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          minimumSize: const Size(double.infinity, 52),
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMD),
          ),
          elevation: 0,
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          backgroundColor: _cardLight,
          minimumSize: const Size(double.infinity, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMD),
          ),
          side: const BorderSide(color: dividerStrong, width: 1.2),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFillColor,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
        errorMaxLines: 2,
        helperMaxLines: 2,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          borderSide: const BorderSide(color: dividerColor, width: 1),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          borderSide: const BorderSide(color: dividerColor, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          borderSide: const BorderSide(color: primaryColor, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          borderSide: const BorderSide(color: dangerColor, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          borderSide: const BorderSide(color: dangerColor, width: 1.8),
        ),
        labelStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14.5,
          color: textTertiary,
        ),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
          final color = states.contains(WidgetState.error)
              ? dangerColor
              : states.contains(WidgetState.focused)
              ? primaryDark
              : textSecondary;
          return TextStyle(
            fontFamily: _fontFamily,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: color,
          );
        }),
        hintStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14,
          color: textTertiary,
        ),
        errorStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: dangerColor,
        ),
        prefixIconColor: textTertiary,
        suffixIconColor: textTertiary,
      ),

      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLG),
        ),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        color: surfaceColor,
        surfaceTintColor: Colors.transparent,
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLG),
        ),
      ),

      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: surfaceColor,
        selectedItemColor: primaryColor,
        unselectedItemColor: textTertiary,
        selectedLabelStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
        selectedIconTheme: IconThemeData(size: 26),
        unselectedIconTheme: IconThemeData(size: 22),
        type: BottomNavigationBarType.fixed,
        elevation: 12,
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: _cardLight,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        actionsPadding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXL),
          side: const BorderSide(color: dividerColor),
        ),
        titleTextStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: textPrimary,
          letterSpacing: -0.2,
        ),
        contentTextStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14,
          color: textSecondary,
          height: 1.45,
        ),
      ),

      datePickerTheme: DatePickerThemeData(
        backgroundColor: _cardLight,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: primaryColor,
        headerForegroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXL),
          side: const BorderSide(color: dividerColor),
        ),
        todayForegroundColor: WidgetStateProperty.all(primaryColor),
        todayBorder: const BorderSide(color: primaryColor, width: 1.2),
        dayForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          if (states.contains(WidgetState.disabled)) return textMuted;
          return textPrimary;
        }),
        dayBackgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return primaryColor;
          return Colors.transparent;
        }),
        cancelButtonStyle: TextButton.styleFrom(foregroundColor: textSecondary),
        confirmButtonStyle: TextButton.styleFrom(
          foregroundColor: primaryDark,
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),

      timePickerTheme: TimePickerThemeData(
        backgroundColor: _cardLight,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXL),
          side: const BorderSide(color: dividerColor),
        ),
        dialHandColor: primaryColor,
        dialBackgroundColor: surfaceColor,
        hourMinuteColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primaryTintLight
              : surfaceColor,
        ),
        hourMinuteTextColor: WidgetStateColor.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? primaryDark : textPrimary,
        ),
      ),

      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStateProperty.all(_cardLight),
          surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusMD),
              side: const BorderSide(color: dividerColor),
            ),
          ),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: textPrimary,
        contentTextStyle: const TextStyle(
          fontFamily: _fontFamily,
          color: surfaceColor,
          fontSize: 14,
        ),
        actionTextColor: _primaryDarkMode,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMD),
        ),
      ),

      chipTheme: ChipThemeData(
        backgroundColor: _wellLight,
        selectedColor: primaryColor.withValues(alpha: 0.14),
        checkmarkColor: primaryDark,
        labelStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: textPrimary,
        ),
        secondaryLabelStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: primaryDark,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusPill),
        ),
        side: const BorderSide(color: dividerColor, width: 1),
      ),

      dividerTheme: const DividerThemeData(
        color: dividerColor,
        thickness: 1,
        space: 1,
      ),

      // Thin and only while scrolling. Phones never draw these; on desktop and
      // web a zero thickness left no cue at all that a page scrolled or where
      // you were in it.
      scrollbarTheme: const ScrollbarThemeData(
        thumbVisibility: WidgetStatePropertyAll(false),
        trackVisibility: WidgetStatePropertyAll(false),
        thickness: WidgetStatePropertyAll(6),
        radius: Radius.circular(3),
      ),

      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }

  /// Built once and reused — see [lightTheme].
  static final ThemeData darkTheme = _buildDarkTheme();

  static ThemeData _buildDarkTheme() {
    // Aliases of the class-level tokens rather than a second set of values.
    // These were previously independent literals on the old grey palette, so
    // the ThemeData and the AppTheme.*(context) helpers disagreed about what
    // "dark surface" meant.
    const darkBg = _darkBg;
    const darkSurface = _darkSurface;
    const darkCard = _darkCard;
    const darkText = _darkText;
    const darkTextSec = _darkTextSec;
    const darkTextTer = _darkTextTer;
    const darkTextSecondary = _darkTextTer;
    const darkDivider = _darkDivider;
    const darkDividerStrong = _darkDividerStrong;
    const darkInputFill = _darkInputFill;
    const darkHintText = _darkTextTer;

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primaryColor,
        brightness: Brightness.dark,
        primary: primaryLight,
        secondary: _accentDarkMode,
        surface: darkSurface,
        error: _dangerDarkMode,
      ),
      scaffoldBackgroundColor: darkBg,
      splashFactory: InkSparkle.splashFactory,

      appBarTheme: AppBarTheme(
        backgroundColor: darkBg,
        foregroundColor: darkText,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        titleTextStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: darkText,
          letterSpacing: -0.4,
        ),
        iconTheme: const IconThemeData(color: darkText, size: 22),
      ),

      fontFamily: _fontFamily,
      textTheme: _textTheme(
        ink: _darkText,
        sec: _darkTextSec,
        ter: _darkTextTer,
      ),

      // ---- Components that previously fell back to raw Material ----
      //
      // TextButton in particular is every dialog's Cancel action, and it was
      // rendering in the framework default rather than the app's ink.
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryLight,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSM),
          ),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryLight,
          foregroundColor: darkBg,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMD),
          ),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: darkTextSec,
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSM),
          ),
        ),
      ),

      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: darkCard,
          borderRadius: BorderRadius.circular(radiusSM),
          border: Border.all(color: darkDividerStrong),
        ),
        textStyle: const TextStyle(
          fontFamily: _fontFamily,
          color: darkText,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: darkSurface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: darkSurface,
        clipBehavior: Clip.antiAlias,
        constraints: const BoxConstraints(maxWidth: 560),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radiusXL)),
        ),
        // See the light theme — SlideUpSheet draws its own handle.
      ),

      listTileTheme: ListTileThemeData(
        iconColor: darkTextTer,
        textColor: darkText,
        titleTextStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: darkText,
          letterSpacing: -0.1,
        ),
        subtitleTextStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 13,
          color: darkTextTer,
          height: 1.35,
        ),
        // Deliberately no `shape` or `minVerticalPadding`: several screens set
        // `dense`/`visualDensity` on their own tiles, and a global geometry
        // override fights them and changes row heights app-wide.
      ),

      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return darkTextTer;
          return states.contains(WidgetState.selected) ? _darkBg : darkTextSec;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return darkDivider;
          return states.contains(WidgetState.selected)
              ? primaryLight
              : _darkWell;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return states.contains(WidgetState.disabled)
              ? darkDivider
              : darkDividerStrong;
        }),
      ),

      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return states.contains(WidgetState.selected)
                ? darkDividerStrong
                : Colors.transparent;
          }
          return states.contains(WidgetState.selected)
              ? primaryLight
              : Colors.transparent;
        }),
        checkColor: WidgetStateProperty.all(darkBg),
        side: WidgetStateBorderSide.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.disabled)
                ? darkDivider
                : darkTextTer,
            width: 1.5,
          ),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),

      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return darkDividerStrong;
          return states.contains(WidgetState.selected)
              ? primaryLight
              : darkTextTer;
        }),
      ),

      tabBarTheme: TabBarThemeData(
        labelColor: primaryLight,
        unselectedLabelColor: darkTextTer,
        indicatorColor: primaryLight,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: Colors.transparent,
        labelStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primaryLight,
        linearTrackColor: darkDivider,
        circularTrackColor: Colors.transparent,
        linearMinHeight: 4,
      ),

      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: primaryLight.withValues(alpha: 0.14),
          selectedForegroundColor: primaryLight,
          foregroundColor: darkTextTer,
          side: BorderSide(color: darkDividerStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSM),
          ),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      popupMenuTheme: PopupMenuThemeData(
        color: darkCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          side: BorderSide(color: darkDividerStrong),
        ),
        textStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14,
          color: darkText,
        ),
      ),

      expansionTileTheme: ExpansionTileThemeData(
        iconColor: primaryLight,
        collapsedIconColor: darkTextTer,
        textColor: darkText,
        collapsedTextColor: darkText,
        shape: const Border(),
        collapsedShape: const Border(),
      ),

      badgeTheme: BadgeThemeData(
        backgroundColor: _dangerDarkMode,
        textColor: darkBg,
        textStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),

      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: darkSurface,
        indicatorColor: primaryLight.withValues(alpha: 0.14),
        selectedIconTheme: IconThemeData(color: primaryLight, size: 24),
        unselectedIconTheme: IconThemeData(color: darkTextTer, size: 24),
        selectedLabelTextStyle: TextStyle(
          fontFamily: _fontFamily,
          color: primaryLight,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: _fontFamily,
          color: darkTextTer,
          fontSize: 12,
        ),
      ),

      sliderTheme: SliderThemeData(
        activeTrackColor: primaryLight,
        inactiveTrackColor: darkDivider,
        thumbColor: primaryLight,
        overlayColor: primaryLight.withValues(alpha: 0.12),
      ),

      materialTapTargetSize: MaterialTapTargetSize.padded,

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryLight,
          foregroundColor: darkBg,
          minimumSize: const Size(double.infinity, 52),
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMD),
          ),
          elevation: 0,
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: darkText,
          backgroundColor: darkCard,
          minimumSize: const Size(double.infinity, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMD),
          ),
          side: const BorderSide(color: darkDividerStrong, width: 1.2),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: darkInputFill,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
        errorMaxLines: 2,
        helperMaxLines: 2,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          borderSide: const BorderSide(color: darkDividerStrong, width: 1),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          borderSide: const BorderSide(color: darkDivider, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          borderSide: const BorderSide(color: primaryLight, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          borderSide: const BorderSide(color: _dangerDarkMode, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          borderSide: const BorderSide(color: _dangerDarkMode, width: 1.8),
        ),
        labelStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14.5,
          color: darkTextSecondary,
        ),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
          final color = states.contains(WidgetState.error)
              ? _dangerDarkMode
              : states.contains(WidgetState.focused)
              ? primaryLight
              : darkTextSecondary;
          return TextStyle(
            fontFamily: _fontFamily,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: color,
          );
        }),
        hintStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14,
          color: darkHintText,
        ),
        errorStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: _dangerDarkMode,
        ),
        prefixIconColor: darkTextSecondary,
        suffixIconColor: darkTextSecondary,
      ),

      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLG),
        ),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        color: darkCard,
        surfaceTintColor: Colors.transparent,
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primaryLight,
        foregroundColor: darkBg,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLG),
        ),
      ),

      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: darkSurface,
        selectedItemColor: primaryLight,
        unselectedItemColor: darkTextSecondary,
        selectedLabelStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
        selectedIconTheme: IconThemeData(size: 26),
        unselectedIconTheme: IconThemeData(size: 22),
        type: BottomNavigationBarType.fixed,
        elevation: 12,
      ),

      dialogTheme: DialogThemeData(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        actionsPadding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXL),
          side: const BorderSide(color: darkDividerStrong),
        ),
        backgroundColor: darkCard,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: darkText,
          letterSpacing: -0.2,
        ),
        contentTextStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 14,
          color: darkTextSecondary,
          height: 1.45,
        ),
      ),

      datePickerTheme: DatePickerThemeData(
        backgroundColor: darkCard,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: darkSurface,
        headerForegroundColor: darkText,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXL),
          side: const BorderSide(color: darkDividerStrong),
        ),
        todayForegroundColor: WidgetStateProperty.all(primaryLight),
        todayBorder: const BorderSide(color: primaryLight, width: 1.2),
        dayForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return darkBg;
          if (states.contains(WidgetState.disabled)) return darkTextTer;
          return darkText;
        }),
        dayBackgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return primaryLight;
          return Colors.transparent;
        }),
        cancelButtonStyle: TextButton.styleFrom(
          foregroundColor: darkTextSecondary,
        ),
        confirmButtonStyle: TextButton.styleFrom(
          foregroundColor: primaryLight,
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),

      timePickerTheme: TimePickerThemeData(
        backgroundColor: darkCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXL),
          side: const BorderSide(color: darkDividerStrong),
        ),
        dialHandColor: primaryLight,
        dialBackgroundColor: darkSurface,
        hourMinuteColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primaryLight.withValues(alpha: 0.2)
              : darkSurface,
        ),
        hourMinuteTextColor: WidgetStateColor.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? primaryLight : darkText,
        ),
      ),

      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStateProperty.all(darkCard),
          surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusMD),
              side: const BorderSide(color: darkDividerStrong),
            ),
          ),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: darkCard,
        contentTextStyle: const TextStyle(
          fontFamily: _fontFamily,
          color: darkText,
          fontSize: 14,
        ),
        actionTextColor: primaryLight,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMD),
          side: const BorderSide(color: darkDividerStrong),
        ),
      ),

      chipTheme: ChipThemeData(
        backgroundColor: _darkWell,
        selectedColor: primaryLight.withValues(alpha: 0.24),
        checkmarkColor: primaryLight,
        labelStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: darkText,
        ),
        secondaryLabelStyle: const TextStyle(
          fontFamily: _fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: primaryLight,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusPill),
        ),
        side: const BorderSide(color: darkDividerStrong, width: 1),
      ),

      dividerTheme: const DividerThemeData(
        color: darkDivider,
        thickness: 1,
        space: 1,
      ),

      // Thin and only while scrolling. Phones never draw these; on desktop and
      // web a zero thickness left no cue at all that a page scrolled or where
      // you were in it.
      scrollbarTheme: const ScrollbarThemeData(
        thumbVisibility: WidgetStatePropertyAll(false),
        trackVisibility: WidgetStatePropertyAll(false),
        thickness: WidgetStatePropertyAll(6),
        radius: Radius.circular(3),
      ),

      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }
}
