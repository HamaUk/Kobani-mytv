import 'package:flutter/material.dart';

import 'baz_theme.dart';

/// Backdrop style for dashboard shell, featured hero, and settings (persisted).
enum AppGradientPreset { classic, ocean, goldSunset, violetHaze, emberGlow, emeraldForest, cyberpunk, midnightBlue }

/// Premium dark theme — gold accent.
/// When `uiLocale` is Kurdish (`ckb`), **Rabar** is applied across [TextTheme] (KRD-style full UI
/// script). [ThemeData.fontFamily] is never set globally so **Material icons** stay on the icon font.
class AppTheme {
  static const String rabarFontFamily = 'Rabar';

  /// For widgets that use a raw [TextStyle] instead of [ThemeData.textTheme].
  static TextStyle withRabarIfKurdish(Locale ui, TextStyle style) {
    if (ui.languageCode != 'ckb') return style;
    return style.merge(const TextStyle(fontFamily: rabarFontFamily));
  }

  static const Color primaryGold = Color(0xFFD32F2F); // Deep Premium Red
  static const Color primaryGoldDim = Color(0xFF8B0000); // Dark Blood Red
  static const Color accentTeal = Color(0xFFB71C1C); 
  static const Color primaryBlue = Color(0xFFD32F2F); 
  static const Color primaryPurple = Color(0xFFB71C1C); 
  static const Color backgroundBlack = Color(0xFF000000); // Pure Matte Black
  static const Color surfaceGray = Color(0xFF1E1E1E);
  static const Color surfaceElevated = Color(0xFF242424);

  static Color accentColor(AppGradientPreset p) {
    return switch (p) {
      AppGradientPreset.classic => const Color(0xFFE0E0E0), // Platinum / Silver
      AppGradientPreset.ocean => const Color(0xFF00D2FF),   // Electric Blue
      AppGradientPreset.goldSunset => const Color(0xFFFFD700), // Pure Gold
      AppGradientPreset.violetHaze => const Color(0xFFBF5AF2), // Neon Purple
      AppGradientPreset.emberGlow => const Color(0xFFFF3B30),  // Vivid Red
      AppGradientPreset.emeraldForest => const Color(0xFF00FA9A), // Medium Spring Green
      AppGradientPreset.cyberpunk => const Color(0xFFFF00FF), // Magenta / Pink
      AppGradientPreset.midnightBlue => const Color(0xFF4169E1), // Royal Blue
    };
  }

  static Color accentColorDim(AppGradientPreset p) {
    return accentColor(p).withValues(alpha: 0.7);
  }

  /// The accent in effect for the current settings.
  ///
  /// While the Baz theme is on, the Baz palette wins; otherwise the original
  /// preset does.
  static Color accentFor({
    required AppGradientPreset preset,
    required bool useBaz,
    required BazPalette bazPalette,
    Brightness brightness = Brightness.dark,
  }) {
    if (!useBaz) return accentColor(preset);
    return bazPalette.accentFor(brightness);
  }

