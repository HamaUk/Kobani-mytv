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

const _kBg = Color(0xFF07090E);
const _kLine = Color(0x12FFFFFF);
const _kText = Color(0xFFF3F5F9);
const _kMuted = Color(0xFF949DB0);
const _kDim = Color(0xFF5C6578);
const _kInk = Color(0xFF0B0D13);
const _kAmbientBlue = Color(0xFF345CBE);

extension _Alpha on Color {
  /// The same colour at a new opacity (0..1).
  Color o(double opacity) => withValues(alpha: opacity.clamp(0.0, 1.0));
}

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

/// Colour bloom behind a channel logo on its card.
class _PlateGlow extends CustomPainter {
  _PlateGlow(this.tint);

  final Color tint;

  @override
  void paint(Canvas canvas, Size size) => _paintGlow(
        canvas,
        size,
        Offset(size.width * .5, size.height * .55),
        size.width * .62,
        size.height * .9,
        [tint.o(.24), tint.o(0)],
      );

  @override
  bool shouldRepaint(_PlateGlow old) => old.tint != tint;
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
class _DesignCanvas extends StatelessWidget {
  const _DesignCanvas({required this.builder});

  final Widget Function(BuildContext context, Size size) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final scale = math.min(box.maxHeight / 400, box.maxWidth / 760);
          if (scale <= 0) return const SizedBox.shrink();
          final size = Size(box.maxWidth / scale, box.maxHeight / scale);
          return FittedBox(
            fit: BoxFit.fill,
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
                        size,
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
    Size size,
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
            width: 62,
            child: _rail(t, s, accent, accent2),
          ),
          Positioned(
            left: 80,
            right: 0,
            top: 0,
            height: 54,
            child: _topBar(t, s, settings, accent, data),
          ),
          Positioned(
            left: 80,
            right: 0,
            top: 54,
            bottom: 0,
            child: _browse(
              size.width,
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

  /// One rail entry. [onTap] is null for the active section, which keeps the
  /// rail from rebuilding a list it is already showing.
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
        height: 48,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 4,
              top: 0,
              width: 52,
              height: 48,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                decoration: BoxDecoration(
                  color: active ? accent.o(.14) : accent.o(0),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _Ico(icon, color: active ? accent : _kMuted),
                    const SizedBox(height: 3),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: t(9, spacing: .1, color: active ? Colors.white : _kMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (active)
              Positioned(
                left: -2,
                top: 14,
                bottom: 14,
                width: 3,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _rail(_Kit t, AppStrings s, Color accent, Color accent2) {
    Widget section(String id, String icon, String label) => _railItem(
          t,
          icon: icon,
          label: label,
          active: _section == id,
          accent: accent,
          onTap: () => _openSection(id),
        );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _kLine),
        gradient: _vertical(const [Color(0xFF131722), Color(0xFF0C0E15)]),
      ),
      child: Column(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              gradient: _diagonal([accent, accent2]),
            ),
            child: Image.asset(
              'assets/images/brusk_app_icon.png',
              height: 23,
              filterQuality: FilterQuality.medium,
              // The brand asset ships with the app, but a missing file must
              // not leave an empty chip.
              errorBuilder: (_, __, ___) => _Ico(
                'tv',
                size: 20,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 13),
          section(LandscapeDashboard.liveSection, 'tv', s.navLiveTv),
          const SizedBox(height: 4),
          section(LandscapeDashboard.moviesSection, 'film', s.navMovies),
          const SizedBox(height: 4),
          section(LandscapeDashboard.sportSection, 'trophy', s.navSport),
          const SizedBox(height: 4),
          section(LandscapeDashboard.favoritesSection, 'heart', s.navFavorites),
          const Spacer(),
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

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 12, 0),
      child: Row(
        children: [
          const KobaniWordmark(height: 13),
          const SizedBox(width: 12),
          Container(width: 1, height: 20, color: Colors.white.o(.12)),
          const SizedBox(width: 10),
          Expanded(child: _chips(t, s, data)),
          const SizedBox(width: 10),
          _searchBox(t, s, accent),
          const SizedBox(width: 8),
          _layoutToggle(),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 52),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(clock, style: t(14, w: 800, height: 1.15, tabular: true)),
                Text(date, style: t(9, color: _kDim, height: 1.15)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chips(_Kit t, AppStrings s, _PageData data) {
    if (data.chips.isEmpty) {
      return Text(
        _section == LandscapeDashboard.favoritesSection
            ? s.navFavorites
            : s.channelListTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: t(15, w: 800),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (i, chip) in data.chips.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            _chip(t, chip.$1, chip.$2, data.counts[chip.$1] ?? 0),
          ],
        ],
      ),
    );
  }

  Widget _chip(_Kit t, String key, String label, int count) {
    final on = _query.trim().isEmpty && (_category[_section] ?? 'all') == key;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _pickCategory(key),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        decoration: BoxDecoration(
          color: on ? _kText : Colors.white.o(.035),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: on ? _kText : _kLine),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, maxLines: 1, style: t(11.5, color: on ? _kInk : _kMuted)),
            if (on) ...[
              const SizedBox(width: 5),
              Text(
                '$count',
                style: t(9.5, w: 800, color: _kInk.o(.55), tabular: true),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _searchBox(_Kit t, AppStrings s, Color accent) => AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.ease,
        width: _searchOpen ? 176 : 32,
        height: 32,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white.o(.035),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: _searchOpen ? Colors.white.o(.18) : _kLine),
        ),
        child: Row(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleSearch,
              child: SizedBox(
                width: 30,
                height: 30,
                child: Center(
                  child: _Ico(
                    _searchOpen ? 'close' : 'search',
                    size: 16,
                    color: const Color(0xFFD9DEE8),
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
          ],
        ),
      );

  Widget _layoutToggle() => Container(
        height: 32,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Colors.white.o(.035),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: _kLine),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final v in const [_splitLayout, _gridLayout])
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _setLayout(v),
                child: Container(
                  width: 30,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _layout == v ? Colors.white.o(.12) : null,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: _Ico(v, size: 15, color: _layout == v ? Colors.white : _kDim),
                ),
              ),
          ],
        ),
      );

