// BRUSK 4K — landscape dashboard.
//
// Portrait keeps the existing shell in `dashboard_screen.dart` untouched. When
// the phone is rotated this file takes over and draws the wide layout:
//
//   ┌────┬──────────────────────────────────────────────────┐
//   │    │ wordmark │ chips │ search │ layout │   clock     │
//   │rail├──────────────────────────────────────────────────┤
//   │    │   grid of channels / movies  │  preview panel   │
//   └────┴──────────────────────────────────────────────────┘
//
// Everything sits on a 400-unit-tall canvas that scales to the screen, so the
// composition keeps its proportions from a small phone to a tablet.
//
// Only real data is shown. The mock-up's guide/progress block has no EPG
// behind it in this app, so the preview panel carries the channel group, the
// quality badge and the next channel in the queue; movie rows use the rating,
// year and plot that the bundled catalogue already packs into `description`.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' as intl;

import '../../core/theme.dart';
import '../../core/time_and_quality.dart';
import '../../l10n/app_strings.dart';
import '../../providers/app_locale_provider.dart';
import '../../providers/channel_library_provider.dart';
import '../../providers/ui_settings_provider.dart';
import '../../services/channel_classifier.dart';
import '../../services/playlist_service.dart';
import '../../services/settings_service.dart';
import '../../widgets/channel_logo_image.dart';
import '../../widgets/kobani_wordmark.dart';

// ═════════════════════════════ THEME ═════════════════════════════

const _kBg = Color(0xFF06080D);
const _kLine = Color(0x14FFFFFF);
const _kLineSoft = Color(0x0AFFFFFF);
const _kText = Color(0xFFF4F6FA);
const _kMuted = Color(0xFF9AA3B5);
const _kDim = Color(0xFF636C80);
const _kInk = Color(0xFF0A0C12);
const _kAmbientBlue = Color(0xFF345CBE);

/// Radii scale. One ladder instead of a different number on every widget —
/// outer surfaces are round, inner chips are tighter, and nothing in between
/// fights the eye.
const _rHero = 22.0;
const _rPanel = 20.0;
const _rCard = 16.0;
const _rControl = 12.0;
const _rChip = 11.0;

/// Vertical rhythm. Spacing is chosen from this ladder so unrelated rows still
/// line up with each other.
const _g1 = 4.0;
const _g2 = 8.0;
const _g3 = 12.0;

extension _Alpha on Color {
  /// The same colour at a new opacity (0..1).
  Color o(double opacity) => withValues(alpha: opacity.clamp(0.0, 1.0));
}

/// The surface every panel shares: a very slight top-down light fall so large
/// areas read as one sheet instead of flat black, plus a hairline edge.
BoxDecoration _surface({
  double radius = _rPanel,
  Color? line,
  bool raised = false,
}) =>
    BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: line ?? _kLine),
      gradient: _vertical(
        raised
            ? const [Color(0xFF161B26), Color(0xFF0D1017)]
            : const [Color(0xFF12161F), Color(0xFF0B0E14)],
      ),
    );

const _weights = <int, FontWeight>{
  500: FontWeight.w500,
  600: FontWeight.w600,
  700: FontWeight.w700,
  800: FontWeight.w800,
};

/// Text factory for the canvas. Sizes are canvas units, so they ride along
/// with the [FittedBox] scale. Sorani Kurdish switches to the Rabar face the
/// rest of the app uses; every other language keeps the platform font.
class _Kit {
  _Kit(this.s) : _kurdish = s.locale.languageCode == 'ckb';

  final AppStrings s;
  final bool _kurdish;

  TextStyle call(
    double size, {
    int w = 700,
    Color color = _kText,
    double spacing = 0,
    double? height,
    bool tabular = false,
  }) {
    final style = TextStyle(
      fontSize: size,
      color: color,
      letterSpacing: spacing,
      height: height,
      fontWeight: _weights[w] ?? FontWeight.w700,
      leadingDistribution: TextLeadingDistribution.even,
      fontFeatures: tabular ? const [ui.FontFeature.tabularFigures()] : null,
    );
    return _kurdish ? style.copyWith(fontFamily: AppTheme.rabarFontFamily) : style;
  }
}

LinearGradient _vertical(List<Color> colors) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: colors,
    );

LinearGradient _diagonal(List<Color> colors) => LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: colors,
    );

/// A lighter partner for the accent gradient. The app stores one accent colour
/// per preset, so the second stop is derived from it instead of a second hue.
Color _lighter(Color base, [double amount = 0.32]) =>
    Color.lerp(base, const Color(0xFFFFFFFF), amount) ?? base;

// ═════════════════════════════ ICONS ═════════════════════════════
// 24x24 line icons. '*' = filled only, '+' = filled and outlined.

const Map<String, List<String>> _icons = {
  'tv': [
    'M6.5 7h11a3.5 3.5 0 0 1 3.5 3.5v6a3.5 3.5 0 0 1-3.5 3.5h-11a3.5 3.5 0 0 1-3.5-3.5v-6a3.5 3.5 0 0 1 3.5-3.5z',
    'M8 3.5 12 7l4-3.5',
    '*M10.4 10.8v5.4l4.4-2.7z',
  ],
  'film': [
    'M6 4h12a3 3 0 0 1 3 3v10a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3V7a3 3 0 0 1 3-3z',
    'M7.5 4v16M16.5 4v16M3 9h4.5M3 15h4.5M16.5 9H21M16.5 15H21',
  ],
  'trophy': [
    'M8 4h8v6a4 4 0 0 1-8 0zM8 6H4.5v1.5A3.5 3.5 0 0 0 8 11M16 6h3.5v1.5A3.5 3.5 0 0 1 16 11',
    'M12 14v3M8 20h8M9.5 17h5v3h-5z',
  ],
  'heart': [
    'M12 20s-7.6-4.5-9.1-9.3C1.9 7.4 4.1 4.5 7.3 4.5c2 0 3.6 1.1 4.7 2.8 1.1-1.7 2.7-2.8 4.7-2.8 3.2 0 5.4 2.9 4.4 6.2C19.6 15.5 12 20 12 20z',
  ],
  'gear': [
    'M4 7h6M14 7h6',
    'M10 7a2 2 0 1 0 4 0a2 2 0 1 0-4 0z',
    'M4 17h2M10 17h10',
    'M6 17a2 2 0 1 0 4 0a2 2 0 1 0-4 0z',
  ],
  'search': [
    'M4.2 11a6.8 6.8 0 1 0 13.6 0a6.8 6.8 0 1 0-13.6 0z',
    'm20 20-4.2-4.2',
  ],
  'close': ['M6 6l12 12M18 6 6 18'],
  'split': [
    'M6 4h12a3 3 0 0 1 3 3v10a3 3 0 0 1-3 3H6a3 3 0 0 1-3-3V7a3 3 0 0 1 3-3z',
    'M13.5 4v16',
  ],
  'grid': [
    'M5.3 3.5h3.4a1.8 1.8 0 0 1 1.8 1.8v3.4a1.8 1.8 0 0 1-1.8 1.8H5.3a1.8 1.8 0 0 1-1.8-1.8V5.3a1.8 1.8 0 0 1 1.8-1.8z',
    'M15.3 3.5h3.4a1.8 1.8 0 0 1 1.8 1.8v3.4a1.8 1.8 0 0 1-1.8 1.8h-3.4a1.8 1.8 0 0 1-1.8-1.8V5.3a1.8 1.8 0 0 1 1.8-1.8z',
    'M5.3 13.5h3.4a1.8 1.8 0 0 1 1.8 1.8v3.4a1.8 1.8 0 0 1-1.8 1.8H5.3a1.8 1.8 0 0 1-1.8-1.8v-3.4a1.8 1.8 0 0 1 1.8-1.8z',
    'M15.3 13.5h3.4a1.8 1.8 0 0 1 1.8 1.8v3.4a1.8 1.8 0 0 1-1.8 1.8h-3.4a1.8 1.8 0 0 1-1.8-1.8v-3.4a1.8 1.8 0 0 1 1.8-1.8z',
  ],
  'play': ['*M7.5 4.8v14.4L19.5 12z'],
  'star': ['*M12 3.6l2.5 5.1 5.6.8-4 3.9.9 5.6-5-2.6-5 2.6.9-5.6-4-3.9 5.6-.8z'],
  'expand': ['M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5'],
};