  static ThemeData darkThemeForUi(Locale uiLocale, AppGradientPreset preset) {
    final accent = accentColor(preset);
    const base = TextStyle(color: Colors.white);
    final useRabar = uiLocale.languageCode == 'ckb';
    final rabar = useRabar ? const TextStyle(fontFamily: rabarFontFamily) : const TextStyle();
    
    return ThemeData(
      iconTheme: IconThemeData(color: accent),
      brightness: Brightness.dark,
      primaryColor: accent,
      scaffoldBackgroundColor: backgroundBlack,
      colorScheme: ColorScheme.dark(
        primary: accent,
        secondary: accent,
        tertiary: accent,
        surface: surfaceGray,
        onPrimary: Colors.white,
        onSurface: Colors.white,
      ),
      textTheme: TextTheme(
        displayLarge: base.copyWith(fontSize: 32, fontWeight: FontWeight.w900, color: Colors.white).merge(rabar),
        displayMedium: base.copyWith(fontSize: 28, fontWeight: FontWeight.w800, color: Colors.white).merge(rabar),
        headlineSmall: base.copyWith(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white).merge(rabar),
        titleLarge: base.copyWith(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white).merge(rabar),
        titleMedium: base.copyWith(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white).merge(rabar),
        titleSmall: base.copyWith(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white).merge(rabar),
        bodyLarge: base.copyWith(fontSize: 16, color: Colors.white, fontWeight: FontWeight.w500).merge(rabar),
        bodyMedium: base.copyWith(fontSize: 14, color: Colors.white.withValues(alpha: 0.9), fontWeight: FontWeight.w500).merge(rabar),
        bodySmall: base.copyWith(fontSize: 12, color: Colors.white.withValues(alpha: 0.7)).merge(rabar),
        labelLarge: base.copyWith(fontSize: 14, fontWeight: FontWeight.w800).merge(rabar),
        labelMedium: base.copyWith(fontSize: 12, fontWeight: FontWeight.w800).merge(rabar),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          elevation: 8,
          shadowColor: accent.withValues(alpha: 0.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 4,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.white, size: 24),
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.2,
          fontFamily: useRabar ? rabarFontFamily : null,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.05),
        hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.3), fontSize: 14),
        labelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: accent.withValues(alpha: 0.5), width: 1.5),
        ),
      ),
    );
  }

  /// English UI — typography uses the default platform / Material font.
  static ThemeData get darkTheme => darkThemeForUi(const Locale('en'), AppGradientPreset.emberGlow);

  /// The Baz look: tokens from `Look`, accent from one of the 6 palettes.
  ///
  /// Kept separate from [darkThemeForUi] so the original Brusk skin stays
  /// byte-identical when the Baz theme is off, and so the two can be switched
  /// at runtime without either one's ThemeData leaking into the other.
  static ThemeData bazThemeForUi(
    Locale uiLocale, {
    required BazPalette palette,
    Brightness brightness = Brightness.dark,
  }) {
    final t = BazTokens.of(brightness);
    final accent = palette.accentFor(brightness);
    final ink = bazOnAccent(accent);
    final useRabar = uiLocale.languageCode == 'ckb';
    // Baz sets Inter for Latin text and Vazirmatn for Kurdish; Brusk already
    // carries Rabar for Kurdish, so only the Latin side is swapped.
    final latin = useRabar ? null : BazFonts.latin;
    final rabar =
        useRabar ? const TextStyle(fontFamily: rabarFontFamily) : const TextStyle();

    TextStyle s(double size, FontWeight weight, Color color) => TextStyle(
          fontSize: size,
          fontWeight: weight,
          color: color,
          fontFamily: latin,
        ).merge(rabar);

    final radius = BorderRadius.circular(BazSurfaces.tileRadius);

    return ThemeData(
      brightness: brightness,
      primaryColor: accent,
      scaffoldBackgroundColor: t.base,
      canvasColor: t.base,
      dividerColor: t.line,
      iconTheme: IconThemeData(color: accent),
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: accent,
        onPrimary: ink,
        secondary: accent,
        onSecondary: ink,
        tertiary: accent,
        surface: t.base,
        onSurface: t.text,
        error: t.danger,
        onError: bazOnAccent(t.danger),
        outline: t.line,
      ),
      textTheme: TextTheme(
        displayLarge: s(32, FontWeight.w700, t.text),
        displayMedium: s(28, FontWeight.w700, t.text),
        headlineSmall: s(22, FontWeight.w700, t.text),
        titleLarge: s(20, FontWeight.w700, t.text),
        titleMedium: s(16, FontWeight.w700, t.text),
        titleSmall: s(14, FontWeight.w700, t.text),
        bodyLarge: s(16, FontWeight.w400, t.text),
        bodyMedium: s(14, FontWeight.w400, t.dim),
        bodySmall: s(12, FontWeight.w400, t.faint),
        labelLarge: s(14, FontWeight.w500, t.text),
        labelMedium: s(12, FontWeight.w500, t.dim),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: ink,
          shape: RoundedRectangleBorder(borderRadius: radius),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          elevation: 0,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: ink,
          shape: RoundedRectangleBorder(borderRadius: radius),
          elevation: 0,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: t.text,
        elevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: t.text, size: 24),
        titleTextStyle: s(19, FontWeight.w700, t.text),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: t.fill,
        hintStyle: TextStyle(color: t.faint, fontSize: 14),
        labelStyle: TextStyle(color: t.text, fontWeight: FontWeight.w500),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: t.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: t.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? ink : t.dim,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? accent : t.fill,
        ),
      ),
      dividerTheme: DividerThemeData(color: t.line, thickness: 1),
    );
  }

  /// Baz shell backdrop: the base colour washed by the aurora tints.
  ///
  /// This is what replaces the flat black when the Baz theme is on — the
  /// equivalent of `Look.clouds` on the app side.
  static LinearGradient bazShellGradient(
    BazPalette palette, {
    Brightness brightness = Brightness.dark,
  }) {
    final t = BazTokens.of(brightness);
    final aurora = BazSurfaces.aurora(brightness);
    final accent = palette.accentFor(brightness);
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        t.base,
        Color.alphaBlend(aurora[0], t.base),
        Color.alphaBlend(accent.withValues(alpha: 0.10), t.base),
      ],
    );
  }


  /// Main dashboard / app shell behind content.
  static LinearGradient shellGradient(AppGradientPreset p) {
    return const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF000000), Color(0xFF000000), Color(0xFF000000)],
    );
  }

  /// Featured spotlight card on the dashboard.
  static LinearGradient featuredHeroGradient(AppGradientPreset p) {
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        accentColor(p).withValues(alpha: 0.5),
        const Color(0xFF000000),
        accentColor(p).withValues(alpha: 0.1),
      ],
    );
  }

  static LinearGradient settingsBackdropGradient(AppGradientPreset p) {
    return const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color(0xFF000000),
        Color(0xFF0F0F0F),
        Color(0xFF000000),
      ],
    );
  }
}
