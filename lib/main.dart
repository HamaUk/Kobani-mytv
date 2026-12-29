import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:aptabase_flutter/aptabase_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:dpad/dpad.dart';
import 'core/theme.dart';
import 'core/security/http_overrides.dart';
import 'providers/app_locale_provider.dart';
import 'providers/session_provider.dart';
import 'providers/ui_settings_provider.dart';
import 'services/notification_service.dart';
import 'services/rtdb.dart';
import 'services/settings_service.dart';
import 'services/analytics_service.dart';
import 'services/auth_service.dart';
import 'ui/dashboard/dashboard_screen.dart';
import 'ui/onboarding/onboarding_screen.dart';
import 'services/platform_service.dart';
import 'package:flutter_jailbreak_detection/flutter_jailbreak_detection.dart';

void main() async {
  HttpOverrides.global = GlobalSecurityHttpOverrides();
  WidgetsFlutterBinding.ensureInitialized();
  

  // Enable edge-to-edge UI so the app draws behind the status and navigation bars
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
  ));

  // ── Startup order matters ───────────────────────────────────────────────────
  // Everything awaited *before* runApp delays the very first frame, which is
  // what makes a cold install feel slow (black screen, then the onboarding
  // slides appear late). Only the two cheap local reads the first screen
  // actually needs are awaited here — SharedPreferences (routing: onboarding vs
  // dashboard, plus the saved language) and the warmed admin-session cache.
  // Firebase, analytics, push registration and the RASP check all move to
  // [_bootstrapServices], which runs after the first frame.
  final prefs = await SharedPreferences.getInstance();

  // Warm the admin session cache so the portal can read the signed-in flag
  // during its very first build. PocketBase is gone, so there is no backend
  // client to initialise — the portal authenticates against built-in
  // credentials and stores the session in prefs.
  await AuthService.warmCache();

  // ── Access-code gate removed ────────────────────────────────────────────────
  // The app used to require an activation code and refused to open
  // the dashboard without one. The catalogue is now bundled in the APK, so
  // there is nothing to authenticate against — the session is always active.
  // `initialCode` is kept only so any stale value in prefs is harmless.
  const initialSession = true;
  final initialCode = prefs.getString('auth_active_code');
  final isFirstLaunch = prefs.getBool('first_launch') ?? true;
  var savedLocale = prefs.getString('settings.app_lang') ?? prefs.getString('app_locale');
  var initialLocaleCode = AppLocaleNotifier.normalizeStoredCode(savedLocale);

  runApp(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith(() => _SeededSessionNotifier(initialSession, initialCode)),
        appLocaleProvider.overrideWith(() => _SeededLocaleNotifier(initialLocaleCode)),
      ],
      child: OpticTvApp(
        initialLoggedIn: initialSession,
        initialCode: initialCode,
        isFirstLaunch: isFirstLaunch,
      ),
    ),
  );

  // Persist the normalised language and warm the slow services off the
  // critical path. Neither blocks or affects the first frame.
  unawaited(prefs.setString('settings.app_lang', initialLocaleCode));
  unawaited(_bootstrapServices());
}

/// Initialises everything that is NOT needed to draw the first frame.
///
/// Each step is isolated so one slow or failing service (Firebase, the push
/// permission dialog, the 3-second RASP timeout) can never hold up the UI
/// again — previously all of this was awaited before `runApp`.
Future<void> _bootstrapServices() async {
  // Firebase MUST be initialized before MethodChannels work
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    // Opens the Realtime Database (admin playlist, announcement, update record,
    // broadcast alerts) with its on-disk cache and releases any listener that
    // was created while Firebase was still starting.
    await Rtdb.initialize();
  } catch (e) {
    debugPrint('Firebase initialization failed: $e');
    Rtdb.markUnavailable();
  }

  // Aptabase Analytics Initialization
  try {
    await Aptabase.init("A-EU-6309896811");
    unawaited(Aptabase.instance.trackEvent("app_open"));
    unawaited(AnalyticsService().trackAppOpen());
  } catch (e) {
    debugPrint('Aptabase initialization failed: $e');
  }

  // Notifications init can fail safely. This one prompts for the notification
  // permission and registers the FCM topic — both are slow, neither is needed
  // to show the onboarding slides.
  try {
    await NotificationService().initialize();
  } catch (e) {
    debugPrint('Notification init failed: $e');
  }

  // RASP Security Check (with timeout to prevent hangs)
  if (Platform.isAndroid || Platform.isIOS) {
    try {
      final bool jailbroken = await FlutterJailbreakDetection.jailbroken
          .timeout(const Duration(seconds: 3), onTimeout: () => false);
      if (jailbroken) {
        debugPrint('Security violation: Device is rooted/jailbroken. Bypassed for Xiaomi fix.');
        // SystemNavigator.pop();
        // return;
      }
    } catch (e) {
      debugPrint('Jailbreak detection failed: $e');
    }
  }
}

class _SeededSessionNotifier extends SessionNotifier {
  _SeededSessionNotifier(this._initial, this._code);
  final bool _initial;
  final String? _code;

  @override
  SessionState build() => SessionState(loggedIn: _initial, activeCode: _code);
}