final Map<String, Path> _pathCache = {};

final _numberToken = RegExp(r'[MmLlHhVvCcSsQqAaZz]|[-+]?(?:\d*\.\d+|\d+\.?)');
final _commandLetter = RegExp(r'[A-Za-z]');

/// Minimal SVG path reader covering the commands used by [_icons].
///
/// A malformed path returns an empty shape instead of throwing: a broken
/// decoration must never take a frame down.
Path _svgPath(String d) {
  final cached = _pathCache[d];
  if (cached != null) return cached;

  final path = Path();
  try {
    final tokens = _numberToken.allMatches(d).map((m) => m[0]!).toList();
    var i = 0;
    var cmd = '';
    var x = 0.0, y = 0.0, startX = 0.0, startY = 0.0;
    double? ctrlX, ctrlY;
    double n() => double.parse(tokens[i++]);

    while (i < tokens.length) {
      if (_commandLetter.hasMatch(tokens[i])) cmd = tokens[i++];
      final rel = cmd == cmd.toLowerCase();
      final bx = rel ? x : 0.0;
      final by = rel ? y : 0.0;
      var keepControl = false;

      switch (cmd.toUpperCase()) {
        case 'M':
          x = bx + n();
          y = by + n();
          path.moveTo(x, y);
          startX = x;
          startY = y;
          // Every following coordinate pair is a line, per the SVG spec.
          cmd = rel ? 'l' : 'L';
        case 'L':
          x = bx + n();
          y = by + n();
          path.lineTo(x, y);
        case 'H':
          x = bx + n();
          path.lineTo(x, y);
        case 'V':
          y = by + n();
          path.lineTo(x, y);
        case 'C':
        case 'S':
          final smooth = cmd.toUpperCase() == 'S';
          final x1 = smooth ? (ctrlX == null ? x : 2 * x - ctrlX) : bx + n();
          final y1 = smooth ? (ctrlY == null ? y : 2 * y - ctrlY) : by + n();
          final x2 = bx + n(), y2 = by + n(), ex = bx + n(), ey = by + n();
          path.cubicTo(x1, y1, x2, y2, ex, ey);
          ctrlX = x2;
          ctrlY = y2;
          x = ex;
          y = ey;
          keepControl = true;
        case 'Q':
          final x1 = bx + n(), y1 = by + n(), ex = bx + n(), ey = by + n();
          path.quadraticBezierTo(x1, y1, ex, ey);
          x = ex;
          y = ey;
        case 'A':
          final rx = n(), ry = n(), rotation = n(), large = n(), sweep = n();
          final ex = bx + n(), ey = by + n();
          if (rx > 0 && ry > 0) {
            path.arcToPoint(
              Offset(ex, ey),
              radius: Radius.elliptical(rx, ry),
              rotation: rotation,
              largeArc: large != 0,
              clockwise: sweep != 0,
            );
          } else {
            path.lineTo(ex, ey);
          }
          x = ex;
          y = ey;
        case 'Z':
          path.close();
          x = startX;
          y = startY;
      }
      if (!keepControl) ctrlX = ctrlY = null;
    }
  } catch (_) {
    // Leave whatever was built so far; an empty path just draws nothing.
  }

  _pathCache[d] = path;
  return path;
}

class _Ico extends StatelessWidget {
  const _Ico(this.name, {this.size = 20, this.color = _kText, this.filled = false});

  final String name;
  final double size;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _IconPainter(name, color, filled),
      );
}

class _IconPainter extends CustomPainter {
  _IconPainter(this.name, this.color, this.filled);

  final String name;
  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    canvas.scale(size.width / 24);
    final fill = Paint()..color = color;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final d in _icons[name] ?? const <String>[]) {
      final onlyFill = d.startsWith('*');
      final both = d.startsWith('+');
      final path = _svgPath(onlyFill || both ? d.substring(1) : d);
      if (onlyFill || both || filled) canvas.drawPath(path, fill);
      if (!onlyFill) canvas.drawPath(path, stroke);
    }
  }

  @override
  bool shouldRepaint(_IconPainter old) =>
      old.name != name || old.color != color || old.filled != filled;
}

// ═════════════════════════ PAINTERS ═════════════════════════

/// Soft elliptical glow, the canvas equivalent of a CSS radial-gradient.
void _paintGlow(
  Canvas canvas,
  Size size,
  Offset centre,
  double rx,
  double ry,
  List<Color> colors, [
  List<double>? stops,
]) {
  if (rx <= 0 || ry <= 0) return;
  canvas.save();
  canvas.translate(centre.dx, centre.dy);
  canvas.scale(rx, ry);
  canvas.drawRect(
    Rect.fromLTRB(
      -centre.dx / rx,
      -centre.dy / ry,
      (size.width - centre.dx) / rx,
      (size.height - centre.dy) / ry,
    ),
    Paint()..shader = ui.Gradient.radial(Offset.zero, 1, colors, stops),
  );
  canvas.restore();
}

/// Two ambient blooms behind the whole page: accent top-right, blue
/// bottom-left. Replaces the mock-up's fixed CSS background.
class _AmbientPainter extends CustomPainter {
  _AmbientPainter(this.accent);

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.height / 400;
    _paintGlow(
      canvas,
      size,
      Offset(size.width * .88, -size.height * .08),
      420 * k,
      260 * k,
      [accent.o(.17), accent.o(0)],
      const [0, .7],
    );
    _paintGlow(
      canvas,
      size,
      Offset(size.width * .06, size.height * 1.12),
      380 * k,
      260 * k,
      [_kAmbientBlue.o(.13), _kAmbientBlue.o(0)],
      const [0, .7],
    );
  }

  @override
  bool shouldRepaint(_AmbientPainter old) => old.accent != accent;
}

/// Colour bloom behind a channel logo on its card. [strength] lets the
/// selected card bloom a little harder without changing its hue.
class _PlateGlow extends CustomPainter {
  _PlateGlow(this.tint, {this.strength = 1});

