import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/theme.dart';
import '../../l10n/app_strings.dart';
import '../../providers/app_locale_provider.dart';
import '../../providers/ui_settings_provider.dart';
import '../../services/playlist_service.dart';
import '../../widgets/kobani_wordmark.dart';
import '../admin/admin_screen.dart';
import 'settings_kit.dart';

import 'pages/theme_settings_page.dart';
import 'pages/manual_sort_settings_page.dart';
import 'pages/language_settings_page.dart';
import 'pages/playback_settings_page.dart';
import 'pages/diagnostic_settings_page.dart';
import 'pages/device_mode_settings_page.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uiLocale = ref.watch(appLocaleProvider);
    final s = AppStrings(uiLocale);
    final uiSettings = ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    final accent = AppTheme.accentColor(uiSettings.gradientPreset);
    final reduceMotion = uiSettings.reduceMotion;

    return Scaffold(
      backgroundColor: AppTheme.backgroundBlack,
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: AppBar(
              backgroundColor: Colors.black.withValues(alpha: 0.55),
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              titleSpacing: 0,
              leading: _GlassBackButton(accent: accent),
              title: Text(
                s.settingsTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                  letterSpacing: 0.4,
                  color: Colors.white,
                ),
              ),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        accent.withValues(alpha: 0.45),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      body: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: AppTheme.settingsBackdropGradient(uiSettings.gradientPreset),
        ),
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              SettingsStyle.pagePadding,
              14,
              SettingsStyle.pagePadding,
              32,
            ),
            children: [
              SettingsEntrance(
                index: 0,
                reduceMotion: reduceMotion,
                child: _SettingsHero(
                  s: s,
                  accent: accent,
                  uiLocale: uiLocale,
                  uiSettings: uiSettings,
                ),
              ),
              const SizedBox(height: SettingsStyle.sectionGap),

              // ── Personalization ──────────────────────────────────────
              SettingsEntrance(
                index: 1,
                reduceMotion: reduceMotion,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SettingsSectionHeader(
                      label: s.settingsGroupPersonalization,
                      accent: accent,
                    ),
                    SettingsCard(
                      child: Column(
                        children: [
                          SettingsNavTile(
                            title: s.sectionInterface,
                            subtitle: s.sectionInterfaceSub,
                            icon: Icons.palette_rounded,
                            iconColor: const Color(0xFFBF5AF2),
                            accent: accent,
                            badge: gradientPresetLabel(uiSettings.gradientPreset, s),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const ThemeSettingsPage()),
                            ),
                          ),
                          const SettingsRowDivider(),
                          SettingsNavTile(
                            title: s.manualSortTitle,
                            subtitle: s.manualSortSub,
                            icon: Icons.reorder_rounded,
                            iconColor: const Color(0xFFFF9F0A),
                            accent: accent,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const ManualSortSettingsPage()),
                            ),
                          ),
                          const SettingsRowDivider(),
                          SettingsNavTile(
                            title: s.sectionLanguage,
                            subtitle: s.sectionLanguageSub,
                            icon: Icons.translate_rounded,
                            iconColor: const Color(0xFF0A84FF),
                            accent: accent,
                            badge: _languageTag(uiLocale),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const LanguageSettingsPage()),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: SettingsStyle.sectionGap),

              // ── Playback & Device ────────────────────────────────────
              SettingsEntrance(
                index: 2,
                reduceMotion: reduceMotion,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SettingsSectionHeader(
                      label: s.settingsGroupPlayback,
                      accent: accent,
                    ),
                    SettingsCard(
                      child: Column(
                        children: [
                          SettingsNavTile(
                            title: s.sectionPlayback,
                            subtitle: s.sectionPlaybackSub,
                            icon: Icons.play_circle_outline_rounded,
                            iconColor: const Color(0xFFFF6B00),
                            accent: accent,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const PlaybackSettingsPage()),
                            ),
                          ),
                          const SettingsRowDivider(),
                          SettingsNavTile(
                            title: s.sectionDiagnostics,
                            subtitle: s.sectionDiagnosticsSub,
                            icon: Icons.monitor_heart_rounded,
                            iconColor: const Color(0xFF5E5CE6),
                            accent: accent,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const DiagnosticSettingsPage()),
                            ),
                          ),
                          const SettingsRowDivider(),
                          SettingsNavTile(
                            title: s.deviceModeTitle,
                            subtitle: s.deviceModeSub,
                            icon: Icons.devices_other_rounded,
                            iconColor: const Color(0xFF30D158),
                            accent: accent,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const DeviceModeSettingsPage()),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: SettingsStyle.sectionGap),
              SettingsEntrance(
                index: 3,
                reduceMotion: reduceMotion,
                child: _SettingsFooter(s: s, accent: accent),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _languageTag(Locale locale) {
    return switch (locale.languageCode) {
      'ar' => 'AR',
      'kmr' => 'KMR',
      'ckb' => 'CKB',
      'en' => 'EN',
      _ => locale.languageCode.toUpperCase(),
    };
  }
}

