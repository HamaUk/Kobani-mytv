import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/app_locale_provider.dart';
import '../../services/platform_service.dart';
import '../../widgets/kobani_wordmark.dart';
import '../dashboard/dashboard_screen.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen>
    with TickerProviderStateMixin {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  // Animations
  late AnimationController _fadeCtrl;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();

    // Page content fade-in. Kept short: a long first animation is what made
    // the onboarding slides look like they were still loading when the app
    // opened.
    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOutCubic);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOutCubic));
    _fadeCtrl.forward();
  }

  @override
  void dispose() {
    _pageController.dispose();
    _fadeCtrl.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    _fadeCtrl.reset();
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeInOut,
    );
    _fadeCtrl.forward();
  }

  void _nextPage() => _goToPage(_currentPage + 1);

  Future<void> _finishOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('first_launch', false);
    // `getDeviceType` can make a native call plus a device_info lookup — the
    // TV check is only needed to pick between the native TV shell and the
    // dashboard, so it is read from prefs first and probed only when unknown.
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
    final lang = ref.watch(appLocaleProvider).languageCode;
    String t(String en, String ckb, [String? ar]) =>
        lang == 'ar' ? (ar ?? en) : (lang == 'ckb' || lang == 'kmr') ? ckb : en;

    return Scaffold(
      backgroundColor: const Color(0xFF090B10),
      body: SafeArea(
        child: Column(
          children: [
            // Page Indicators (2 Steps: Welcome -> Language)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: _buildPageIndicators(),
            ),

            // Page Content
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (i) => setState(() => _currentPage = i),
                children: [
                  _buildStep1(t),
                  _buildStep2(t),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  //  PAGE INDICATORS (2 STEPS)
  // ═══════════════════════════════════════════════════════════════
  Widget _buildPageIndicators() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(2, (i) {
        final isActive = i == _currentPage;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: isActive ? 28 : 8,
          height: 8,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            color: isActive
                ? Colors.white
                : Colors.white.withValues(alpha: 0.20),
          ),
        );
      }),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  //  STEP 1: WELCOME
  // ═══════════════════════════════════════════════════════════════
  Widget _buildStep1(String Function(String, String, [String?]) t) {
    return FadeTransition(
      opacity: _fadeAnim,
      child: SlideTransition(
        position: _slideAnim,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Logo
              Image.asset(
                'assets/images/logo.png',
                width: 120,
                height: 120,
              ),
              const SizedBox(height: 32),

              // Wordmark
              const KobaniWordmark(height: 44, twoLine: true),
              const SizedBox(height: 18),

              // Subtitle
              Text(
                t(
                  'The Ultimate Streaming Experience',
                  'باشترین ئەزموونی سەیرکردن',
                  'أفضل تجربة بث',
                ),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 16,
                  letterSpacing: 0.6,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),

              // Feature Chips
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  _chip(t('🎬 4K HDR', '🎬 4K و HDR', '🎬 جودة 4K')),
                  _chip(t('⚡ Ultra Fast', '⚡ خێرایەکی زۆر', '⚡ سرعة فائقة')),
                  _chip(t('🌐 Multi-Language', '🌐 فرەزمان', '🌐 متعدد اللغات')),
                ],
              ),
              const SizedBox(height: 48),

              // GET STARTED button (Clean matte style)
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF141722),
                    foregroundColor: Colors.white,
                    shadowColor: Colors.transparent,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: Color(0xFF2E3448), width: 1.2),
                    ),
                  ),
                  onPressed: _nextPage,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        t('GET STARTED', 'دەستپێکردن', 'البدء'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        color: Colors.white,
                        size: 20,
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

  // ═══════════════════════════════════════════════════════════════
  //  STEP 2: LANGUAGE SELECTION
  // ═══════════════════════════════════════════════════════════════
  Widget _buildStep2(String Function(String, String, [String?]) t) {
    return FadeTransition(
      opacity: _fadeAnim,
      child: SlideTransition(
        position: _slideAnim,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Language Icon Box
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF141722),
                  border: Border.all(color: const Color(0xFF2E3448), width: 1.2),
                ),
                child: const Icon(
                  Icons.translate_rounded,
                  size: 40,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 28),

              Text(
                t('Choose Your Language', 'زمانەکەت هەڵبژێرە', 'اختر لغتك'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.5,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                t(
                  'You can change this later in settings',
                  'دواتر لە ڕێکخستنەکان دەتوانیت بیگۆڕیت',
                  'يمكنك تغيير هذا لاحقاً في الإعدادات',
                ),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.45),
                  fontSize: 13.5,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 38),

              _buildLangBtn('کوردی (سۆرانی)', 'ckb', 0),
              const SizedBox(height: 12),
              _buildLangBtn('Kurdî (Kurmancî)', 'kmr', 1),
              const SizedBox(height: 12),
              _buildLangBtn('العربية', 'ar', 2),
              const SizedBox(height: 12),
              _buildLangBtn('English', 'en', 3),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLangBtn(String title, String code, int index) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 500 + index * 120),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 16 * (1 - value)),
            child: child,
          ),
        );
      },
      child: SizedBox(
        width: 320,
        height: 56,
        child: Material(
          color: const Color(0xFF141722),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFF262B3A), width: 1.2),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              ref.read(appLocaleProvider.notifier).setLocale(Locale(code));
              await _finishOnboarding();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: Colors.white.withValues(alpha: 0.35),
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════
  //  HELPERS
  // ═══════════════════════════════════════════════════════════════
  Widget _chip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF141722),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF262B3A)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.8),
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
