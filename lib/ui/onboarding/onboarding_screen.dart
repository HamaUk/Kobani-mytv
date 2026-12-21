import 'dart:math' as math;
import 'dart:ui' show BlurStyle, ImageFilter, MaskFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../providers/app_locale_provider.dart';
import '../../services/platform_service.dart';
import '../dashboard/dashboard_screen.dart';

/// ─────────────────────────────────────────────────────────────────────────────
///  ONBOARDING — welcome + language picker
///
///  Two pages behind an animated cinematic backdrop:
///
///    0 · hero   — floating logo in orbiting rings, the KOBANI 4K wordmark,
///                 the tagline and three capability pills.
///    1 · locale — a glass globe and the four language cards.
///
///  The chosen language is written through [appLocaleProvider] (which owns the
///  `settings.app_lang` key) and `first_launch` is cleared, which is exactly
///  what `main.dart` reads to route past this screen on the next start.
///
///  Everything animates, so reduced-motion is honoured throughout: with
///  `MediaQuery.disableAnimationsOf(context)` true the ambient loop stops, the
///  entrance jumps to its end state and every duration collapses to zero.
/// ─────────────────────────────────────────────────────────────────────────────
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen>
    with TickerProviderStateMixin {
  late final AnimationController _ambient;
  late final AnimationController _entrance;

  int _page = 0;
  int _language = 0;
  bool _saving = false;
  bool _reducedMotion = false;

  static const Color background = Color(0xFF050811);
  static const Color primary = Color(0xFF246BFF);
  static const Color cyan = Color(0xFF40D9FF);
  static const Color secondaryText = Color(0xFFA6B1C7);

  static const List<Map<String, String>> _languages = [
    {
      'name': 'کوردی (سۆرانی)',
      'subtitle': 'Kurdish Sorani',
      'symbol': 'ک',
      'code': 'ckb',
    },
    {
      'name': 'Kurdî (Kurmancî)',
      'subtitle': 'Kurdish Kurmanji',
      'symbol': 'K',
      'code': 'kmr',
    },
    {
      'name': 'العربية',
      'subtitle': 'Arabic',
      'symbol': 'ع',
      'code': 'ar',
    },
    {
      'name': 'English',
      'subtitle': 'English',
      'symbol': 'E',
      'code': 'en',
    },
  ];

  static const List<Map<String, String>> _translations = [
    {
      'title': 'جیهانی سینەما لە دەستتدایە',
      'description': 'فیلم و زنجیرە دڵخوازەکانت بە بەرزترین کوالێتی ببینە',
      'start': 'دەستپێکردن',
      'language': 'زمانەکەت هەڵبژێرە',
      'languageDescription': 'دواتر دەتوانیت لە ڕێکخستنەکان زمانەکەت بگۆڕیت',
      'continue': 'بەردەوامبوون',
      'quality': 'کوالێتی 4K',
      'speed': 'خێرایی بەرز',
      'multi': 'فرەزمان',
      'back': 'گەڕانەوە',
      'error': 'پاشەکەوت نەکرا. دووبارە هەوڵ بدەرەوە.',
    },
    {
      'title': 'Cîhana sînemayê di destê te de',
      'description':
          'Fîlm û rêzefîlmên xwe yên bijare bi kalîteya herî bilind temaşe bike.',
      'start': 'Dest pê bike',
      'language': 'Zimanê xwe hilbijêre',
      'languageDescription':
          'Tu dikarî paşê ziman di mîhengan de biguherînî.',
      'continue': 'Berdewam bike',
      'quality': 'Kalîteya 4K',
      'speed': 'Leza bilind',
      'multi': 'Pirzimanî',
      'back': 'Vegere',
      'error': 'Nehat tomarkirin. Dîsa biceribîne.',
    },
    {
      'title': 'عالم السينما بين يديك',
      'description': 'استمتع بأفلامك ومسلسلاتك المفضلة بأعلى جودة',
      'start': 'ابدأ الآن',
      'language': 'اختر لغتك',
      'languageDescription': 'يمكنك تغيير اللغة لاحقاً من الإعدادات',
      'continue': 'متابعة',
      'quality': 'جودة 4K',
      'speed': 'سرعة عالية',
      'multi': 'متعدد اللغات',
      'back': 'رجوع',
      'error': 'تعذر الحفظ. حاول مرة أخرى.',
    },
    {
      'title': 'Cinema at your fingertips',
      'description':
          'Enjoy your favorite movies and series in stunning quality.',
      'start': 'Get started',
      'language': 'Choose your language',
      'languageDescription': 'You can change your language later in Settings.',
      'continue': 'Continue',
      'quality': '4K HDR',
      'speed': 'Fast streaming',
      'multi': 'Multilingual',
      'back': 'Back',
      'error': 'Could not save your selection. Please try again.',
    },
  ];

  String _tr(String key) => _translations[_language][key]!;

  bool get _isRtl => _language == 0 || _language == 2;

  Duration _duration(int milliseconds) =>
      Duration(milliseconds: _reducedMotion ? 0 : milliseconds);

  @override
  void initState() {
    super.initState();

    _ambient = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    );

    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    _reducedMotion = MediaQuery.disableAnimationsOf(context);

    if (_reducedMotion) {
      _ambient.stop();
      _entrance.value = 1;
    } else {
      if (!_ambient.isAnimating) _ambient.repeat();
      if (_entrance.value == 0) _entrance.forward();
    }
  }

  /// Reveal animations, cached per [Interval] start.
  ///
  /// [_reveal] is called from `build`, so building a fresh `CurvedAnimation`
  /// each time would register a new listener on [_entrance] on every rebuild
  /// and never release it. One animation per stagger step, disposed below.
  final Map<double, CurvedAnimation> _revealCache = {};

  @override
  void dispose() {
    for (final animation in _revealCache.values) {
      animation.dispose();
    }
    _revealCache.clear();
    _ambient.dispose();
    _entrance.dispose();
    super.dispose();
  }

  /// Arabic-script languages get Noto Kufi; everything else Plus Jakarta Sans.
  TextStyle _font(
    double size, {
    FontWeight weight = FontWeight.w600,
    Color color = Colors.white,
    double height = 1.5,
    bool? arabic,
  }) {
    final style = TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
    );

    return (arabic ?? _isRtl)
        ? GoogleFonts.notoKufiArabic(textStyle: style)
        : GoogleFonts.plusJakartaSans(textStyle: style);
  }

  void _changePage(int page) {
    if (_saving) return;

    HapticFeedback.lightImpact();

    setState(() => _page = page);

    if (_reducedMotion) {
      _entrance.value = 1;
    } else {
      _entrance.forward(from: 0);
    }
  }

  Future<void> _finish() async {
    if (_saving) return;

    setState(() => _saving = true);

    final code = _languages[_language]['code']!;

    try {
      // The provider owns `settings.app_lang`, which is the key main.dart
      // seeds the locale from on the next start.
      await ref.read(appLocaleProvider.notifier).setLocale(Locale(code));

      final prefs = await SharedPreferences.getInstance();

      // `first_launch` is what routes past this screen; without it the app
      // would show onboarding again on the next start.
      final saved = await prefs.setBool('first_launch', false);
      if (!saved) throw Exception('Onboarding state was not saved');
    } catch (_) {
      if (!mounted) return;

      setState(() => _saving = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_tr('error'))),
      );

      return;
    }

    if (!mounted) return;

    HapticFeedback.mediumImpact();

    await _enterApp();
  }

  /// Hands over to the dashboard, or to the native TV shell on a TV device.
  ///
  /// The device mode is read from prefs first — probing it can cost a native
  /// round trip plus a device_info lookup, and it is only needed once.
  Future<void> _enterApp() async {
    final prefs = await SharedPreferences.getInstance();
    final cachedMode = prefs.getString('device_mode');
    var isTv = cachedMode == 'tv';

    if (cachedMode == null) {
      final devType = await PlatformService.getDeviceType();
      isTv = devType == DeviceType.tv;
      await prefs.setString('device_mode', isTv ? 'tv' : 'phone');
    }

    if (!mounted) return;

    if (isTv) {
      try {
        const platform = MethodChannel('com.optic.iptv/device');
        await platform.invokeMethod('launchTvInterface');
        return;
      } catch (_) {}
    }

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        // No login gate any more — onboarding hands straight over to the app.
        pageBuilder: (_, __, ___) => const DashboardScreen(),
        transitionsBuilder: (_, anim, __, child) =>
            FadeTransition(opacity: anim, child: child),
        transitionDuration: const Duration(milliseconds: 220),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: background,
      ),
      child: Directionality(
        textDirection: _isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: PopScope(
          canPop: _page == 0 && !_saving,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop && _page == 1 && !_saving) {
              _changePage(0);
            }
          },
          child: Scaffold(
            backgroundColor: background,
            body: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: CinemaBackground(animation: _ambient)),
                  ),
                ),
                SafeArea(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 540),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          children: [
                            const SizedBox(height: 12),
                            _topBar(),
                            Expanded(
                              child: AnimatedSwitcher(
                                duration: _duration(420),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, animation) {
                                  return FadeTransition(
                                    opacity: animation,
                                    child: SlideTransition(
                                      position: Tween<Offset>(
                                        begin: const Offset(0, .035),
                                        end: Offset.zero,
                                      ).animate(animation),
                                      child: child,
                                    ),
                                  );
                                },
                                child: _page == 0 ? _welcomePage() : _languagePage(),
                              ),
                            ),
                            const SizedBox(height: 16),
                            _primaryButton(),
                            const SizedBox(height: 24),
                          ],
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

  // ───────────────────────────────────────────
  // TOP NAVIGATION
  // ───────────────────────────────────────────

  Widget _topBar() {
    return SizedBox(
      height: 48,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (_page == 1)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(.055),
                  border: Border.all(color: Colors.white.withOpacity(.1)),
                ),
                child: IconButton(
                  onPressed: _saving ? null : () => _changePage(0),
                  tooltip: _tr('back'),
                  icon: const Icon(
                    Icons.arrow_back_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(2, (index) {
              final active = _page == index;

              return AnimatedContainer(
                duration: _duration(400),
                curve: Curves.easeOutCubic,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                height: 6,
                width: active ? 32 : 7,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: active
                      ? const LinearGradient(colors: [cyan, primary])
                      : null,
                  color: active ? null : Colors.white24,
                  boxShadow: active
                      ? [
                          BoxShadow(
                            color: primary.withOpacity(.45),
                            blurRadius: 12,
                          ),
                        ]
                      : [],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────
  // WELCOME PAGE
  // ───────────────────────────────────────────

  Widget _welcomePage() {
    return LayoutBuilder(
      key: const ValueKey('welcome'),
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 550;

        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(height: 20),
                _reveal(0, _floatingLogo(compact ? 190 : 255)),
                SizedBox(height: compact ? 12 : 24),
                _reveal(.14, _wordmark()),
                SizedBox(height: compact ? 20 : 32),
                _reveal(
                  .26,
                  Text(
                    _tr('title'),
                    textAlign: TextAlign.center,
                    style: _font(compact ? 22 : 26, weight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 12),
                _reveal(
                  .36,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      _tr('description'),
                      textAlign: TextAlign.center,
                      style: _font(
                        15,
                        weight: FontWeight.w500,
                        color: secondaryText,
                        height: 1.9,
                      ),
                    ),
                  ),
                ),
                SizedBox(height: compact ? 24 : 38),
                _reveal(
                  .48,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _feature(Icons.hd_outlined, _tr('quality')),
                      const SizedBox(width: 10),
                      _feature(Icons.bolt_rounded, _tr('speed')),
                      const SizedBox(width: 10),
                      _feature(Icons.language_rounded, _tr('multi')),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _floatingLogo(double size) {
    return AnimatedBuilder(
      animation: _ambient,
      builder: (context, child) {
        final angle = _ambient.value * math.pi * 2;
        final movement = math.sin(angle * 3);

        return SizedBox(
          height: size,
          width: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      primary.withOpacity(.26 + movement * .06),
                      primary.withOpacity(.07),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              Transform.rotate(
                angle: angle,
                child: CustomPaint(
                  size: Size.square(size * .96),
                  painter: OrbitPainter(),
                ),
              ),
              Transform.translate(
                offset: Offset(0, movement * 6),
                child: child,
              ),
            ],
          ),
        );
      },
      child: Image.asset(
        'assets/images/logo.png',
        width: size * .54,
        height: size * .54,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) {
          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) {
              return const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF85FAFF),
                  Color(0xFF00BFFF),
                  Color(0xFF185CFF),
                ],
              ).createShader(bounds);
            },
            child: Text(
              'K',
              style: GoogleFonts.orbitron(
                fontSize: size * .44,
                color: Colors.white,
                fontWeight: FontWeight.w900,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _wordmark() {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        textDirection: TextDirection.ltr,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'KOBANI',
            style: GoogleFonts.orbitron(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.w800,
              letterSpacing: 4,
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              gradient: const LinearGradient(
                colors: [Color(0xFF00C6FF), Color(0xFF246BFF)],
              ),
              boxShadow: [
                BoxShadow(color: primary.withOpacity(.35), blurRadius: 16),
              ],
            ),
            child: Text(
              '4K',
              style: GoogleFonts.orbitron(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _feature(IconData icon, String label) {
    return Expanded(
      child: Container(
        constraints: const BoxConstraints(minHeight: 94),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: Colors.white.withOpacity(.045),
          border: Border.all(color: Colors.white.withOpacity(.09)),
        ),
        child: Column(
          children: [
            Icon(icon, color: cyan, size: 27),
            const SizedBox(height: 10),
            Text(
              label,
              textAlign: TextAlign.center,
              style: _font(
                11,
                weight: FontWeight.w600,
                color: const Color(0xFFE3EDFF),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ───────────────────────────────────────────
  // LANGUAGE PAGE
  // ───────────────────────────────────────────

  Widget _languagePage() {
    return LayoutBuilder(
      key: const ValueKey('languages'),
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 610;

        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(height: 12),
                _reveal(0, _globe(compact ? 115 : 165)),
                SizedBox(height: compact ? 12 : 20),
                _reveal(
                  .12,
                  Text(
                    _tr('language'),
                    textAlign: TextAlign.center,
                    style: _font(25, weight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 9),
                _reveal(
                  .2,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      _tr('languageDescription'),
                      textAlign: TextAlign.center,
                      style: _font(
                        14,
                        weight: FontWeight.w500,
                        color: secondaryText,
                        height: 1.8,
                      ),
                    ),
                  ),
                ),
                SizedBox(height: compact ? 20 : 32),
                ...List.generate(_languages.length, (index) {
                  return _reveal(.28 + index * .09, _languageCard(index));
                }),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _globe(double size) {
    return SizedBox(
      width: size,
      height: size,
      child: AnimatedBuilder(
        animation: _ambient,
        builder: (context, child) {
          final angle = _ambient.value * math.pi * 2;

          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      primary.withOpacity(.36),
                      primary.withOpacity(.12),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              Transform.rotate(
                angle: angle,
                child: CustomPaint(
                  size: Size.square(size),
                  painter: OrbitPainter(),
                ),
              ),
              Transform.translate(
                offset: Offset(0, math.sin(angle * 3) * 4),
                child: Container(
                  height: size * .65,
                  width: size * .65,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: cyan.withOpacity(.4)),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        cyan.withOpacity(.23),
                        primary.withOpacity(.12),
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: primary.withOpacity(.22),
                        blurRadius: 30,
                        spreadRadius: 3,
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.language_rounded,
                    size: size * .45,
                    color: const Color(0xFF9CEAFF),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _languageCard(int index) {
    final selected = index == _language;
    final language = _languages[index];
    final arabicScript = index == 0 || index == 2;

    return Semantics(
      selected: selected,
      button: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AnimatedContainer(
          duration: _duration(300),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(21),
            border: Border.all(
              color: selected
                  ? const Color(0xFF409EFF)
                  : Colors.white.withOpacity(.095),
              width: selected ? 1.5 : 1,
            ),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: selected
                  ? [
                      const Color(0xFF12396A).withOpacity(.8),
                      const Color(0xFF0C1D3B).withOpacity(.85),
                    ]
                  : [
                      Colors.white.withOpacity(.065),
                      Colors.white.withOpacity(.025),
                    ],
            ),
            boxShadow: [
              BoxShadow(
                color: selected ? primary.withOpacity(.14) : Colors.transparent,
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _saving
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          setState(() => _language = index);
                        },
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    child: Row(
                      children: [
                        AnimatedContainer(
                          duration: _duration(280),
                          width: 46,
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: selected
                                ? primary.withOpacity(.3)
                                : Colors.white.withOpacity(.065),
                            border: Border.all(
                              color: selected
                                  ? cyan.withOpacity(.3)
                                  : Colors.white.withOpacity(.06),
                            ),
                          ),
                          child: Text(
                            language['symbol']!,
                            style: _font(
                              20,
                              arabic: arabicScript,
                              weight: FontWeight.w800,
                              color: selected ? cyan : Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 15),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                language['name']!,
                                textDirection: arabicScript
                                    ? TextDirection.rtl
                                    : TextDirection.ltr,
                                style: _font(
                                  16,
                                  arabic: arabicScript,
                                  weight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                language['subtitle']!,
                                textDirection: TextDirection.ltr,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: selected
                                      ? const Color(0xFF9FCFFF)
                                      : secondaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        AnimatedContainer(
                          duration: _duration(250),
                          height: 25,
                          width: 25,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: selected ? primary : Colors.transparent,
                            border: Border.all(
                              color: selected ? primary : Colors.white24,
                              width: 1.5,
                            ),
                          ),
                          child: AnimatedSwitcher(
                            duration: _duration(220),
                            transitionBuilder: (child, animation) {
                              return ScaleTransition(
                                scale: animation,
                                child: child,
                              );
                            },
                            child: selected
                                ? const Icon(
                                    Icons.check_rounded,
                                    key: ValueKey('checked'),
                                    color: Colors.white,
                                    size: 17,
                                  )
                                : const SizedBox.shrink(key: ValueKey('empty')),
                          ),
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
    );
  }

  // ───────────────────────────────────────────
  // MAIN BUTTON
  // ───────────────────────────────────────────

  Widget _primaryButton() {
    return SizedBox(
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF00ADEF),
              Color(0xFF087AFF),
              Color(0xFF354DFF),
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: primary.withOpacity(.34),
              offset: const Offset(0, 10),
              blurRadius: 28,
              spreadRadius: -3,
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: _saving
                ? null
                : () {
                    if (_page == 0) {
                      _changePage(1);
                    } else {
                      _finish();
                    }
                  },
            child: Container(
              constraints: const BoxConstraints(minHeight: 62),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
              alignment: Alignment.center,
              child: _saving
                  ? const SizedBox.square(
                      dimension: 26,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2.5,
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: AnimatedSwitcher(
                            duration: _duration(250),
                            child: Text(
                              _page == 0 ? _tr('start') : _tr('continue'),
                              key: ValueKey('$_page-$_language'),
                              textAlign: TextAlign.center,
                              style: _font(17, weight: FontWeight.w800),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        const Icon(
                          Icons.arrow_forward_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  // ───────────────────────────────────────────
  // STAGGERED ENTRANCE ANIMATION
  // ───────────────────────────────────────────

  Widget _reveal(double start, Widget child) {
    final animation = _revealCache.putIfAbsent(
      start,
      () => CurvedAnimation(
        parent: _entrance,
        curve: Interval(start, 1, curve: Curves.easeOutCubic),
      ),
    );

    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, .16),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
    );
  }
}

// ─────────────────────────────────────────────
// CINEMATIC ANIMATED BACKGROUND
// ─────────────────────────────────────────────

/// A stable particle field for [CinemaBackground].
///
/// The original painter re-seeded `math.Random(42)` and rebuilt 64 `Paint`
/// objects on every frame. Hoisting the field here gives byte-identical output
/// (same seed, same draw order) with no per-frame allocation — this runs at
/// 60 fps on low-end TV boxes.
class _Particle {
  const _Particle(this.x, this.y, this.phase, this.radius);

  /// Normalised 0..1 across the canvas, multiplied by the live size on paint.
  final double x;
  final double y;
  final double phase;
  final double radius;

  static final List<_Particle> field = _buildField();

  static List<_Particle> _buildField() {
    final random = math.Random(42);
    final out = <_Particle>[];
    for (var i = 0; i < 64; i++) {
      out.add(_Particle(
        random.nextDouble(),
        random.nextDouble(),
        random.nextDouble() * math.pi * 2,
        .35 + random.nextDouble() * 1.05,
      ));
    }
    return out;
  }
}

class CinemaBackground extends CustomPainter {
  final Animation<double> animation;

  CinemaBackground({required this.animation}) : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final time = animation.value * math.pi * 2;
    final width = size.width;
    final height = size.height;

    final rect = Offset.zero & size;

    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF09162D),
            Color(0xFF070D1B),
            Color(0xFF050811),
            Color(0xFF05070D),
          ],
          stops: [0, .33, .7, 1],
        ).createShader(rect),
    );

    void glow(Offset center, double radius, Color color) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color,
            color.withOpacity(color.opacity * .32),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));

      canvas.drawCircle(center, radius, paint);
    }

    glow(
      Offset(width * (.5 + math.sin(time) * .18), height * .24),
      width * .78,
      const Color(0xFF005DFF).withOpacity(.18),
    );

    glow(
      Offset(width * .92, height * (.35 + math.cos(time) * .1)),
      width * .65,
      const Color(0xFF00CFFF).withOpacity(.065),
    );

    glow(
      Offset(width * .1, height * .83),
      width * .75,
      const Color(0xFF3028FF).withOpacity(.07),
    );

    // Subtle cinematic particles.
    for (final p in _Particle.field) {
      final x = p.x * width;
      final y = p.y * height;
      final opacity = .06 + .17 * ((math.sin(time * 2 + p.phase) + 1) / 2);

      canvas.drawCircle(
        Offset(
          x + math.sin(time + p.phase) * 5,
          y + math.cos(time + p.phase) * 10,
        ),
        p.radius,
        Paint()..color = const Color(0xFF9DDAFF).withOpacity(opacity),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CinemaBackground oldDelegate) {
    return oldDelegate.animation != animation;
  }
}

// ─────────────────────────────────────────────
// ORBITAL LIGHT RINGS
// ─────────────────────────────────────────────

class OrbitPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * .46;

    final rect = Rect.fromCircle(center: center, radius: radius);

    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = SweepGradient(
        colors: [
          const Color(0xFF48DDFF).withOpacity(.04),
          const Color(0xFF48DDFF).withOpacity(.52),
          const Color(0xFF246BFF).withOpacity(.12),
          const Color(0xFF48DDFF).withOpacity(.04),
        ],
      ).createShader(rect);

    canvas.drawCircle(center, radius, ring);

    canvas.drawCircle(
      center,
      radius * .82,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8
        ..color = const Color(0xFF64B5FF).withOpacity(.14),
    );

    for (int i = 0; i < 3; i++) {
      final angle = math.pi * 2 * i / 3;

      final point = Offset(
        center.dx + math.cos(angle) * radius,
        center.dy + math.sin(angle) * radius,
      );

      canvas.drawCircle(
        point,
        7,
        Paint()
          ..color = const Color(0xFF00CFFF).withOpacity(.22)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );

      canvas.drawCircle(
        point,
        i == 0 ? 3 : 2,
        Paint()..color = const Color(0xFF91E9FF),
      );
    }
  }

  @override
  bool shouldRepaint(covariant OrbitPainter oldDelegate) {
    return false;
  }
}