/// Brand + live summary card at the top of the settings screen.
class _SettingsHero extends StatelessWidget {
  const _SettingsHero({
    required this.s,
    required this.accent,
    required this.uiLocale,
    required this.uiSettings,
  });

  final AppStrings s;
  final Color accent;
  final Locale uiLocale;
  final AppSettingsData uiSettings;

  @override
  Widget build(BuildContext context) {
    return SettingsCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: KobaniWordmark(height: 26),
          ),
          const SizedBox(height: 12),
          Text(
            s.settingsHeroTagline,
            style: const TextStyle(
              color: SettingsStyle.subtitle,
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 16),
          // A tinted strip of the current choices — the same values the
          // cards below edit, so the user sees the state at a glance.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: 0.16)),
            ),
            child: Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                SettingsStat(
                  label: s.settingsStatTheme,
                  value: gradientPresetLabel(uiSettings.gradientPreset, s),
                  accent: accent,
                  icon: Icons.gradient_rounded,
                ),
                SettingsStat(
                  label: s.settingsStatLanguage,
                  value: _languageName(uiLocale.languageCode),
                  accent: accent,
                  icon: Icons.language_rounded,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _languageName(String code) {
    return switch (code) {
      'ar' => s.langArabic,
      'kmr' => s.langKurdishKurmanji,
      'ckb' => s.langKurdishSorani,
      _ => s.langEnglish,
    };
  }
}

/// Version + brand strip closing the page.
///
/// Tapping the strip [adminTapCount] times within [adminTapWindow] opens the
/// admin portal — the only way in, so the entry stays invisible to regular
/// users. The tap target is padded well beyond the text so the gesture is
/// comfortable to perform on a phone.
class _SettingsFooter extends ConsumerStatefulWidget {
  const _SettingsFooter({required this.s, required this.accent});

  final AppStrings s;
  final Color accent;

  /// Taps needed to open the admin portal.
  static const int adminTapCount = 8;

  /// Window in which those taps have to happen.
  static const Duration adminTapWindow = Duration(seconds: 4);

  @override
  ConsumerState<_SettingsFooter> createState() => _SettingsFooterState();
}

class _SettingsFooterState extends ConsumerState<_SettingsFooter> {
  // Cached so a rebuild (theme change, locale change) does not re-query the
  // platform channel and briefly flash the strip back to empty.
  late final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();

  // ── Hidden admin gesture ─────────────────────────────────────────────────
  int _adminTaps = 0;
  DateTime? _adminTapWindowStart;

  void _onFooterTap() {
    final now = DateTime.now();
    final start = _adminTapWindowStart;

    // First tap, or the previous attempt timed out: start a fresh window.
    if (start == null || now.difference(start) > _SettingsFooter.adminTapWindow) {
      _adminTapWindowStart = now;
      _adminTaps = 1;
      return;
    }

    _adminTaps++;

    if (_adminTaps >= _SettingsFooter.adminTapCount) {
      _adminTaps = 0;
      _adminTapWindowStart = null;
      _openAdminPortal();
    }
  }

  Future<void> _openAdminPortal() async {
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const AdminScreen()),
    );
    if (!mounted) return;
    // The admin portal can change channels, groups and settings, so refresh
    // everything the dashboard reads when we come back.
    ref.invalidate(channelsProvider);
    ref.invalidate(groupsProvider);
    ref.invalidate(appUiSettingsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final accent = widget.accent;
    return FutureBuilder<PackageInfo>(
      future: _packageInfo,
      builder: (context, snapshot) {
        final info = snapshot.data;
        final version = info == null ? null : 'v${info.version}+${info.buildNumber}';
        return Column(
          children: [
            Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    Colors.white.withValues(alpha: 0.10),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _onFooterTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      s.appBrand,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.42),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                    if (version != null) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Container(
                          width: 3,
                          height: 3,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent.withValues(alpha: 0.6),
                          ),
                        ),
                      ),
                      Text(
                        version,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.32),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Circular glass back button matching the sub-pages.
class _GlassBackButton extends StatelessWidget {
  const _GlassBackButton({required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: accent.withValues(alpha: 0.22), width: 1),
        ),
        child: Material(
          color: Colors.white.withValues(alpha: 0.06),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.maybePop(context),
            child: const SizedBox(
              width: 38,
              height: 38,
              child: Icon(Icons.arrow_back_rounded, color: Colors.white, size: 19),
            ),
          ),
        ),
      ),
    );
  }
}
