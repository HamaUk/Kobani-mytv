/// Baz design tokens — the colour, glass and ink system extracted from
/// `com.baz.browser` (Baz 3.1, versionCode 310).
///
/// Every value here was read out of the shipped APK rather than eyeballed:
/// the semantic colours come from `Look.colours()`, the accent stops from
/// `Look.SETS`, and the glass recipes from the `Glass.Kind` constructor calls
/// in `Glass.<clinit>`.
///
/// Two independent axes:
///   * [BazPalette] — the accent family (6 choices, each with its own dark and
///     light stop).
///   * light/dark — which of the two token sets is active.
///
/// The accent ink colour is *derived*, not stored: Baz picks the label colour
/// with `Color.luminance(accent) > 0.3 ? #10131A : #FFFFFF`, so a bright accent
/// in dark mode gets dark ink and a deep accent in light mode gets white.
library;

import 'package:flutter/material.dart';

/// A semantic colour set: one surface, two brightnesses.
class BazTokens {
  final Color base; // window background
  final Color text; // primary label
  final Color dim; // secondary text
  final Color faint; // tertiary text / hints
  final Color line; // hairline dividers
  final Color fill; // control fills
  final Color danger; // destructive

  const BazTokens({
    required this.base,
    required this.text,
    required this.dim,
    required this.faint,
    required this.line,
    required this.fill,
    required this.danger,
  });

  /// Dark set — the app's default (`Look.colours`, dark branch).
  static const BazTokens dark = BazTokens(
    base: Color(0xFF080B13),
    text: Color(0xFFF6F8FC),
    dim: Color(0xB3E4EAF6),
    faint: Color(0x66E4EAF6),
    line: Color(0x1FFFFFFF),
    fill: Color(0x17FFFFFF),
    danger: Color(0xFFFF7A7A),
  );

  /// Light set (`Look.colours`, light branch).
  static const BazTokens light = BazTokens(
    base: Color(0xFFF1F3F8),
    text: Color(0xFF0D1220),
    dim: Color(0xB0131A2C),
    faint: Color(0x66131A2C),
    line: Color(0x17000A20),
    fill: Color(0x80FFFFFF),
    danger: Color(0xFFD02B3A),
  );

  static BazTokens of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}

/// The ink Baz paints on top of an accent.
///
/// Mirrors `Look.colours()`: the accent's relative luminance is compared
/// against 0.3 and the label is near-black above it, white below.
Color bazOnAccent(Color accent) =>
    accent.computeLuminance() > 0.3 ? const Color(0xFF10131A) : Colors.white;

/// The 6 accent sets from `Look.SETS`, each with its dark and light stop.
///
/// `Tint.Dark0…5` / `Tint.Light0…5` are the real resources the app resolves;
/// stop 0 of each row is the dark-mode accent, stop 1 the light-mode one.
enum BazPalette { amber, sky, mint, rose, violet, graphite }

extension BazPaletteColours on BazPalette {
  /// Accent used while the theme is dark.
  Color get darkAccent => switch (this) {
    BazPalette.amber => const Color(0xFFFFB020),
    BazPalette.sky => const Color(0xFF4FB0FF),
    BazPalette.mint => const Color(0xFF35D9A0),
    BazPalette.rose => const Color(0xFFFF6B95),
    BazPalette.violet => const Color(0xFFA98BFF),
    BazPalette.graphite => const Color(0xFFE6EAF2),
  };

  /// Accent used while the theme is light.
  Color get lightAccent => switch (this) {
    BazPalette.amber => const Color(0xFFD27400),
    BazPalette.sky => const Color(0xFF0B66C9),
    BazPalette.mint => const Color(0xFF00805A),
    BazPalette.rose => const Color(0xFFC4245A),
    BazPalette.violet => const Color(0xFF6238D9),
    BazPalette.graphite => const Color(0xFF2A3142),
  };

  Color accentFor(Brightness brightness) =>
      brightness == Brightness.dark ? darkAccent : lightAccent;

