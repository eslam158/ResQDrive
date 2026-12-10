import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Bundled font family (see pubspec.yaml). Covers Arabic and Latin glyphs.
const String kFontFamily = 'IBMPlexSansArabic';

/// Shared corner radii ("Calm Guardian": big, soft corners).
class AppRadius {
  const AppRadius._();

  /// Large surfaces: cards, hero panels, dialogs.
  static const double card = 26;

  /// Tiles that sit inside cards, inputs, banners.
  static const double tile = 18;

  /// Buttons.
  static const double button = 18;

  /// Small icon badges.
  static const double badge = 14;
}

/// Semantic colour tokens for the whole app.
///
/// Dark mode is the "Calm Guardian" palette: deep navy `#0E1626`, card
/// `#16223A`, mint-green `#3DDC97` for the safe state and coral `#FF6B6B` for
/// danger. Light mode keeps the same character on a cool white canvas, with the
/// green and coral deepened so text and icons still pass WCAG AA contrast.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.isDark,
    required this.bg,
    required this.surface,
    required this.surfaceRaised,
    required this.border,
    required this.text,
    required this.textMuted,
    required this.safe,
    required this.onSafe,
    required this.safeSoft,
    required this.danger,
    required this.onDanger,
    required this.dangerSoft,
    required this.warn,
    required this.warnSoft,
    required this.shadow,
    required this.heroA,
    required this.heroB,
    required this.alertA,
    required this.alertB,
  });

  final bool isDark;

  /// Page background.
  final Color bg;

  /// Cards and panels.
  final Color surface;

  /// Tiles inside cards, inputs, inactive chips.
  final Color surfaceRaised;

  /// Thin, translucent hairline border.
  final Color border;

  final Color text;
  final Color textMuted;

  /// Safe / success state.
  final Color safe;

  /// Content drawn on top of a solid [safe] fill.
  final Color onSafe;
  final Color safeSoft;

  /// Danger / emergency state.
  final Color danger;
  final Color onDanger;
  final Color dangerSoft;

  /// Caution (GPS searching, simulation, pending actions).
  final Color warn;
  final Color warnSoft;

  final Color shadow;

  /// Home hero card gradient.
  final Color heroA;
  final Color heroB;

  /// Full-screen accident alert background gradient.
  final Color alertA;
  final Color alertB;

  static const AppPalette dark = AppPalette(
    isDark: true,
    bg: Color(0xFF0E1626),
    surface: Color(0xFF16223A),
    surfaceRaised: Color(0xFF1D2B47),
    border: Color(0x1AFFFFFF),
    text: Color(0xFFEAF0FA),
    textMuted: Color(0xFF8FA0BC),
    safe: Color(0xFF3DDC97),
    onSafe: Color(0xFF062A1B),
    safeSoft: Color(0x243DDC97),
    danger: Color(0xFFFF6B6B),
    onDanger: Color(0xFF2A0A0F),
    dangerSoft: Color(0x24FF6B6B),
    warn: Color(0xFFFFB84D),
    warnSoft: Color(0x24FFB84D),
    shadow: Color(0x59000000),
    heroA: Color(0xFF1B2F52),
    heroB: Color(0xFF132039),
    alertA: Color(0xFF2D141F),
    alertB: Color(0xFF1A0D16),
  );

  static const AppPalette light = AppPalette(
    isDark: false,
    bg: Color(0xFFF3F6FB),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFEEF2F8),
    border: Color(0xFFE1E8F2),
    text: Color(0xFF0E1626),
    textMuted: Color(0xFF55657F),
    safe: Color(0xFF077F4F),
    onSafe: Color(0xFFFFFFFF),
    safeSoft: Color(0x1A077F4F),
    danger: Color(0xFFD93A45),
    onDanger: Color(0xFFFFFFFF),
    dangerSoft: Color(0x14D93A45),
    warn: Color(0xFFA15C00),
    warnSoft: Color(0x1AA15C00),
    shadow: Color(0x1A0E1626),
    heroA: Color(0xFFFFFFFF),
    heroB: Color(0xFFE6F4EC),
    alertA: Color(0xFFFFF1F1),
    alertB: Color(0xFFFFE0E2),
  );

  /// Palette for a persisted dark/light flag (for widgets without a context).
  static AppPalette byMode(bool isDark) => isDark ? dark : light;

  /// Palette of the nearest [Theme].
  static AppPalette of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppPalette>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  /// Soft tint of [color] for icon badges and banners.
  Color tint(Color color, [double alpha = 0.14]) =>
      color.withValues(alpha: alpha);

  @override
  AppPalette copyWith() => this;

  /// Cross-fades every token so switching dark/light animates smoothly.
  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? b;
    return AppPalette(
      isDark: t < 0.5 ? isDark : other.isDark,
      bg: mix(bg, other.bg),
      surface: mix(surface, other.surface),
      surfaceRaised: mix(surfaceRaised, other.surfaceRaised),
      border: mix(border, other.border),
      text: mix(text, other.text),
      textMuted: mix(textMuted, other.textMuted),
      safe: mix(safe, other.safe),
      onSafe: mix(onSafe, other.onSafe),
      safeSoft: mix(safeSoft, other.safeSoft),
      danger: mix(danger, other.danger),
      onDanger: mix(onDanger, other.onDanger),
      dangerSoft: mix(dangerSoft, other.dangerSoft),
      warn: mix(warn, other.warn),
      warnSoft: mix(warnSoft, other.warnSoft),
      shadow: mix(shadow, other.shadow),
      heroA: mix(heroA, other.heroA),
      heroB: mix(heroB, other.heroB),
      alertA: mix(alertA, other.alertA),
      alertB: mix(alertB, other.alertB),
    );
  }
}

