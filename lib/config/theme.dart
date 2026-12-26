import 'package:flutter/cupertino.dart'
    show CupertinoPageTransitionsBuilder, NoDefaultCupertinoThemeData;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The ten sizes of lettering in the app. A page has no other.
///
/// There were 103 kinds on a phone: 12.5 beside 13, 13.5 beside 14, each in four
/// weights. Nobody sees half a pixel, but everybody sees that it is not one hand.
/// Reading text is `FontWeight.w400`, a name or a label `w600`; headings and
/// amounts are [AppTheme.display]. `test/config/letters_test.dart` looks for
/// others.
abstract final class Letters {
  /// Small print: a date beside something, a number on a badge.
  static const double small = 12;

  /// The line under a name.
  static const double second = 13;

  /// Text to read.
  static const double reading = 14;

  /// The name of something in a list.
  static const double name = 15;

  /// A button, and what somebody types.
  static const double button = 16;

  /// A heading on a page.
  static const double heading = 17;

  /// The name of a page on a phone, and of a sheet.
  static const double title = 20;

  /// The name of a page on a computer.
  static const double deskTitle = 24;

  /// The amount of a record.
  static const double amount = 28;

  /// The one big number of a page.
  static const double hero = 44;

  static const List<double> all = [
    small, second, reading, name, button, heading, title, deskTitle, //
    amount, hero,
  ];
}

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

  /// The lettering of the logo's world: headings, big amounts and the one
  /// button that matters. Wide and heavy, like painted blocks. Never for
  /// reading text, and only in w700 and w800, which are the cuts bundled.
  static const String displayFamily = 'Anek Shelf';

  /// A heading or an amount in [displayFamily], in one of the sizes of
  /// [Letters]. The size also says how heavy it is.
  static TextStyle display(double size, {Color? color, double height = 1.1}) =>
      TextStyle(
        fontFamily: displayFamily,
        fontSize: size,
        fontWeight: size < Letters.deskTitle
            ? FontWeight.w700
            : FontWeight.w800,
        height: height,
        color: color,
        letterSpacing: 0,
        fontFeatures: tabular,
      );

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
  // Palette: a painted wooden toy shop
  //
  // It all comes from brand/logo.svg: peacock teal is the ground, marigold is
  // the one next thing to press, cream belongs to the toys. Colour lies flat.
  // Every light/dark pair clears WCAG AA in test/config/theme_tokens_test.dart.
  // ---------------------------------------------------------------------------

  /// The next thing to do, and nothing else. Text on it is [toyInk].
  static const Color marigold = Color(0xFFFFA91F);
  static const Color marigoldDeep = Color(0xFFF07F0E);

  /// The foot under a marigold button.
  static const Color marigoldFoot = Color(0xFFD0820A);
  static const Color cream = Color(0xFFFFF6E5);
  static const Color creamShade = Color(0xFFE9D9B8);
  static const Color leaf = Color(0xFF1F9D6B);
  static const Color rani = Color(0xFFD93A5E);
  static const Color sky = Color(0xFF6CC4DE);
  static const Color toyInk = Color(0xFF07333F);

  /// The big coloured scenes: sign-in, setup, the day's sales. The same in
  /// light and dark, as the logo is.
  static const Color peacock = Color(0xFF0A5566);
  static const Color peacockDeep = Color(0xFF063E4B);
  static const Color peacockLit = Color(0xFF12788D);

  /// What a scene stands on, its quiet words, and the band on its crates.
  static const Color sceneFloor = Color(0xFF084A59);
  static const Color sceneQuiet = Color(0xFFCFE3E6);
  static const Color sceneBand = Color(0xFF0E677A);

  /// The brand colour for code that has no context to ask with. It is a step
  /// lighter than [peacock], because hundreds of icons use it as it is in both
  /// themes, and the logo's own teal cannot be read on the night surfaces.
  /// With a context, use [primary]: that is [peacock] by day.
  static const Color primaryColor = peacockLit;
  static const Color primaryLight = Color(0xFF7CD3DE); // peacock at night
  static const Color primaryDark = peacockDeep;
  static const Color accentColor = Color(0xFF106F83);
  static const Color _coralGlowLight = marigoldDeep;
  static const Color _coralGlowDark = marigold;
  static const Color successColor = Color(0xFF12734B);
  static const Color warningColor = Color(0xFFA14A05);
  static const Color dangerColor = Color(0xFFB3243B);
  static const Color infoColor = Color(0xFF17668F);

  // Dark counterparts, lifted to be read on deep teal. Warning leans to orange
  // so that "low stock" is never mistaken for the marigold "press here".
  static const Color _primaryDarkMode = primaryLight;
  static const Color _accentDarkMode = Color(0xFFA5E0E8);
  static const Color _successDarkMode = Color(0xFF71DDAA);
  static const Color _warningDarkMode = Color(0xFFFFB27A);
  static const Color _dangerDarkMode = Color(0xFFFF9DA8);
  static const Color _infoDarkMode = Color(0xFF90CDEC);
  static const Color _indigoDarkMode = Color(0xFFC6B0E6);
  static const Color _violetDarkMode = Color(0xFFE0AEDB);

  /// Tinted fill behind an icon or chip in the brand colour.
  static const Color primaryTintLight = Color(0xFFDCEEEE);

  // Neutrals: morning mist, with the teal in them. Never plain grey.
  static const Color backgroundColor = Color(0xFFE8F2F1);
  static const Color surfaceColor = Color(0xFFF7FBFA);
  static const Color _cardLight = Color(0xFFFFFFFF);
  static const Color _wellLight = Color(0xFFDAE9E7);
  static const Color textPrimary = toyInk;
  static const Color textSecondary = Color(0xFF2B515C);
  static const Color textTertiary = Color(0xFF45656E);
  static const Color textMuted = Color(0xFF4B6B74);
  static const Color iconMuted = Color(0xFF587981);
  static const Color emptyStateIcon = Color(0xFFB9D2D0);
  static const Color dividerColor = Color(0xFFD3E4E2);
  static const Color dividerStrong = Color(0xFFB0CBC9);

  // Section accents: jamun, rani, a second teal and brinjal.
  static const Color violetColor = Color(0xFF7D3A78);
  static const Color pinkColor = Color(0xFFB62757);
  static const Color cyanColor = Color(0xFF0B7285);
  static const Color indigoColor = Color(0xFF5A4391);

  // Stock level colors
  static const Color stockGood = successColor;
  static const Color stockLow = warningColor;
  static const Color stockOut = dangerColor;

  /// A categorical ramp ordered so adjacent slices alternate hue clearly.
  static const List<Color> chartRampLight = [
    peacock,
    marigoldDeep,
    leaf,
    rani,
    Color(0xFF4FAFC9),
    Color(0xFF7D3A78),
    Color(0xFFD99A14),
    Color(0xFF106F83),
    Color(0xFFB3243B),
    Color(0xFF5A4391),
    Color(0xFF12734B),
    Color(0xFF587981),
  ];

  static const List<Color> chartRampDark = [
    primaryLight,
    marigold,
    Color(0xFF71DDAA),
    Color(0xFFFF8FA9),
    Color(0xFFB5E6F2),
    Color(0xFFE0AEDB),
    Color(0xFFFFD48C),
    Color(0xFF3FA9BC),
    Color(0xFFFF9DA8),
    Color(0xFFC6B0E6),
    Color(0xFF3FBF88),
    Color(0xFF9DBDC3),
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

  /// For a text button that stands under words, in line with them.
  static final ButtonStyle flushText = TextButton.styleFrom(
    padding: const EdgeInsets.only(right: 12),
  );

  /// Corner radius scale. Round, as wood is after sanding.
  static const double radiusXS = 6;
  static const double radiusSM = 10;
  static const double radiusMD = 14;

  /// Every big card, whatever stands on it.
  static const double radiusLG = 20;

  /// What lies over the page: a sheet, a window, a question.
  static const double radiusXL = 24;
  static const double radiusPill = 999;

  // Input field colors
  static const Color inputFillColor = Color(0xFFF0F7F6);
  static const Color inputBorderColor = Color(0xFFB9D2D0);

  // Dark-mode neutrals: the shop at night, teal all the way down (strictly
  // bg < surface < card).
  static const Color _darkBg = Color(0xFF031A22);
  static const Color _darkSurface = Color(0xFF06242E);
  static const Color _darkCard = Color(0xFF082E39);
  static const Color _darkWell = Color(0xFF02141A);
  static const Color _darkText = Color(0xFFF3FAFA);
  static const Color _darkTextSec = Color(0xFFC5DCDF);
  static const Color _darkTextTer = Color(0xFF9DBDC3);
  static const Color _darkMuted = Color(0xFF8AAFB6);
  static const Color _darkDivider = Color(0xFF103E4B);
  static const Color _darkDividerStrong = Color(0xFF1F5866);
  static const Color _darkInputFill = Color(0xFF041F28);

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

  /// What a toy stands on in a list. At night the shop's own teal: on black the
  /// dark parts of a toy cannot be seen.
  static Color toyTile(BuildContext context) =>
      isDark(context) ? peacock : _wellLight;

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
      isDark(context) ? _primaryDarkMode : peacock;

  /// Brand ink for links and small text.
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

  static const Color _pinkDarkMode = Color(0xFFFFA6C2);
  static const Color _cyanDarkMode = Color(0xFF86D9E4);

  /// Maps bare light-mode accent constants (used inside const catalog tables)
  /// to their high-contrast dark counterparts when rendered in dark mode.
  static Color adaptiveAccent(BuildContext context, Color color) {
    if (!isDark(context)) return color == primaryColor ? peacock : color;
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
    if (color == textMuted || color == textSecondary) return textSec(context);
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

  /// [tint] for a note that lies on the ground and not on a card. The ground is
  /// teal, and a warm tint seen through to it turned a muddy grey.
  static Color noteFill(BuildContext context, Color color) =>
      Color.alphaBlend(tint(context, color), surface(context));

  static Color primaryTint(BuildContext context) => isDark(context)
      ? _primaryDarkMode.withValues(alpha: 0.14)
      : primaryTintLight;

  /// Background for a hovered row on web.
  static Color hoverTint(BuildContext context) =>
      primary(context).withValues(alpha: isDark(context) ? 0.10 : 0.05);

  /// Elevation as a soft shadow in light mode and nothing in dark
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

  /// Elevation for things that float over the page: sheets, menus, controls.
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
    BoxShadow(color: Color(0x2907333F), blurRadius: 34, offset: Offset(0, 16)),
  ];

  static const List<BoxShadow> neuDarkLevel1 = [
    BoxShadow(color: Color(0x4D000000), blurRadius: 10, offset: Offset(0, 4)),
  ];

  static const List<BoxShadow> neuDarkLevel2 = [
    BoxShadow(color: Color(0x66000000), blurRadius: 16, offset: Offset(0, 6)),
  ];

  static const List<BoxShadow> neuDarkLevel3 = [
    BoxShadow(color: Color(0x80000000), blurRadius: 30, offset: Offset(0, 14)),
  ];

  static LinearGradient scaffoldGrad(BuildContext context) => isDark(context)
      ? const LinearGradient(colors: [_darkBg, _darkBg])
      : scaffoldGradient;

  // Panels. On white a border would only draw the box a second time, so in the
  // light theme it has the panel's own colour; at night it does the work the
  // shadow cannot.
  static Color glassBorder(BuildContext context) =>
      isDark(context) ? _darkDivider : dividerColor;

  static Color glassContent(BuildContext context) =>
      isDark(context) ? _darkCard : _cardLight;

  static Color glassBorderCont(BuildContext context) =>
      isDark(context) ? _darkDivider : _cardLight;

  // Fills for large coloured areas. They keep the type they always had, because
  // a hundred places ask for a gradient, but the paint is flat: one colour.
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [peacock, peacock],
  );

  static const LinearGradient successGradient = LinearGradient(
    colors: [successColor, successColor],
  );

  static const LinearGradient dangerGradient = LinearGradient(
    colors: [dangerColor, dangerColor],
  );

  static const LinearGradient indigoGradient = LinearGradient(
    colors: [indigoColor, indigoColor],
  );

  static const LinearGradient warmGradient = LinearGradient(
    colors: [accentColor, accentColor],
  );

  static const LinearGradient warningGradient = LinearGradient(
    colors: [warningColor, warningColor],
  );

  /// The counter: what a shop does all day.
  static const LinearGradient marigoldGradient = LinearGradient(
    colors: [marigold, marigold],
  );

  static const LinearGradient raniGradient = LinearGradient(
    colors: [rani, rani],
  );

  static const LinearGradient heroGradient = LinearGradient(
    colors: [peacock, peacock],
  );

  static const LinearGradient scaffoldGradient = LinearGradient(
    colors: [backgroundColor, backgroundColor],
  );

  // At night, a step deeper, so that white text on them stays strong.
  static const LinearGradient _primaryGradientDark = LinearGradient(
    colors: [Color(0xFF0B6478), Color(0xFF0B6478)],
  );

  static const LinearGradient _heroGradientDark = LinearGradient(
    colors: [peacock, peacock],
  );

  static LinearGradient primaryGrad(BuildContext context) =>
      isDark(context) ? _primaryGradientDark : primaryGradient;

  static LinearGradient heroGrad(BuildContext context) =>
      isDark(context) ? _heroGradientDark : heroGradient;

  // One soft shadow, straight down. Not two lights from two sides.
  static List<BoxShadow> get cardShadow => const [
    BoxShadow(color: Color(0x1207333F), blurRadius: 14, offset: Offset(0, 5)),
  ];

  static List<BoxShadow> get softShadow => const [
    BoxShadow(color: Color(0x1F07333F), blurRadius: 22, offset: Offset(0, 9)),
  ];

  static List<BoxShadow> coloredShadow(Color color) => [
    BoxShadow(
      color: color.withValues(alpha: 0.22),
      blurRadius: 16,
      offset: const Offset(0, 8),
    ),
  ];

  // Decoration helpers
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

  static String getStockLabel(int quantity, {int threshold = 10}) {
    if (quantity <= 0) return 'Out of stock';
    if (quantity <= threshold) return 'Low stock';
    return 'In stock';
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
  /// The full type scale: headings in [displayFamily], reading text in Inter.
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
    displayLarge: display(44, color: ink),
    displayMedium: display(44, color: ink),
    displaySmall: display(28, color: ink),
    headlineLarge: display(28, color: ink, height: 1.15),
    headlineMedium: display(20, color: ink, height: 1.2),
    headlineSmall: display(20, color: ink, height: 1.2),
    titleLarge: display(17, color: ink, height: 1.25),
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
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: ter,
      letterSpacing: 0.4,
    ),
  );

  /// Every colour Material reaches for by itself, named. Left to `fromSeed`, the
  /// ones nobody set came out as a cold blue that is in no drawing of ours: tonal
  /// buttons, menus, pickers and the grey behind them.
  static const ColorScheme _lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: peacock,
    onPrimary: Colors.white,
    primaryContainer: primaryTintLight,
    onPrimaryContainer: toyInk,
    secondary: accentColor,
    onSecondary: Colors.white,
    secondaryContainer: Color(0xFFCDE4E3),
    onSecondaryContainer: toyInk,
    tertiary: warningColor,
    onTertiary: Colors.white,
    tertiaryContainer: cream,
    onTertiaryContainer: toyInk,
    error: dangerColor,
    onError: Colors.white,
    errorContainer: Color(0xFFFBE3E7),
    onErrorContainer: Color(0xFF7E1427),
    surface: surfaceColor,
    onSurface: textPrimary,
    onSurfaceVariant: textTertiary,
    surfaceContainerLowest: _cardLight,
    surfaceContainerLow: surfaceColor,
    surfaceContainer: Color(0xFFEEF5F4),
    surfaceContainerHigh: backgroundColor,
    surfaceContainerHighest: _wellLight,
    surfaceDim: _wellLight,
    surfaceBright: _cardLight,
    surfaceTint: Colors.transparent,
    outline: textMuted,
    outlineVariant: dividerColor,
    inverseSurface: textPrimary,
    onInverseSurface: surfaceColor,
    inversePrimary: primaryLight,
    shadow: toyInk,
    scrim: Colors.black,
  );

  static const ColorScheme _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: primaryLight,
    onPrimary: _darkBg,
    primaryContainer: Color(0xFF0E4A58),
    onPrimaryContainer: _darkText,
    secondary: _accentDarkMode,
    onSecondary: _darkBg,
    secondaryContainer: Color(0xFF12505F),
    onSecondaryContainer: _darkText,
    tertiary: _warningDarkMode,
    onTertiary: _darkBg,
    tertiaryContainer: Color(0xFF4A3413),
    onTertiaryContainer: cream,
    error: _dangerDarkMode,
    onError: _darkBg,
    errorContainer: Color(0xFF5E1A27),
    onErrorContainer: Color(0xFFFFDADF),
    surface: _darkSurface,
    onSurface: _darkText,
    onSurfaceVariant: _darkTextTer,
    surfaceContainerLowest: _darkWell,
    surfaceContainerLow: _darkBg,
    surfaceContainer: _darkSurface,
    surfaceContainerHigh: _darkCard,
    surfaceContainerHighest: _darkDivider,
    surfaceDim: _darkBg,
    surfaceBright: _darkCard,
    surfaceTint: Colors.transparent,
    outline: _darkMuted,
    outlineVariant: _darkDivider,
    inverseSurface: _darkText,
    onInverseSurface: _darkBg,
    inversePrimary: peacock,
    shadow: Colors.black,
    scrim: Colors.black,
  );

  /// One chip for the whole app: the chosen one is painted, the others are paper.
  /// The colour says which it is; a tick in front only moved the words.
  static ChipThemeData _chips({
    required Color chosen,
    required Color onChosen,
    required Color paper,
    required Color ink,
    required Color line,
    required Color off,
  }) => ChipThemeData(
    showCheckmark: false,
    color: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.selected)
          ? chosen
          : states.contains(WidgetState.disabled)
          ? off
          : paper,
    ),
    side: WidgetStateBorderSide.resolveWith((states) {
      final on = states.contains(WidgetState.selected);
      // A ring where the cursor is. It only was a little grey, and then a chip
      // looked chosen, or switched off.
      return states.contains(WidgetState.focused)
          ? BorderSide(color: on ? ink : chosen, width: 2)
          : BorderSide(color: on ? chosen : line);
    }),
    labelStyle: TextStyle(
      fontFamily: _fontFamily,
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: WidgetStateColor.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? onChosen
            : states.contains(WidgetState.disabled)
            ? ink.withValues(alpha: 0.6)
            : ink,
      ),
    ),
    secondaryLabelStyle: TextStyle(
      fontFamily: _fontFamily,
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: onChosen,
    ),
    checkmarkColor: onChosen,
    // 36 high for a finger and 32 for a mouse.
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8.5),
    shape: const StadiumBorder(),
  );

  /// The round button of a list, for the one thing people come there to do. It
  /// is marigold, as everything is that waits to be pressed next.
  static const FloatingActionButtonThemeData _roundButton =
      FloatingActionButtonThemeData(
        backgroundColor: marigold,
        foregroundColor: toyInk,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(radiusLG)),
        ),
        extendedTextStyle: TextStyle(
          fontFamily: displayFamily,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      );

  static final ThemeData lightTheme = _buildLightTheme();

  static ThemeData _buildLightTheme() {
    return ThemeData(
      useMaterial3: true,
      colorScheme: _lightScheme,
      focusColor: peacock.withValues(alpha: 0.1),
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
          fontFamily: displayFamily,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
        iconTheme: const IconThemeData(color: textPrimary, size: 24),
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
          foregroundColor: peacock,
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
          backgroundColor: peacock,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMD),
          ),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 16,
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
          fontWeight: FontWeight.w400,
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surfaceColor,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: surfaceColor,
        // As thin and as pale as [SheetHandle], which most sheets draw.
        dragHandleColor: dividerStrong,
        dragHandleSize: const Size(40, 4),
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
          return states.contains(WidgetState.selected) ? peacock : _wellLight;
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
              ? peacock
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXS),
        ),
      ),

      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return dividerStrong;
          return states.contains(WidgetState.selected) ? peacock : textMuted;
        }),
      ),

      tabBarTheme: TabBarThemeData(
        labelColor: peacock,
        unselectedLabelColor: textTertiary,
        indicatorColor: peacock,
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
          fontWeight: FontWeight.w400,
        ),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: peacock,
        linearTrackColor: dividerColor,
        circularTrackColor: Colors.transparent,
        linearMinHeight: 4,
      ),

      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: peacock,
          selectedForegroundColor: Colors.white,
          foregroundColor: textPrimary,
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
        iconColor: peacock,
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
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),

      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surfaceColor,
        indicatorColor: peacock.withValues(alpha: 0.14),
        selectedIconTheme: IconThemeData(color: peacock, size: 24),
        unselectedIconTheme: IconThemeData(color: textTertiary, size: 24),
        selectedLabelTextStyle: TextStyle(
          fontFamily: _fontFamily,
          color: peacock,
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
        activeTrackColor: peacock,
        inactiveTrackColor: dividerColor,
        thumbColor: peacock,
        overlayColor: peacock.withValues(alpha: 0.12),
      ),

      // `Switch.adaptive` on a Mac or an iPhone is Apple's, and green, unless told.
      cupertinoOverrideTheme: const NoDefaultCupertinoThemeData(
        primaryColor: peacock,
        applyThemeToAll: true,
      ),

      materialTapTargetSize: MaterialTapTargetSize.padded,

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: peacock,
          foregroundColor: Colors.white,
          minimumSize: const Size(double.infinity, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMD),
          ),
          elevation: 0,
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          backgroundColor: _cardLight,
          minimumSize: const Size(double.infinity, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMD),
          ),
          side: const BorderSide(color: dividerStrong, width: 1.2),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 16,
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
          borderSide: const BorderSide(color: peacock, width: 1.8),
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
          fontSize: 14,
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
            // It is drawn at three quarters of this: 12. With 13.5 the names of
            // filled fields were 10 high.
            fontSize: 16,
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
          fontWeight: FontWeight.w400,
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

      floatingActionButtonTheme: _roundButton,

      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: surfaceColor,
        selectedItemColor: peacock,
        unselectedItemColor: textTertiary,
        selectedLabelStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w400,
        ),
        selectedIconTheme: IconThemeData(size: 24),
        unselectedIconTheme: IconThemeData(size: 24),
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
          fontFamily: displayFamily,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: textPrimary,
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
        headerBackgroundColor: peacock,
        headerForegroundColor: Colors.white,
        subHeaderForegroundColor: textSecondary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXL),
          side: const BorderSide(color: dividerColor),
        ),
        // On its own circle, which is peacock too, it could not be read.
        todayForegroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? Colors.white : peacock,
        ),
        todayBorder: const BorderSide(color: peacock, width: 1.2),
        dayForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          if (states.contains(WidgetState.disabled)) return textMuted;
          return textPrimary;
        }),
        dayBackgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return peacock;
          return Colors.transparent;
        }),
        cancelButtonStyle: TextButton.styleFrom(foregroundColor: textSecondary),
        confirmButtonStyle: TextButton.styleFrom(
          foregroundColor: primaryDark,
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      timePickerTheme: TimePickerThemeData(
        backgroundColor: _cardLight,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXL),
          side: const BorderSide(color: dividerColor),
        ),
        dialHandColor: peacock,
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

      chipTheme: _chips(
        chosen: peacock,
        onChosen: Colors.white,
        paper: _cardLight,
        ink: textPrimary,
        line: dividerColor,
        off: _wellLight,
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
      colorScheme: _darkScheme,
      focusColor: primaryLight.withValues(alpha: 0.14),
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
          fontFamily: displayFamily,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: darkText,
        ),
        iconTheme: const IconThemeData(color: darkText, size: 24),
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
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMD),
          ),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 16,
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
          fontWeight: FontWeight.w400,
        ),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: darkSurface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: darkSurface,
        // As thin and as pale as [SheetHandle], which most sheets draw.
        dragHandleColor: darkDividerStrong,
        dragHandleSize: const Size(40, 4),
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXS),
        ),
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
          fontWeight: FontWeight.w400,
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
          selectedBackgroundColor: primaryLight,
          selectedForegroundColor: darkBg,
          foregroundColor: darkText,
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
          fontSize: 12,
          fontWeight: FontWeight.w600,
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

      cupertinoOverrideTheme: const NoDefaultCupertinoThemeData(
        primaryColor: primaryLight,
        applyThemeToAll: true,
      ),

      materialTapTargetSize: MaterialTapTargetSize.padded,

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryLight,
          foregroundColor: darkBg,
          minimumSize: const Size(double.infinity, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMD),
          ),
          elevation: 0,
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: darkText,
          backgroundColor: darkCard,
          minimumSize: const Size(double.infinity, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMD),
          ),
          side: const BorderSide(color: darkDividerStrong, width: 1.2),
          textStyle: const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 16,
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
          fontSize: 14,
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
            // It is drawn at three quarters of this: 12. With 13.5 the names of
            // filled fields were 10 high.
            fontSize: 16,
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
          fontWeight: FontWeight.w400,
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

      floatingActionButtonTheme: _roundButton,

      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: darkSurface,
        selectedItemColor: primaryLight,
        unselectedItemColor: darkTextSecondary,
        selectedLabelStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: TextStyle(
          fontFamily: _fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w400,
        ),
        selectedIconTheme: IconThemeData(size: 24),
        unselectedIconTheme: IconThemeData(size: 24),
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
          fontFamily: displayFamily,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: darkText,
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
        subHeaderForegroundColor: darkTextSec,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXL),
          side: const BorderSide(color: darkDividerStrong),
        ),
        todayForegroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? darkBg : primaryLight,
        ),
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
            fontWeight: FontWeight.w600,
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

      chipTheme: _chips(
        chosen: primaryLight,
        onChosen: darkBg,
        paper: darkCard,
        ink: darkText,
        line: darkDividerStrong,
        off: _darkWell,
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