  String get label => switch (this) {
    BazPalette.amber => 'Amber',
    BazPalette.sky => 'Sky',
    BazPalette.mint => 'Mint',
    BazPalette.rose => 'Rose',
    BazPalette.violet => 'Violet',
    BazPalette.graphite => 'Graphite',
  };

  /// The full 10-stop row (`Look.SETS` row for this palette).
  List<Color> get stops => switch (this) {
    BazPalette.amber => const [
      Color(0xFFFFB020),
      Color(0xFFD27400),
      Color(0xFFE8890C),
      Color(0xFFD6386B),
      Color(0xFF4B2FD6),
      Color(0xFF0A8FA8),
      Color(0xFFFFD79A),
      Color(0xFFFFC0CB),
      Color(0xFFCFC6FF),
      Color(0xFFB5EAF0),
    ],
    BazPalette.sky => const [
      Color(0xFF4FB0FF),
      Color(0xFF0B66C9),
      Color(0xFF0A6CF0),
      Color(0xFF00A7B5),
      Color(0xFF4A3FD0),
      Color(0xFF0B4FA0),
      Color(0xFFB5DAFF),
      Color(0xFFB3F0EC),
      Color(0xFFCDCBFF),
      Color(0xFFD6ECFF),
    ],
    BazPalette.mint => const [
      Color(0xFF35D9A0),
      Color(0xFF00805A),
      Color(0xFF00A878),
      Color(0xFF0A7FA0),
      Color(0xFF3E9B4F),
      Color(0xFF0D5C63),
      Color(0xFFB4F1D8),
      Color(0xFFB9E6F5),
      Color(0xFFD5F2C4),
      Color(0xFFC4F0EC),
    ],
    BazPalette.rose => const [
      Color(0xFFFF6B95),
      Color(0xFFC4245A),
      Color(0xFFE0246A),
      Color(0xFFF0703C),
      Color(0xFF8A35D8),
      Color(0xFF5A1E86),
      Color(0xFFFFC2D4),
      Color(0xFFFFD6BF),
      Color(0xFFE4CCFF),
      Color(0xFFFFD0E6),
    ],
    BazPalette.violet => const [
      Color(0xFFA98BFF),
      Color(0xFF6238D9),
      Color(0xFF6A3CF0),
      Color(0xFFB932D0),
      Color(0xFF2466E8),
      Color(0xFF2A1C78),
      Color(0xFFD6C8FF),
      Color(0xFFF3C9FA),
      Color(0xFFC4D8FF),
      Color(0xFFE0DAFF),
    ],
    BazPalette.graphite => const [
      Color(0xFFE6EAF2),
      Color(0xFF2A3142),
      Color(0xFF5A6478),
      Color(0xFF39435A),
      Color(0xFF7C869A),
      Color(0xFF2A3245),
      Color(0xFFD9DEE8),
      Color(0xFFE6E2DE),
      Color(0xFFCDD5E3),
      Color(0xFFEDEFF4),
    ],
  };
}

/// The 4 glass recipes from `Glass.Kind`.
///
/// `blur` is a real blur radius; `rim`, `bend`, `fringe`, `vivid`, `tint`,
/// `solid`, `shine` and `shade` are the multipliers `Glass` feeds into its
/// shader. [lift] marks the kinds that float above their surface.
class BazGlass {
  final double blur;
  final double rim;
  final double bend;
  final double fringe;
  final double vivid;
  final double tint;
  final double solid;
  final double shine;
  final double shade;
  final bool lift;

  const BazGlass({
    required this.blur,
    required this.rim,
    required this.bend,
    required this.fringe,
    required this.vivid,
    required this.tint,
    required this.solid,
    required this.shine,
    required this.shade,
    required this.lift,
  });

  /// `Glass.BAR` — top/bottom chrome.
  static const BazGlass bar = BazGlass(
    blur: 7,
    rim: 15,
    bend: 26,
    fringe: 0.10,
    vivid: 1.7,
    tint: 0.56,
    solid: 1.0,
    shine: 0.55,
    shade: 0.30,
    lift: false,
  );