  final Color tint;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) => _paintGlow(
        canvas,
        size,
        Offset(size.width * .5, size.height * .52),
        size.width * .66,
        size.height * .92,
        [tint.o((.24 * strength).clamp(0.0, .5)), tint.o(0)],
      );

  @override
  bool shouldRepaint(_PlateGlow old) =>
      old.tint != tint || old.strength != strength;
}

/// Slow drifting colour clouds that stand in for the video feed. There is no
/// stream behind the preview panel — it opens the real player when tapped.
class _VideoBackdrop extends StatefulWidget {
  const _VideoBackdrop({required this.tint, this.running = true});

  final Color tint;
  final bool running;

  @override
  State<_VideoBackdrop> createState() => _VideoBackdropState();
}

class _VideoBackdropState extends State<_VideoBackdrop>
    with SingleTickerProviderStateMixin {
  /// The painter reads seconds off an unbounded controller, so one long
  /// animation covers the whole session instead of restarting every cycle.
  static const double _end = 100000;

  late final AnimationController _seconds = AnimationController.unbounded(vsync: this);

  void _play() => _seconds.animateTo(
        _end,
        duration: Duration(seconds: (_end - _seconds.value).round()),
      );

  @override
  void initState() {
    super.initState();
    if (widget.running) _play();
  }

  @override
  void didUpdateWidget(_VideoBackdrop old) {
    super.didUpdateWidget(old);
    if (widget.running != old.running) {
      widget.running ? _play() : _seconds.stop();
    }
  }

  @override
  void dispose() {
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
        child: CustomPaint(
          size: Size.infinite,
          painter: _BackdropPainter(_seconds, widget.tint),
        ),
      );
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.time, this.tint) : super(repaint: time);

  final Animation<double> time;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF05070B));
    final blur = 30 * size.height / 168;

    void blob(Rect r, Color color, double opacity, double seconds,
        {bool reverse = false}) {
      var phase = (time.value / seconds) % 2;
      if (phase > 1) phase = 2 - phase;
      if (reverse) phase = 1 - phase;
      final e = Curves.easeInOut.transform(phase.clamp(0.0, 1.0));
      final grow = 1 + .18 * e;
      final centre = r.center + Offset(r.width * .14 * e, r.height * .10 * e);
      _paintGlow(
        canvas,
        size,
        centre,
        r.width / 2 * grow + blur * 1.6,
        r.height / 2 * grow + blur * 1.6,
        [
          color.o(opacity),
          color.o(opacity * .9),
          color.o(opacity * .5),
          color.o(opacity * .15),
          color.o(0),
        ],
        const [0, .35, .62, .82, 1],
      );
    }

    final w = size.width, h = size.height;
    blob(Rect.fromLTWH(-.08 * w, -.28 * h, .62 * w, h), tint, .6, 9);
    blob(Rect.fromLTWH(.55 * w, .45 * h, .55 * w, .9 * h), tint, .38, 11,
        reverse: true);
    blob(Rect.fromLTWH(.48 * w, -.20 * h, .40 * w, .6 * h), _kAmbientBlue, .28, 13);

    final veil = const Color(0xFF05070B);
    _paintGlow(canvas, size, Offset(w * .5, h * .5), w * .75, h * .85,
        [veil.o(.55), veil.o(.2)]);
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.tint != tint;
}

// ═════════════════════════ SMALL WIDGETS ═════════════════════════

/// The three bouncing bars on the selected card.
class _Equalizer extends StatefulWidget {
  const _Equalizer({required this.color, this.running = true});

  final Color color;
  final bool running;

  @override
  State<_Equalizer> createState() => _EqualizerState();
}

class _EqualizerState extends State<_Equalizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.running) _c.repeat();
  }

  @override
  void didUpdateWidget(_Equalizer old) {
    super.didUpdateWidget(old);
    if (widget.running != old.running) {
      widget.running ? _c.repeat() : _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static double _height(double t) {
    final v = t < .7 ? t / .7 : 2 - t / .7;
    return 3 + 7 * Curves.easeInOut.transform(v.clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 10,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, offset) in const [0.0, .45, .2].indexed) ...[
                if (i > 0) const SizedBox(width: 2),
                Container(
                  width: 2.5,
                  height: _height((_c.value * 1.4 + offset) % 1.4),
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 5,
            height: 5,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: .8,
              height: 1,
              color: Colors.white,
            ),
          ),
        ]),
      );
}

class _QualityTag extends StatelessWidget {
  const _QualityTag(this.quality);

  final String quality;

  @override
  Widget build(BuildContext context) {
    final gold = quality == '4K';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        color: gold ? null : Colors.white.o(.09),
        gradient:
            gold ? _diagonal(const [Color(0xFFFFDC85), Color(0xFFE5A120)]) : null,
      ),
      child: Text(
        quality,
        style: TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          letterSpacing: .4,
          height: 1,
          color: gold ? const Color(0xFF1D1403) : const Color(0xFFC7CEDB),
        ),
      ),
    );
  }
}

/// Cards slide up one after another when a list appears.
class _FadeUp extends StatefulWidget {
  const _FadeUp({
    required this.index,
    required this.animate,
    required this.child,
  });

  final int index;
  final bool animate;
  final Widget child;

  @override
  State<_FadeUp> createState() => _FadeUpState();
}

class _FadeUpState extends State<_FadeUp> {
  // Captured once: whether the list was fresh when this card was built. Cards
  // that scroll into view later must not replay the entrance.
  late final bool _animate = widget.animate;

  @override
  Widget build(BuildContext context) {
    if (!_animate) return widget.child;
    final delay = widget.index * 22;
    final total = 320 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: Curves.ease),
      builder: (context, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 8 * (1 - v)), child: child),
      ),
      child: widget.child,
    );
  }
}

/// A canvas 400 units tall that scales to whatever space it is given.
///
/// The unit is driven by height alone so every screen shows the same vertical
/// composition, and the canvas is exactly as wide as the space allows at that
/// scale — a tablet gets a wider canvas (and therefore more grid columns)
/// instead of a letterboxed phone layout with empty bands at the sides.
class _DesignCanvas extends StatelessWidget {
  const _DesignCanvas({required this.builder});

  final Widget Function(BuildContext context, Size size) builder;

  static const double _designHeight = 400;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          if (box.maxHeight <= 0 || box.maxWidth <= 0) {
            return const SizedBox.shrink();
          }
          final scale = box.maxHeight / _designHeight;
          if (scale <= 0) return const SizedBox.shrink();
          // Canvas width in design units, clamped below so an extremely wide,
          // short window cannot collapse the shell into unreadable slivers.
          final width = math.max(box.maxWidth / scale, _designHeight * 4 / 3);
          final size = Size(width, box.maxHeight / scale);
          return FittedBox(
            fit: BoxFit.fitWidth,
            alignment: Alignment.topCenter,
            child: SizedBox.fromSize(size: size, child: builder(context, size)),
          );
        },
      );
}

// ═════════════════════════════ DATA ═════════════════════════════

/// Facts the bundled movie catalogue packs into `description`: the first line
/// is `year  ·  ★ rating`, everything after it is the plot.
class _Meta {
  const _Meta(this.rating, this.year, this.plot);

  final String? rating;
  final String? year;
  final String plot;
}

