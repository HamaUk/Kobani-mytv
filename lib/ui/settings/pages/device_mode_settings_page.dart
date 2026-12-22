import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme.dart';
import '../../../l10n/app_strings.dart';
import '../../../providers/app_locale_provider.dart';
import '../../../providers/ui_settings_provider.dart';
import '../../../services/platform_service.dart';
import '../settings_kit.dart';
import 'base_settings_page.dart';

/// Manual override for the "touch UI vs TV remote UI" decision.
///
/// Auto-detection is right almost everywhere, but a car head unit (BYD DiLink,
/// Android Automotive, aftermarket IVI) looks a lot like a TV box: no telephony,
/// no battery, a wide landscape panel. If a unit is still misclassified, this
/// screen lets the driver force the touch interface without a reinstall.
class DeviceModeSettingsPage extends ConsumerStatefulWidget {
  const DeviceModeSettingsPage({super.key});

  @override
  ConsumerState<DeviceModeSettingsPage> createState() =>
      _DeviceModeSettingsPageState();
}

class _DeviceModeSettingsPageState
    extends ConsumerState<DeviceModeSettingsPage> {
  String? _mode;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _mode = prefs.getString('device_mode');
      _loading = false;
    });
  }

  Future<void> _select(String mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('device_mode', mode);
    // Marks this as a deliberate choice. Onboarding writes the same key with
    // the auto-detected value, and a stale auto "tv" from an older build must
    // not lock a car head unit into the TV shell — only this flag wins.
    await prefs.setBool('device_mode_explicit', true);
    if (!mounted) return;
    setState(() => _mode = mode);
    // Re-run the device classification so the choice takes effect right away
    // instead of waiting for the next cold start.
    ref.invalidate(deviceTypeProvider);
  }

  @override
  Widget build(BuildContext context) {
    final uiLocale = ref.watch(appLocaleProvider);
    final s = AppStrings(uiLocale);
    final uiSettings =
        ref.watch(appUiSettingsProvider).asData?.value ??
        const AppSettingsData();
    final accent = AppTheme.accentColor(uiSettings.gradientPreset);
    final reduceMotion = uiSettings.reduceMotion;

    // A null value means "not chosen yet": the app will auto-detect.
    final effective = _mode ?? 'phone';

    return BaseSettingsPage(
      title: s.deviceModeTitle,
      subtitle: s.deviceModeSub,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SettingsSectionHeader(
                        label: s.deviceModeTitle,
                        accent: accent,
                      ),
                      SettingsCard(
                        child: Column(
                          children: [
                            SettingsChoiceTile(
                              title: s.deviceModeTouch,
                              selected: effective != 'tv',
                              accent: accent,
                              leading: const SettingsIconChip(
                                icon: Icons.touch_app_rounded,
                                color: Color(0xFF0A84FF),
                              ),
                              onTap: () => _select('phone'),
                            ),
                            const SettingsRowDivider(),
                            SettingsChoiceTile(
                              title: s.deviceModeTv,
                              selected: effective == 'tv',
                              accent: accent,
                              leading: const SettingsIconChip(
                                icon: Icons.tv_rounded,
                                color: Color(0xFFFF9F0A),
                              ),
                              onTap: () => _select('tv'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: SettingsStyle.sectionGap),
                SettingsEntrance(
                  index: 1,
                  reduceMotion: reduceMotion,
                  child: SettingsNote(text: s.deviceModeRestartHint),
                ),
              ],
            ),
    );
  }
}