class _SeededLocaleNotifier extends AppLocaleNotifier {
  _SeededLocaleNotifier(this._code);

  final String _code;

  @override
  Locale build() => Locale(_code);
}

class OpticTvApp extends ConsumerStatefulWidget {
  final bool initialLoggedIn;
  final String? initialCode;
  final bool isFirstLaunch;

  const OpticTvApp({
    super.key,
    required this.initialLoggedIn,
    required this.isFirstLaunch,
    this.initialCode,
  });

  @override
  ConsumerState<OpticTvApp> createState() => _OpticTvAppState();
}

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

class _OpticTvAppState extends ConsumerState<OpticTvApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(sessionProvider.notifier).initialize(widget.initialLoggedIn, widget.initialCode);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!widget.isFirstLaunch) {
        // Re-run security check every time the app comes back to the foreground
        ref.refresh(securityCheckProvider);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final uiLocale = ref.watch(appLocaleProvider);
    final settings = ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    final deviceTypeAsync = ref.watch(deviceTypeProvider);
    final deviceType = deviceTypeAsync.asData?.value ?? DeviceType.phone;

    // Enforce LTR layout direction across all languages as requested
    const appTextDirection = TextDirection.ltr;

    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: 'BRUSK 4K',
      debugShowCheckedModeBanner: false,
      theme: settings.useBazTheme
          ? AppTheme.bazThemeForUi(uiLocale, palette: settings.bazPalette)
          : AppTheme.darkThemeForUi(uiLocale, settings.gradientPreset),
      locale: const Locale('en'),
      builder: (context, child) {
        return Consumer(
          builder: (context, ref, _) {
            final securityCheckAsync = ref.watch(securityCheckProvider);
            return securityCheckAsync.when(
              data: (maliciousApps) {
                if (maliciousApps.isNotEmpty) {
                  return Directionality(
                    textDirection: TextDirection.ltr,
                    child: _buildSecurityWarning(maliciousApps),
                  );
                }
                final dpadBuilder = Dpad.wrap(
                  debugOverlay: false,
                  onBack: () {
                    final ctx = appNavigatorKey.currentContext;
                    if (ctx != null && Navigator.canPop(ctx)) {
                      Navigator.pop(ctx);
                      return true;
                    }
                    return false;
                  },
                );
                final dpadChild = dpadBuilder(context, child);
                return Directionality(
                  textDirection: appTextDirection,
                  child: dpadChild,
                );
              },
              loading: () => const Scaffold(
                backgroundColor: Colors.black,
                body: Center(child: CircularProgressIndicator(color: Color(0xFFE5A922))),
              ),
              error: (_, __) {
                final dpadBuilder = Dpad.wrap(
                  debugOverlay: false,
                  onBack: () {
                    final ctx = appNavigatorKey.currentContext;
                    if (ctx != null && Navigator.canPop(ctx)) {
                      Navigator.pop(ctx);
                      return true;
                    }
                    return false;
                  },
                );
                final dpadChild = dpadBuilder(context, child);
                return Directionality(
                  textDirection: appTextDirection,
                  child: dpadChild,
                );
              },
            );
          },
        );
      },
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en')],
      home: (widget.isFirstLaunch && deviceType != DeviceType.tv)
        ? const OnboardingScreen()
        // No login gate: straight to the dashboard (or the native TV UI).
        : (deviceType == DeviceType.tv
            ? const NativeTvLauncherScreen()
            : const DashboardScreen()),
    );
  }

  Widget _buildSecurityWarning(List<String> apps) {
    return Scaffold(
      backgroundColor: const Color(0xFF090B10),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.redAccent.withValues(alpha: 0.12),
                  border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35), width: 1.5),
                ),
                child: const Icon(Icons.shield_rounded, color: Colors.redAccent, size: 56),
              ),
              const SizedBox(height: 24),
              const Text(
                'Security Warning',
                style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              const Text(
                'We have detected an active VPN/Proxy or a network analysis application installed on your device. To protect our servers and your privacy, please disconnect your VPN and remove any sniffing tools to continue using BRUSK 4K:',
                style: TextStyle(color: Colors.white70, fontSize: 15, height: 1.4),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              ...apps.map((a) => Container(
                margin: const EdgeInsets.only(bottom: 8.0),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF141722),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
                ),
                child: Text(
                  a,
                  style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold, fontSize: 15),
                ),
              )),
              const SizedBox(height: 28),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.redAccent,
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 0,
                ),
                onPressed: () {
                  ref.invalidate(securityCheckProvider);
                },
                child: const Text(
                  'I have resolved the issue, Retry',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NativeTvLauncherScreen extends StatefulWidget {
  const NativeTvLauncherScreen({super.key});
  @override
  State<NativeTvLauncherScreen> createState() => _NativeTvLauncherScreenState();
}

class _NativeTvLauncherScreenState extends State<NativeTvLauncherScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        const platform = MethodChannel('com.optic.iptv/device');
        await platform.invokeMethod('launchTvInterface');
      } catch (_) {}
    });
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: CircularProgressIndicator(color: Color(0xFFE5A922)),
      ),
    );
  }
}