  /// `Glass.SHEET` — bottom sheets, dialogs.
  static const BazGlass sheet = BazGlass(
    blur: 16,
    rim: 20,
    bend: 34,
    fringe: 0.08,
    vivid: 1.7,
    tint: 0.66,
    solid: 1.0,
    shine: 0.50,
    shade: 0.36,
    lift: false,
  );

  /// `Glass.TILE` — cards on a grid.
  static const BazGlass tile = BazGlass(
    blur: 4,
    rim: 11,
    bend: 20,
    fringe: 0.12,
    vivid: 1.4,
    tint: 0.10,
    solid: 0.12,
    shine: 0.50,
    shade: 0.12,
    lift: true,
  );

  /// `Glass.CLEAR` — the lighter, cheaper variant.
  static const BazGlass clear = BazGlass(
    blur: 4,
    rim: 14,
    bend: 26,
    fringe: 0.14,
    vivid: 1.5,
    tint: 0.30,
    solid: 0.62,
    shine: 0.60,
    shade: 0.18,
    lift: false,
  );
}

/// Ready-made Baz looks for the pieces Brusk actually draws.
///
/// The Flutter side has no shader, so these reproduce the recipes with what
/// `BackdropFilter` + `BoxDecoration` can express: the blur, the saturate
/// boost, the 1px inner rim, the 1px top highlight and the drop shadow.
class BazSurfaces {
  const BazSurfaces._();

  /// Translucent fill for a glass surface.
  static Color fill(Brightness b) => b == Brightness.dark
      ? const Color(0x73141822) // rgba(20,24,34,.45)
      : const Color(0x8CFFFFFF); // rgba(255,255,255,.55)

  static Color rim(Brightness b) => b == Brightness.dark
      ? const Color(0x42FFFFFF) // rgba(255,255,255,.26)
      : const Color(0xD9FFFFFF);

  static Color highlight(Brightness b) => b == Brightness.dark
      ? const Color(0x73FFFFFF) // rgba(255,255,255,.45)
      : const Color(0xF2FFFFFF);

  static Color shadow(Brightness b) => b == Brightness.dark
      ? const Color(0x59000000) // rgba(0,0,0,.35)
      : const Color(0x290D1220);

  /// Aurora backdrop stops — `Look.clouds` with the `SECRET` tints.
  static List<Color> aurora(Brightness b) => b == Brightness.dark
      ? const [
          Color(0x8C5B36E8), // rgba(91,54,232,.55)
          Color(0x47FFB020), // rgba(255,176,32,.28)
          Color(0x4D0A8FA8), // rgba(10,143,168,.30)
        ]
      : const [Color(0x385B36E8), Color(0x4DFFB020), Color(0x2E0A8FA8)];

  /// Radii Baz uses for the three glass shapes.
  static const double barRadius = 26;
  static const double sheetRadius = 28;
  static const double tileRadius = 16;

  /// A `BoxDecoration` implementing the Baz glass look.
  static BoxDecoration glass({
    required Brightness brightness,
    double radius = barRadius,
    bool withShadow = true,
  }) {
    return BoxDecoration(
      color: fill(brightness),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: rim(brightness), width: 1),
      boxShadow: withShadow
          ? [
              BoxShadow(
                color: shadow(brightness),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ]
          : null,
    );
  }

  /// The 3-stop logo gradient (`ic_logo`).
  static const LinearGradient logoGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFFFE2A0), Color(0xFFFFB931), Color(0xFFFF7A2F)],
    stops: [0.0, 0.45, 1.0],
  );

  /// Selection highlight Baz paints over text (`::selection`).
  static const Color selection = Color(0x6BFFB020); // rgba(255,176,32,.42)

  /// The purple bloom behind the brand mark (`$ic_back_glow__0`).
  static const Color brandGlow = Color(0x5B5B36E8);
}

/// Font stacks. Inter for Latin, Vazirmatn for Kurdish/Arabic — the same two
/// families Baz ships in `assets/fonts/`.
class BazFonts {
  const BazFonts._();

  static const String latin = 'Inter';
  static const String kurdish = 'Vazirmatn';
}