/// Builds the light and dark [ThemeData] from the palettes above.
class AppTheme {
  const AppTheme._();

  static final ThemeData dark = _build(AppPalette.dark);
  static final ThemeData light = _build(AppPalette.light);

  static ThemeData _build(AppPalette p) {
    final brightness = p.isDark ? Brightness.dark : Brightness.light;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: p.safe,
      onPrimary: p.onSafe,
      primaryContainer: p.safeSoft,
      onPrimaryContainer: p.safe,
      secondary: p.warn,
      onSecondary: p.isDark ? const Color(0xFF2A1B00) : Colors.white,
      error: p.danger,
      onError: p.onDanger,
      errorContainer: p.dangerSoft,
      onErrorContainer: p.danger,
      surface: p.surface,
      onSurface: p.text,
      onSurfaceVariant: p.textMuted,
      surfaceContainerHighest: p.surfaceRaised,
      outline: p.border,
      outlineVariant: p.border,
      shadow: p.shadow,
      scrim: Colors.black,
      inverseSurface: p.text,
      onInverseSurface: p.bg,
      surfaceTint: Colors.transparent,
    );

    OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.tile),
          borderSide: BorderSide(color: color, width: width),
        );

    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.button),
    );
    const buttonText = TextStyle(
      fontFamily: kFontFamily,
      fontWeight: FontWeight.w700,
      fontSize: 15,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: kFontFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bg,
      canvasColor: p.bg,
      cardColor: p.surface,
      dividerColor: p.border,
      splashFactory: InkRipple.splashFactory,
      extensions: <ThemeExtension<dynamic>>[p],
    );

    return base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: kFontFamily,
        bodyColor: p.text,
        displayColor: p.text,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.bg,
        foregroundColor: p.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: kFontFamily,
          color: p.text,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        systemOverlayStyle: p.isDark
            ? SystemUiOverlayStyle.light.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: p.bg,
              )
            : SystemUiOverlayStyle.dark.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: p.bg,
              ),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: p.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: p.border),
        ),
        titleTextStyle: TextStyle(
          fontFamily: kFontFamily,
          color: p.text,
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: TextStyle(
          fontFamily: kFontFamily,
          color: p.textMuted,
          fontSize: 14,
          height: 1.6,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.isDark ? p.surfaceRaised : p.text,
        contentTextStyle: TextStyle(
          fontFamily: kFontFamily,
          color: p.isDark ? p.text : p.bg,
          fontSize: 13.5,
          height: 1.5,
        ),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.tile),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surfaceRaised,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        labelStyle: TextStyle(color: p.textMuted),
        hintStyle: TextStyle(color: p.textMuted, fontSize: 13.5),
        prefixIconColor: p.textMuted,
        suffixIconColor: p.textMuted,
        border: inputBorder(p.border),
        enabledBorder: inputBorder(p.border),
        disabledBorder: inputBorder(p.border),
        focusedBorder: inputBorder(p.safe, 1.6),
        errorBorder: inputBorder(p.danger),
        focusedErrorBorder: inputBorder(p.danger, 1.6),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.safe,
          foregroundColor: p.onSafe,
          disabledBackgroundColor: p.safe.withValues(alpha: 0.35),
          disabledForegroundColor: p.onSafe.withValues(alpha: 0.7),
          minimumSize: const Size(48, 54),
          elevation: 0,
          shadowColor: Colors.transparent,
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.safe,
          foregroundColor: p.onSafe,
          minimumSize: const Size(48, 52),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.text,
          minimumSize: const Size(48, 54),
          side: BorderSide(color: p.border, width: 1.2),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.safe,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.badge),
          ),
          textStyle: const TextStyle(
            fontFamily: kFontFamily,
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: p.text,
          minimumSize: const Size(48, 48),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.safe,
        foregroundColor: p.onSafe,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        extendedTextStyle: const TextStyle(
          fontFamily: kFontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.button + 2),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return p.onSafe;
          return p.textMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return p.safe;
          return p.surfaceRaised;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return p.border;
        }),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return p.safe;
          return Colors.transparent;
        }),
        checkColor: WidgetStatePropertyAll(p.onSafe),
        side: BorderSide(color: p.textMuted, width: 1.6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.safe,
        inactiveTrackColor: p.surfaceRaised,
        thumbColor: p.safe,
        overlayColor: p.safe.withValues(alpha: 0.14),
        activeTickMarkColor: Colors.transparent,
        inactiveTickMarkColor: Colors.transparent,
        trackHeight: 6,
        valueIndicatorColor: p.surfaceRaised,
        valueIndicatorTextStyle: TextStyle(
          fontFamily: kFontFamily,
          color: p.text,
          fontWeight: FontWeight.w700,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.safe,
        linearTrackColor: p.surfaceRaised,
        circularTrackColor: p.surfaceRaised,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: p.shadow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.tile),
          side: BorderSide(color: p.border),
        ),
        textStyle: TextStyle(
          fontFamily: kFontFamily,
          color: p.text,
          fontSize: 14,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: p.textMuted,
        textColor: p.text,
      ),
      dividerTheme: DividerThemeData(color: p.border, space: 1, thickness: 1),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: p.surfaceRaised,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: TextStyle(
          fontFamily: kFontFamily,
          color: p.text,
          fontSize: 12,
        ),
      ),
    );
  }
}