final _ratingPattern = RegExp(r'★\s*([0-9]+(?:\.[0-9]+)?)');
final _yearPattern = RegExp(r'\b(19|20)\d{2}\b');

_Meta _metaOf(Channel c) {
  final raw = (c.description ?? '').trim();
  if (raw.isEmpty) return const _Meta(null, null, '');
  final lines = raw.split('\n');
  final head = lines.first;
  final rating = _ratingPattern.firstMatch(head)?.group(1);
  final year = _yearPattern.firstMatch(head)?.group(0);
  // A description without a meta line is just a plot.
  final hasMeta = rating != null || year != null;
  final plot = hasMeta ? lines.skip(1).join(' ').trim() : raw;
  return _Meta(rating, year, plot);
}

/// A stable per-channel colour so every card glows in its own hue instead of
/// thirty identical accent cards. Derived from the channel name, so it never
/// changes between launches.
Color _tintOf(Channel c) {
  final hue = (c.name.hashCode.abs() % 360).toDouble();
  return HSLColor.fromAHSL(1, hue, .5, .56).toColor();
}

/// Stand-in for a film whose poster is missing or still loading: the card's
/// own tinted gradient, so the grid never shows an empty hole.
Widget _posterFallback(Channel c) => DecoratedBox(
  decoration: BoxDecoration(gradient: _vertical([_tintOf(c).o(.55), const Color(0xFF0E1118)])),
  child: Center(child: _Ico('film', size: 26, color: Colors.white.o(.32))),
);

/// Everything the page needs for the section that is on screen.
class _PageData {
  const _PageData({
    required this.items,
    required this.chips,
    required this.counts,
    required this.numbers,
    required this.selected,
  });

  /// Rows the grid shows right now (category + search applied).
  final List<Channel> items;

  /// Category chips as (key, label); empty when a section has no categories.
  final List<(String, String)> chips;

  /// How many channels each chip holds, ignoring the search field.
  final Map<String, int> counts;

  /// Playlist number per channel URL, taken from the unfiltered list so a
  /// channel keeps its number while a filter narrows the grid.
  final Map<String, int> numbers;

  final Channel? selected;
}

// ═════════════════════════════ SCREEN ═════════════════════════════

class LandscapeDashboard extends ConsumerStatefulWidget {
  const LandscapeDashboard({
    super.key,
    required this.channels,
    required this.onOpenChannel,
    required this.onOpenSettings,
    this.banner,
    this.initialSection = liveSection,
  });

  /// Keys the rail uses and the parent passes in.
  static const String liveSection = 'live';
  static const String moviesSection = 'movies';
  static const String sportSection = 'sport';
  static const String favoritesSection = 'fav';

  /// The flat channel list the dashboard already loaded.
  final List<Channel> channels;

  final ValueChanged<Channel> onOpenChannel;

  final Future<void> Function() onOpenSettings;

  /// Optional strip under the canvas (the owner's announcement ticker).
  final Widget? banner;

  /// Section shown first; one of the four keys above.
  final String initialSection;

  @override
  ConsumerState<LandscapeDashboard> createState() => _LandscapeDashboardState();
}

class _LandscapeDashboardState extends ConsumerState<LandscapeDashboard> {
  static const _splitLayout = 'split';
  static const _gridLayout = 'grid';

  late String _section = widget.initialSection;
  String _layout = _splitLayout;

  final Map<String, String> _category = {
    LandscapeDashboard.liveSection: 'all',
    LandscapeDashboard.moviesSection: 'all',
    LandscapeDashboard.sportSection: 'all',
    LandscapeDashboard.favoritesSection: 'all',
  };
  final Map<String, String> _selectedUrl = {
    LandscapeDashboard.liveSection: '',
    LandscapeDashboard.moviesSection: '',
    LandscapeDashboard.sportSection: '',
    LandscapeDashboard.favoritesSection: '',
  };

  String _query = '';
  bool _searchOpen = false;

  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _scroll = ScrollController();

  Timer? _clockTimer;
  Timer? _toastTimer;
  String? _toast;
  bool _toastVisible = false;

  /// Bumped whenever the visible list is replaced, so the grid gets a fresh
  /// key and starts from the top with its entrance animation.
  int _listVersion = 0;
  DateTime _listShownAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    // The clock in the top bar only needs to move once a minute; ten seconds
    // keeps it honest without rebuilding a scrolling grid constantly.
    _clockTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(LandscapeDashboard old) {
    super.didUpdateWidget(old);
    if (old.initialSection != widget.initialSection) {
      _section = widget.initialSection;
      _query = '';
      _searchOpen = false;
      _search.clear();
      _listVersion++;
      _listShownAt = DateTime.now();
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _toastTimer?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ─────────── actions ───────────

  void _clearSearch() {
    _query = '';
    _searchOpen = false;
    _search.clear();
  }

  void _listChanged() {
    _listVersion++;
    _listShownAt = DateTime.now();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
    });
  }

  void _openSection(String id) {
    if (id == _section) return;
    HapticFeedback.selectionClick();
    setState(() {
      _section = id;
      _clearSearch();
      _listChanged();
    });
  }