  // ─────────── grid + preview ───────────

  Widget _browse(
    double canvasWidth,
    _Kit t,
    AppStrings s,
    AppSettingsData settings,
    Color accent,
    Color accent2,
    _PageData data,
    List<Channel> favorites,
  ) {
    final previewWidth = (canvasWidth * .351).clamp(268.0, 316.0).roundToDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _grid(t, s, settings, accent, data, favorites)),
          if (_layout == _splitLayout) ...[
            const SizedBox(width: 12),
            SizedBox(
              width: previewWidth,
              child: _preview(t, s, settings, accent, accent2, data, favorites),
            ),
          ],
        ],
      ),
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
    // more of the artwork.
    final big = _layout == _gridLayout;
    final minWidth = isMovies
        ? (big ? 112.0 : 84.0)
        : (big ? 146.0 : 120.0);
    final height = isMovies
        ? (big ? 164.0 : 137.0)
        : (big ? 159.0 : 104.0);

    return LayoutBuilder(
      builder: (context, box) {
        final columns = math.max(1, ((box.maxWidth + 5) / (minWidth + 9)).floor());
        final animate =
            DateTime.now().difference(_listShownAt).inMilliseconds < 500;
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: GridView.builder(
            key: ValueKey('$_section-$_listVersion'),
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(2, 2, 2, 4),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 9,
              crossAxisSpacing: 9,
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

  Widget _channelCard(
    _Kit t,
    AppSettingsData settings,
    Color accent,
    _PageData data,
    List<Channel> favorites,
    Channel c,
  ) {
    final on = data.selected?.url == c.url;
    final radius = BorderRadius.circular(15);
    final number = data.numbers[c.url];
    final badge = settings.showResolutionBadge ? StreamQualityBadge.label(c) : null;
    final wide = _layout == _gridLayout;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _itemTapped(c),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: on ? accent : _kLine),
          gradient: const LinearGradient(
            begin: Alignment(-.25, -1),
            end: Alignment(.25, 1),
            colors: [Color(0xFF181D29), Color(0xFF10131B)],
          ),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: on ? accent : accent.o(0), width: 2),
        ),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: CustomPaint(
                    painter: _PlateGlow(_tintOf(c)),
                    child: Center(
                      child: ChannelLogoImage(
                        logo: c.logo,
                        channelName: c.name,
                        width: wide ? 108 : 78,
                        height: wide ? 96 : 52,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
                Container(
                  height: 29,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  decoration: BoxDecoration(
                    color: on ? accent.o(.14) : Colors.black.o(.2),
                    border: Border(top: BorderSide(color: Colors.white.o(.045))),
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
                          style: t(11.5),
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
    );
  }

  Widget _movieTile(_Kit t, Channel c, Color accent) {
    final on = _selectedUrl[_section] == c.url;
    final radius = BorderRadius.circular(13);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _itemTapped(c),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: on ? accent : _kLine),
        ),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: on ? accent : accent.o(0), width: 2),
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
                padding: const EdgeInsets.fromLTRB(7, 22, 7, 7),
                decoration: BoxDecoration(
                  gradient: _vertical([Colors.black.o(0), Colors.black.o(.88)]),
                ),
                child: Text(
                  c.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t(10.5, w: 800, height: 1.2),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _empty(_Kit t, String icon, String title, String subtitle) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Ico(icon, size: 30, color: _kDim),
              const SizedBox(height: 8),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t(14, w: 800),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: t(12, w: 600, color: _kMuted),
              ),
            ],
          ),
        ),
      );

  // ─────────── preview panel ───────────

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
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: _kLine),
          gradient: _vertical(const [Color(0xFF141823), Color(0xFF0D1017)]),
        ),
        child: _section == LandscapeDashboard.moviesSection
            ? _moviePreview(t, s, accent, accent2, data, favorites)
            : _channelPreview(t, s, settings, accent, accent2, data, favorites),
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
          child: SizedBox(
            height: 168,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _VideoBackdrop(
                  tint: _tintOf(c),
                  running: !settings.reduceMotion,
                ),
                Center(
                  child: ChannelLogoImage(
                    logo: c.logo,
                    channelName: c.name,
                    width: 132,
                    height: 72,
                    fit: BoxFit.contain,
                  ),
                ),
                Positioned(
                  left: 10,
                  top: 10,
                  child: _LiveBadge(label: s.wcLive, color: accent),
                ),
                if (badge != null)
                  Positioned(right: 10, top: 10, child: _QualityTag(badge)),
                Positioned(right: 9, bottom: 9, child: _overlayButton('expand')),
              ],
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 11),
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
                                style: t(11, w: 800, color: _kDim, tabular: true),
                              ),
                              const WidgetSpan(child: SizedBox(width: 7)),
                            ],
                            TextSpan(text: c.name),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t(15, w: 800, spacing: -.2),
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
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      s.categoriesTitle.toUpperCase(),
                      style: t(9, w: 800, spacing: .9, color: accent),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        c.group,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t(11.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.o(.04),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: _kLine),
                  ),
                  child: Row(
                    children: [
                      _Ico('play', size: 11, color: _kMuted),
                      const SizedBox(width: 6),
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

    Widget fact(String text, {Color color = _kMuted}) => Container(
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white.o(.06),
            borderRadius: BorderRadius.circular(5),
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
          child: SizedBox(
            height: 168,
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
                Positioned(right: 9, bottom: 9, child: _overlayButton('play')),
              ],
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t(15, w: 800, spacing: -.2),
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
                    if (meta.rating != null)
                      fact('★ ${meta.rating}', color: const Color(0xFFFFD46B)),
                    if (meta.year != null) fact(meta.year!),
                    if (c.group.trim().isNotEmpty)
                      Flexible(
                        child: Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.o(.06),
                            borderRadius: BorderRadius.circular(5),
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
                const SizedBox(height: 7),
                Text(
                  meta.plot.isEmpty ? c.name : meta.plot,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: t(10.5, w: 600, color: _kMuted, height: 1.5),
                ),
                const Spacer(),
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

  Widget _squareButton(
    String icon, {
    required VoidCallback onTap,
    required Color accent,
    bool on = false,
  }) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: on ? accent.o(.14) : null,
            border: Border.all(color: on ? accent.o(.35) : _kLine),
          ),
          child: _Ico(icon, size: 15, color: on ? accent : _kMuted, filled: on),
        ),
      );

  Widget _overlayButton(String icon) => Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.black.o(.5),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.o(.14)),
        ),
        child: _Ico(icon, size: 15),
      );

  Widget _primary(String label, Color accent, Color accent2, VoidCallback onTap) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 35,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: _diagonal([accent, accent2]),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Ico('play', size: 14, color: Colors.white),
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