  void _pickCategory(String key) {
    if ((_category[_section] ?? 'all') == key && _query.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _category[_section] = key;
      _clearSearch();
      _listChanged();
    });
  }

  void _setLayout(String value) {
    if (_layout == value) return;
    HapticFeedback.selectionClick();
    setState(() {
      _layout = value;
      _listChanged();
    });
  }

  void _toggleSearch() {
    setState(() {
      if (_searchOpen) {
        _clearSearch();
        _listChanged();
      } else {
        _searchOpen = true;
      }
    });
    if (_searchOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    }
  }

  /// A card tap selects the channel. In the split layout the preview panel is
  /// the focus, so a second tap starts playback; in the grid layout one tap is
  /// enough, because there is no preview to look at.
  void _itemTapped(Channel c) {
    final again = _selectedUrl[_section] == c.url;
    setState(() => _selectedUrl[_section] = c.url);
    if (_layout == _gridLayout || again) widget.onOpenChannel(c);
  }

  void _toggleFavorite(Channel c, AppStrings s) {
    final wasFavorite = ref.read(favoritesProvider).any((f) => f.url == c.url);
    ref.read(favoritesProvider.notifier).toggle(c);
    _showToast('${c.name} · ${wasFavorite ? s.unfavoriteChannel : s.favoriteChannel}');
  }

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() {
      _toast = message;
      _toastVisible = true;
    });
    _toastTimer = Timer(const Duration(milliseconds: 1700), () {
      if (mounted) setState(() => _toastVisible = false);
    });
  }

  // ─────────── data ───────────

  /// The channels a section holds, before category and search filtering.
  List<Channel> _poolFor(String section, List<Channel> favorites) {
    final all = widget.channels;
    return switch (section) {
      LandscapeDashboard.moviesSection =>
        all.where(ChannelClassifier.isMovieChannel).toList(),
      LandscapeDashboard.sportSection =>
        all.where(ChannelClassifier.isSportChannel).toList(),
      LandscapeDashboard.favoritesSection => favorites,
      // Live TV is everything that is neither a film nor a sport channel —
      // the same split the portrait dashboard's tabs use.
      _ => all
          .where((c) =>
              !ChannelClassifier.isMovieChannel(c) &&
              !ChannelClassifier.isSportChannel(c))
          .toList(),
    };
  }

  _PageData _dataFor(String section, List<Channel> favorites, AppStrings s) {
    final pool = _poolFor(section, favorites);
    final category = _category[section] ?? 'all';

    // Chips: every group the section holds, news first — the order the
    // portrait dashboard already uses for its category row.
    final groups = <String>{};
    for (final c in pool) {
      final g = c.group.trim();
      if (g.isNotEmpty) groups.add(g);
    }
    final ordered = ChannelClassifier.newsFirst(groups.toList());

    final chips = section == LandscapeDashboard.favoritesSection
        ? const <(String, String)>[]
        : <(String, String)>[('all', s.allLabel), for (final g in ordered) (g, g)];

    final counts = <String, int>{
      'all': pool.length,
      for (final g in ordered) g: pool.where((c) => c.group.trim() == g).length,
    };

    final inCategory = category == 'all'
        ? pool
        : pool.where((c) => c.group.trim() == category).toList();

    // A search looks across the whole section: hiding a match because it sits
    // in another category would be a puzzle, not a feature.
    final q = _query.trim().toLowerCase();
    final items = q.isEmpty
        ? inCategory
        : pool
            .where((c) =>
                c.name.toLowerCase().contains(q) ||
                c.group.toLowerCase().contains(q))
            .toList();

    final numbers = <String, int>{};
    if (section != LandscapeDashboard.moviesSection) {
      for (var i = 0; i < pool.length; i++) {
        numbers[pool[i].url] = i + 1;
      }
    }

    final wanted = _selectedUrl[section] ?? '';
    final selected = items.isEmpty
        ? null
        : items.firstWhere((c) => c.url == wanted, orElse: () => items.first);

    return _PageData(
      items: items,
      chips: chips,
      counts: counts,
      numbers: numbers,
      selected: selected,
    );
  }

  // ═══════════════════════════ BUILD ═══════════════════════════

  @override
  Widget build(BuildContext context) {
    final s = AppStrings(ref.watch(appLocaleProvider));
    final settings =
        ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    final favorites = ref.watch(favoritesProvider);

    final accent = AppTheme.accentColor(settings.gradientPreset);
    final accent2 = _lighter(accent);
    final t = _Kit(s);
    final data = _dataFor(_section, favorites, s);

    return Scaffold(
      backgroundColor: _kBg,
      resizeToAvoidBottomInset: false,
      body: MediaQuery(
        // The canvas scales itself, so the system text scale would only break
        // its proportions.
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _AmbientPainter(accent)),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  Expanded(
                    child: _DesignCanvas(
                      builder: (context, size) => _page(
                        t,
                        s,
                        settings,
                        accent,
                        accent2,
                        data,
                        favorites,
                      ),
                    ),
                  ),
                  if (widget.banner != null) widget.banner!,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _page(
    _Kit t,
    AppStrings s,
    AppSettingsData settings,
    Color accent,
    Color accent2,
    _PageData data,
    List<Channel> favorites,
  ) =>
      Stack(
        children: [
          Positioned(
            left: 10,
            top: 10,
            bottom: 10,
            width: 68,
            child: _rail(t, s, accent, accent2),
          ),
          // The header is one calm band: brand + section on the left, controls
          // on the right. The category chips used to sit between them, which
          // turned the top of the screen into a wall of controls; they now get
          // a quiet row of their own underneath.
          Positioned(
            left: 86,
            right: 14,
            top: 6,
            height: 52,
            child: _topBar(t, s, settings, accent, data),
          ),
          Positioned(
            left: 86,
            right: 14,
            top: 58,
            height: 30,
            child: _chipsRow(t, s, data, accent),
          ),
          Positioned(
            left: 86,
            right: 14,
            top: 96,
            bottom: 0,
            child: _browse(
              t,
              s,
              settings,
              accent,
              accent2,
              data,
              favorites,
            ),
          ),
          _toastLayer(),
        ],
      );

  // ─────────── side rail ───────────

  /// Geometry shared by the rail items and the sliding active pill, so a new
  /// item can be added without re-measuring anything by hand.
  static const double _railItemHeight = 50;
  static const double _railItemGap = 4;

  /// One rail entry: icon over a small label. The active look is painted by
  /// the rail behind it (one pill that slides between items) rather than by a
  /// per-item background, which reads as a single object moving instead of two
  /// separate boxes blinking.
  Widget _railItem(
    _Kit t, {
    required String icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
    required Color accent,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: _railItemHeight,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _Ico(icon, size: 19, color: active ? accent : _kMuted),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: t(
                  8.5,
                  w: active ? 700 : 600,
                  spacing: .1,
                  color: active ? _kText : _kDim,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rail(_Kit t, AppStrings s, Color accent, Color accent2) {
    final entries = <(String, String, String Function(AppStrings))>[
      (LandscapeDashboard.liveSection, 'tv', (a) => a.navLiveTv),
      (LandscapeDashboard.moviesSection, 'film', (a) => a.navMovies),
      (LandscapeDashboard.sportSection, 'trophy', (a) => a.navSport),
      (LandscapeDashboard.favoritesSection, 'heart', (a) => a.navFavorites),
    ];

    final activeIndex = entries.indexWhere((e) => e.$1 == _section);
    final step = _railItemHeight + _railItemGap;

    return Container(
      padding: const EdgeInsets.fromLTRB(3, 10, 3, 10),
      decoration: _surface(radius: _rPanel),
      child: Column(
        children: [
          // Brand chip.
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(_rControl + 2),
              gradient: _diagonal([accent, accent2]),
            ),
            child: Image.asset(
              'assets/images/brusk_app_icon.png',
              height: 22,
              filterQuality: FilterQuality.medium,
              // The brand asset ships with the app, but a missing file must
              // not leave an empty chip.
              errorBuilder: (_, __, ___) => _Ico('tv', size: 19, color: Colors.white),
            ),
          ),
          const SizedBox(height: 14),
          // The sliding pill lives in a Stack with the four entries; it is
          // positioned from the active index so it glides between them.
          SizedBox(
            height: entries.length * step - _railItemGap,
            child: Stack(
              children: [
                if (activeIndex >= 0)
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 230),
                    curve: Curves.easeOutCubic,
                    top: activeIndex * step,
                    height: _railItemHeight,
                    left: 0,
                    right: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: accent.o(.15),
                        borderRadius: BorderRadius.circular(_rCard - 2),
                        border: Border.all(color: accent.o(.28)),
                      ),
                    ),
                  ),
                Column(
                  children: [
                    for (final (i, e) in entries.indexed) ...[
                      if (i > 0) const SizedBox(height: _railItemGap),
                      _railItem(
                        t,
                        icon: e.$2,
                        label: e.$3(s),
                        active: _section == e.$1,
                        accent: accent,
                        onTap: () => _openSection(e.$1),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const Spacer(),
          Container(width: 24, height: 1, color: _kLineSoft),
          const SizedBox(height: 6),
          _railItem(
            t,
            icon: 'gear',
            label: s.settingsTooltip,
            active: false,
            accent: accent,
            onTap: () => widget.onOpenSettings(),
          ),
        ],
      ),
    );
  }

  // ─────────── top bar ───────────

  Widget _topBar(
    _Kit t,
    AppStrings s,
    AppSettingsData settings,
    Color accent,
    _PageData data,
  ) {
    final now = DateTime.now();
    final clock = TimeFormat.clock(now, use12Hour: settings.clock12h);
    final date = intl.DateFormat('EEE d MMM').format(now);

    return Row(
      children: [
        const KobaniWordmark(height: 14),
        const SizedBox(width: 12),
        Container(width: 1, height: 18, color: Colors.white.o(.10)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            _sectionTitle(s),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t(16, w: 800, spacing: -.25),
          ),
        ),
        const SizedBox(width: _g3),
        // Controls sit in one shallow capsule so they read as a single object
        // rather than three loose buttons.
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Colors.white.o(.032),
            borderRadius: BorderRadius.circular(_rChip + 3),
            border: Border.all(color: _kLineSoft),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _searchBox(t, s, accent),
              const SizedBox(width: 2),
              _layoutToggle(),
              const SizedBox(width: 2),
              _clockChip(t, clock, date),
            ],
          ),
        ),
      ],
    );
  }

  String _sectionTitle(AppStrings s) => switch (_section) {
        LandscapeDashboard.moviesSection => s.navMovies,
        LandscapeDashboard.sportSection => s.navSport,
        LandscapeDashboard.favoritesSection => s.navFavorites,
        _ => s.navLiveTv,
      };

  /// Clock + date, padded to a fixed width so the control capsule does not
  /// jitter as the digits change.
  Widget _clockChip(_Kit t, String clock, String date) => SizedBox(
        width: 60,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(clock, style: t(13, w: 800, height: 1.15, tabular: true)),
            Text(date, style: t(8.5, w: 600, color: _kDim, height: 1.2)),
          ],
        ),
      );

  /// Category chips on their own band under the header. A section with no
  /// groups simply leaves the band empty instead of printing a title twice.
  Widget _chipsRow(_Kit t, AppStrings s, _PageData data, Color accent) {
    if (data.chips.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (i, chip) in data.chips.indexed) ...[
            if (i > 0) const SizedBox(width: _g1 + 2),
            _chip(t, accent, chip.$1, chip.$2, data.counts[chip.$1] ?? 0),
          ],
        ],
      ),
    );
  }

  /// A category chip. The active one is accent-tinted instead of a solid white
  /// slab, which keeps the row quiet; its count always shows, dimmed, so the
  /// number never pops in and out as you switch categories.
  Widget _chip(_Kit t, Color accent, String key, String label, int count) {
    final on = _query.trim().isEmpty && (_category[_section] ?? 'all') == key;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _pickCategory(key),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: on ? accent.o(.16) : Colors.white.o(.03),
          borderRadius: BorderRadius.circular(_rChip),
          border: Border.all(color: on ? accent.o(.5) : _kLineSoft),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              maxLines: 1,
              style: t(11.5, w: on ? 700 : 600, color: on ? _kText : _kMuted),
            ),
            const SizedBox(width: 6),
            Text(
              '$count',
              style: t(
                9.5,
                w: 800,
                color: on ? accent.o(.9) : _kDim.o(.75),
                tabular: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The field grows out of the capsule when opened and collapses back to a
  /// single icon, so the header never reserves width it is not using.
  Widget _searchBox(_Kit t, AppStrings s, Color accent) => AnimatedContainer(
        duration: const Duration(milliseconds: 230),
        curve: Curves.easeOut,
        width: _searchOpen ? 172 : 28,
        height: 28,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: _searchOpen ? Colors.white.o(.06) : Colors.white.o(0),
          borderRadius: BorderRadius.circular(_rChip - 2),
        ),
        child: Row(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleSearch,
              child: SizedBox(
                width: 28,
                height: 28,
                child: Center(
                  child: _Ico(
                    _searchOpen ? 'close' : 'search',
                    size: 15,
                    color: _searchOpen ? _kText : _kMuted,
                  ),
                ),
              ),
            ),
            Expanded(
              child: !_searchOpen
                  ? const SizedBox.shrink()
                  : TextField(
                      controller: _search,
                      focusNode: _searchFocus,
                      onChanged: (v) => setState(() {
                        _query = v;
                        _listChanged();
                      }),
                      cursorColor: accent,
                      cursorHeight: 14,
                      textInputAction: TextInputAction.search,
                      style: t(12, w: 600, height: 1.3),
                      decoration: InputDecoration.collapsed(
                        filled: false,
                        hintText: s.searchHint,
                        hintStyle: t(12, w: 600, height: 1.3, color: _kDim),
                      ),
                    ),
            ),
            if (_searchOpen) const SizedBox(width: _g2),
          ],
        ),
      );

  /// Split / grid switch. It already lives inside the control capsule, so it
  /// only needs its two icons and a soft pill behind the active one.
  Widget _layoutToggle() => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final v in const [_splitLayout, _gridLayout])
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _setLayout(v),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _layout == v ? Colors.white.o(.11) : Colors.white.o(0),
                  borderRadius: BorderRadius.circular(_rChip - 2),
                ),
                child: _Ico(
                  v,
                  size: 15,
                  color: _layout == v ? _kText : _kDim,
                ),
              ),
            ),
        ],
      );

  // ─────────── grid + preview ───────────

  Widget _browse(
    _Kit t,
    AppStrings s,
    AppSettingsData settings,
    Color accent,
    Color accent2,
    _PageData data,
    List<Channel> favorites,
  ) {
    // The preview column is a share of the space the browse row actually has,
    // clamped so it neither squeezes the grid on a small phone nor turns into
    // a wide slab on a tablet.
    return LayoutBuilder(
      builder: (context, box) {
        final previewWidth =
            (box.maxWidth * .32).clamp(258.0, 336.0).roundToDouble();
        return Padding(
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _grid(t, s, settings, accent, data, favorites)),
              if (_layout == _splitLayout) ...[
                const SizedBox(width: _g3),
                SizedBox(
                  width: previewWidth,
                  child: _preview(t, s, settings, accent, accent2, data, favorites),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _grid(
    _Kit t,
    AppStrings s,
    AppSettingsData settings,
    Color accent,
    _PageData data,
    List<Channel> favorites,
  ) {
    final isMovies = _section == LandscapeDashboard.moviesSection;
    final count = data.items.length;

    if (count == 0) {
      if (_query.trim().isNotEmpty) {
        return _empty(t, 'search', s.nothingFound, s.tryAnotherName);
      }
      if (_section == LandscapeDashboard.favoritesSection) {
        return _empty(t, 'heart', s.noFavorites, s.noFavoritesHint);
      }
      return _empty(t, 'tv', s.noChannelsInSection, s.noChannelsHint);
    }

    // Grid layout drops the preview panel, so cards get more room and show
    // more of the artwork. Card sizes are derived from a single tile ratio so
    // a channel plate and a poster never end up with unrelated heights.
    final big = _layout == _gridLayout;
    final minWidth = isMovies
        ? (big ? 116.0 : 88.0)
        : (big ? 152.0 : 124.0);
    const gap = 10.0;

    return LayoutBuilder(
      builder: (context, box) {
        final columns = math.max(1, ((box.maxWidth + gap) / (minWidth + gap)).floor());
        final tileWidth = (box.maxWidth - gap * (columns - 1)) / columns;
        // Posters are 2:3; channel plates are wide, with a name strip under
        // the logo. Both keep their own proportions at every column count.
        final height = isMovies
            ? (tileWidth * 1.5).clamp(104.0, 190.0)
            : (tileWidth / 1.42 + 30).clamp(88.0, 168.0);
        final animate =
            DateTime.now().difference(_listShownAt).inMilliseconds < 500;
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: GridView.builder(
            key: ValueKey('$_section-$_listVersion'),
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(2, 4, 2, 6),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
              mainAxisExtent: height,
            ),
            itemCount: count,
            itemBuilder: (context, i) => _FadeUp(
              index: math.min(i, 20),
              animate: animate && !settings.reduceMotion,
              child: isMovies
                  ? _movieTile(t, data.items[i], accent)
                  : _channelCard(
                      t,
                      settings,
                      accent,
                      data,
                      favorites,
                      data.items[i],
                    ),
            ),
          ),
        );
      },
    );
  }

  bool _isFavorite(List<Channel> favorites, Channel c) =>
      favorites.any((f) => f.url == c.url);

  /// A channel plate: tinted bloom, the logo, and a name strip.
  ///
  /// The selected state is one accent ring drawn once (the old version painted
  /// a hairline *and* a 2px foreground ring, which read as a double border),
  /// plus a soft accent halo behind the card so the eye finds it without the
  /// card itself getting louder.
  Widget _channelCard(
    _Kit t,
    AppSettingsData settings,
    Color accent,
    _PageData data,
    List<Channel> favorites,
    Channel c,
  ) {
    final on = data.selected?.url == c.url;
    final radius = BorderRadius.circular(_rCard);
    final number = data.numbers[c.url];
    final badge = settings.showResolutionBadge ? StreamQualityBadge.label(c) : null;
    final tint = _tintOf(c);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _itemTapped(c),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: on
              ? [
                  BoxShadow(
                    color: accent.o(.28),
                    blurRadius: 22,
                    spreadRadius: -6,
                    offset: const Offset(0, 6),
                  ),
                ]
              : const [],
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: on ? accent : _kLine,
              width: on ? 1.6 : 1,
            ),
            gradient: const LinearGradient(
              begin: Alignment(-.25, -1),
              end: Alignment(.25, 1),
              colors: [Color(0xFF181D29), Color(0xFF0F1219)],
            ),
          ),
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: CustomPaint(
                      painter: _PlateGlow(tint, strength: on ? 1.5 : 1),
                      child: LayoutBuilder(
                        builder: (context, box) {
                          // The logo scales with the plate, but is measured in
                          // real pixels rather than `double.infinity` because
                          // the shared logo widget falls back to a lettered
                          // avatar sized from these numbers — infinity there
                          // would mean an infinite font size.
                          final w = math.max(0.0, box.maxWidth - 18);
                          final h = math.max(0.0, box.maxHeight - 18);
                          return Center(
                            child: ChannelLogoImage(
                              logo: c.logo,
                              channelName: c.name,
                              width: w,
                              height: h,
                              fit: BoxFit.contain,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    decoration: BoxDecoration(
                      color: on ? accent.o(.12) : Colors.black.o(.22),
                      border: Border(
                        top: BorderSide(color: Colors.white.o(.05)),
                      ),
                    ),
                    child: Row(
                      children: [
                        if (number != null) ...[
                          Text(
                            number.toString().padLeft(2, '0'),
                            style: t(
                              9.5,
                              w: 800,
                              color: on ? accent : _kDim,
                              tabular: true,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t(11.5, w: on ? 700 : 600),
                          ),
                        ),
                        if (_isFavorite(favorites, c))
                          _Ico('heart', size: 11, color: accent, filled: true),
                      ],
                    ),
                  ),
                ],
              ),
              if (badge != null)
                Positioned(top: 6, right: 6, child: _QualityTag(badge)),
              if (on)
                Positioned(
                  top: 7,
                  left: 8,
                  child: _Equalizer(color: accent, running: !settings.reduceMotion),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// A poster tile. One accent ring plus an accent halo on the selected film,
  /// a stronger bottom scrim so titles stay legible over bright artwork, and
  /// the rating tucked into the corner when the catalogue carries one.
  Widget _movieTile(_Kit t, Channel c, Color accent) {
    final on = _selectedUrl[_section] == c.url;
    final radius = BorderRadius.circular(_rCard);
    final rating = _metaOf(c).rating;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _itemTapped(c),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: on
              ? [
                  BoxShadow(
                    color: accent.o(.30),
                    blurRadius: 22,
                    spreadRadius: -6,
                    offset: const Offset(0, 6),
                  ),
                ]
              : const [],
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: on ? accent : _kLine,
              width: on ? 1.6 : 1,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ChannelLogoImage(
                logo: c.logo,
                channelName: c.name,
                width: double.infinity,
                height: double.infinity,
                fit: BoxFit.cover,
                fallback: _posterFallback(c),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 26, 8, 8),
                  decoration: BoxDecoration(
                    gradient: _vertical([
                      Colors.black.o(0),
                      Colors.black.o(.55),
                      Colors.black.o(.92),
                    ]),
                  ),
                  child: Text(
                    c.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t(10.5, w: 700, height: 1.25),
                  ),
                ),
              ),
              if (rating != null)
                Positioned(
                  top: 6,
                  right: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black.o(.58),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.white.o(.12)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _Ico('star', size: 8, color: const Color(0xFFFFD46B), filled: true),
                        const SizedBox(width: 3),
                        Text(
                          rating,
                          style: t(8.5, w: 800, color: _kText, tabular: true),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Empty state: a faint icon disc, a short title and one line of guidance.
  Widget _empty(_Kit t, String icon, String title, String subtitle) => Center(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.o(.035),
                  border: Border.all(color: _kLineSoft),
                ),
                child: _Ico(icon, size: 22, color: _kDim),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t(14, w: 800),
              ),
              const SizedBox(height: _g1 + 2),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: t(11.5, w: 500, color: _kMuted, height: 1.45),
              ),
            ],
          ),
        ),
      );

  // ─────────── preview panel ───────────

  /// The panel the whole right column hangs on: one sheet, one radius, and a
  /// accent bloom behind the artwork so the hero area reads as lit rather than
  /// pasted on.
  Widget _preview(
    _Kit t,
    AppStrings s,
    AppSettingsData settings,
    Color accent,
    Color accent2,
    _PageData data,
    List<Channel> favorites,
  ) =>
      Container(
        clipBehavior: Clip.antiAlias,
        decoration: _surface(raised: true, radius: _rHero),
        child: _section == LandscapeDashboard.moviesSection
            ? _moviePreview(t, s, accent, accent2, data, favorites)
            : _channelPreview(t, s, settings, accent, accent2, data, favorites),
      );

  /// Hero band shared by both previews: the artwork, a soft bloom of its own
  /// colour, and the artwork fading out at the bottom so it dissolves into the
  /// panel instead of ending on a hard line above the text.
  ///
  /// The fade is a [ShaderMask] on the artwork rather than a fixed-colour
  /// rectangle: the panel is itself a gradient, so a painted band would leave a
  /// visible seam. Masking to transparent lets the panel's own surface show
  /// through and the join is invisible at any panel colour.
  Widget _hero(
    Widget art, {
    required Color tint,
    required double height,
    List<Widget> overlays = const [],
  }) =>
      SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFFFFFFFF),
                  Color(0xFFFFFFFF),
                  Color(0x00FFFFFF),
                ],
                stops: [0, .62, 1],
              ).createShader(Rect.fromLTWH(0, 0, rect.width, rect.height)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  art,
                  // Tinted bloom over the artwork's top corner.
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topRight,
                          end: Alignment.centerLeft,
                          colors: [tint.o(.22), tint.o(0)],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ...overlays,
          ],
        ),
      );

  Widget _channelPreview(
    _Kit t,
    AppStrings s,
    AppSettingsData settings,
    Color accent,
    Color accent2,
    _PageData data,
    List<Channel> favorites,
  ) {
    final c = data.selected;
    if (c == null) return _empty(t, 'tv', s.noChannelsInSection, s.noChannelsHint);

    final badge = settings.showResolutionBadge ? StreamQualityBadge.label(c) : null;
    final isFav = _isFavorite(favorites, c);
    final tint = _tintOf(c);

    // The next channel in the queue is real information the mock-up's
    // "Next · time · programme" line has no guide data for.
    final i = data.items.indexWhere((e) => e.url == c.url);
    final next = i >= 0 && i + 1 < data.items.length ? data.items[i + 1] : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onOpenChannel(c),
          child: _hero(
            _VideoBackdrop(tint: tint, running: !settings.reduceMotion),
            tint: tint,
            // 148 fits the panel's vertical budget: hero + name row + group
            // row + next-channel strip + primary button all sit inside the
            // 292-unit browse band, so the Spacer keeps a little slack instead
            // of the column overflowing.
            height: 148,
            overlays: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ChannelLogoImage(
                    logo: c.logo,
                    channelName: c.name,
                    width: 128,
                    height: 66,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              Positioned(
                left: 11,
                top: 11,
                child: _LiveBadge(label: s.wcLive, color: accent),
              ),
              if (badge != null)
                Positioned(right: 11, top: 11, child: _QualityTag(badge)),
              Positioned(
                right: 10,
                bottom: 10,
                child: _overlayButton('play'),
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 2, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            if (data.numbers[c.url] != null) ...[
                              TextSpan(
                                text: data.numbers[c.url]!.toString().padLeft(2, '0'),
                                style: t(12, w: 800, color: accent.o(.85), tabular: true),
                              ),
                              const WidgetSpan(child: SizedBox(width: 8)),
                            ],
                            TextSpan(text: c.name),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t(15.5, w: 800, spacing: -.25),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _squareButton(
                      'heart',
                      accent: accent,
                      on: isFav,
                      onTap: () => _toggleFavorite(c, s),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        c.group.trim().isEmpty ? s.channelListTitle : c.group,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t(11, w: 600, color: _kMuted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.o(.04),
                    borderRadius: BorderRadius.circular(_rChip),
                    border: Border.all(color: _kLineSoft),
                  ),
                  child: Row(
                    children: [
                      _Ico('play', size: 10, color: _kMuted),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          next == null
                              ? c.name
                              : '${s.nextChannelLabel} · ${next.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t(10.5, w: 600, color: _kMuted),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _primary(s.watchNow, accent, accent2, () => widget.onOpenChannel(c)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _moviePreview(
    _Kit t,
    AppStrings s,
    Color accent,
    Color accent2,
    _PageData data,
    List<Channel> favorites,
  ) {
    final c = data.selected;
    if (c == null) return _empty(t, 'film', s.noChannelsInSection, s.noChannelsHint);

    final isFav = _isFavorite(favorites, c);
    final meta = _metaOf(c);
    final tint = _tintOf(c);

    Widget fact(String text, {Color color = _kMuted}) => Container(
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: Colors.white.o(.06),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _kLineSoft),
          ),
          child: Text(
            text,
            maxLines: 1,
            style: t(10, w: 800, color: color),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onOpenChannel(c),
          child: _hero(
            ChannelLogoImage(
              logo: c.logo,
              channelName: c.name,
              width: double.infinity,
              height: double.infinity,
              fit: BoxFit.cover,
              fallback: _posterFallback(c),
            ),
            tint: tint,
            height: 136,
            overlays: [
              Positioned(
                right: 10,
                bottom: 10,
                child: _overlayButton('play'),
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 2, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t(15.5, w: 800, spacing: -.25, height: 1.2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _squareButton(
                      'heart',
                      accent: accent,
                      on: isFav,
                      onTap: () => _toggleFavorite(c, s),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (meta.rating != null)
                      fact('★ ${meta.rating}', color: const Color(0xFFFFD46B)),
                    if (meta.year != null) fact(meta.year!),
                    if (c.group.trim().isNotEmpty)
                      Flexible(
                        child: Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.o(.06),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: _kLineSoft),
                          ),
                          child: Text(
                            c.group,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t(10, w: 800, color: _kMuted),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Text(
                    meta.plot.isEmpty ? c.name : meta.plot,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: t(10.5, w: 500, color: _kMuted, height: 1.55),
                  ),
                ),
                const SizedBox(height: _g2),
                _primary(s.movieDetailsTitle, accent, accent2,
                    () => widget.onOpenChannel(c)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ─────────── shared bits ───────────

  /// A small icon button on the panel surface (favorite). Same size and radius
  /// as the overlay button so the two read as one family.
  Widget _squareButton(
    String icon, {
    required VoidCallback onTap,
    required Color accent,
    bool on = false,
  }) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(_rChip - 1),
            color: on ? accent.o(.16) : Colors.white.o(.04),
            border: Border.all(color: on ? accent.o(.42) : _kLine),
          ),
          child: _Ico(icon, size: 15, color: on ? accent : _kMuted, filled: on),
        ),
      );

  Widget _overlayButton(String icon) => Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.black.o(.52),
          borderRadius: BorderRadius.circular(_rChip - 1),
          border: Border.all(color: Colors.white.o(.16)),
        ),
        child: _Ico(icon, size: 14),
      );

  /// The one filled button in the panel. It carries a soft accent glow so it
  /// stays the obvious action even next to a bright poster.
  Widget _primary(String label, Color accent, Color accent2, VoidCallback onTap) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 36,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(_rControl),
            gradient: _diagonal([accent, accent2]),
            boxShadow: [
              BoxShadow(
                color: accent.o(.32),
                blurRadius: 18,
                spreadRadius: -6,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Ico('play', size: 13, color: Colors.white),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: .1,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _toastLayer() => Positioned(
        left: 0,
        right: 0,
        bottom: 16,
        child: IgnorePointer(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 250),
              opacity: _toastVisible ? 1 : 0,
              child: _toast == null
                  ? const SizedBox.shrink()
                  : Container(
                      constraints: const BoxConstraints(maxWidth: 320),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: _kText,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _toast!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _kInk,
                          height: 1.3,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      );
}
