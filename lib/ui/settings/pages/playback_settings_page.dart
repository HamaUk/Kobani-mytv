import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'base_settings_page.dart';
import '../../../core/theme.dart';
import '../../../l10n/app_strings.dart';
import '../../../providers/app_locale_provider.dart';
import '../../../providers/ui_settings_provider.dart';

class PlaybackSettingsPage extends ConsumerWidget {
  const PlaybackSettingsPage({super.key});

  static const _fitChoices = <BoxFit>[
    BoxFit.contain,
    BoxFit.cover,
    BoxFit.fill,
    BoxFit.fitWidth,
    BoxFit.fitHeight,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uiLocale = ref.watch(appLocaleProvider);
    final s = AppStrings(uiLocale);
    final uiSettings = ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();

    return BaseSettingsPage(
      title: s.sectionPlayback,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          glassCard(
            child: Column(
              children: [
                SwitchListTile(
                  title: Text(s.keepScreenOnTitle, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(s.keepScreenOnSub, style: const TextStyle(color: Colors.white70)),
                  value: uiSettings.keepScreenOnWhilePlaying,
                  activeTrackColor: AppTheme.accentColor(uiSettings.gradientPreset).withValues(alpha: 0.45),
                  activeThumbColor: AppTheme.accentColor(uiSettings.gradientPreset),
                  onChanged: (v) => ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(keepScreenOnWhilePlaying: v)),
                ),
                const Divider(color: Colors.white12, height: 1),
                SwitchListTile(
                  title: Text(s.autoHideTitle, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(s.autoHideSub, style: const TextStyle(color: Colors.white70)),
                  value: uiSettings.autoHidePlayerControls,
                  activeTrackColor: AppTheme.accentColor(uiSettings.gradientPreset).withValues(alpha: 0.45),
                  activeThumbColor: AppTheme.accentColor(uiSettings.gradientPreset),
                  onChanged: (v) => ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(autoHidePlayerControls: v)),
                ),
                const Divider(color: Colors.white12, height: 1),
                SwitchListTile(
                  title: Text(s.clockTitle, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(s.clockSub, style: const TextStyle(color: Colors.white70)),
                  value: uiSettings.showOnScreenClock,
                  activeTrackColor: AppTheme.accentColor(uiSettings.gradientPreset).withValues(alpha: 0.45),
                  activeThumbColor: AppTheme.accentColor(uiSettings.gradientPreset),
                  onChanged: (v) => ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(showOnScreenClock: v)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            s.sectionSubtitles,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppTheme.accentColor(uiSettings.gradientPreset),
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 8),
          Text(s.subtitleCaption, style: TextStyle(color: Colors.white.withValues(alpha: 0.45), fontSize: 13)),
          const SizedBox(height: 12),
          glassCard(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.subtitleFontSize, style: const TextStyle(color: Colors.white)),
                  Slider(
                    value: uiSettings.subtitleFontSize,
                    min: 10,
                    max: 40,
                    activeColor: AppTheme.accentColor(uiSettings.gradientPreset),
                    onChanged: (v) => ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(subtitleFontSize: v)),
                  ),
                  const SizedBox(height: 16),
                  Text(s.subtitleColor, style: const TextStyle(color: Colors.white)),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _colorCircle(0xFFFFFFFF, uiSettings.subtitleColor, uiSettings, ref), // White
                      _colorCircle(0xFFFFFF00, uiSettings.subtitleColor, uiSettings, ref), // Yellow
                      _colorCircle(0xFF00FFFF, uiSettings.subtitleColor, uiSettings, ref), // Cyan
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(s.subtitleBgOpacity, style: const TextStyle(color: Colors.white)),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _bgCircle(0x00000000, uiSettings.subtitleBgColor, s.subtitleBgOff, uiSettings, ref), // Transparent
                      _bgCircle(0x73000000, uiSettings.subtitleBgColor, s.subtitleBgSemi, uiSettings, ref), // Semi
                      _bgCircle(0xFF000000, uiSettings.subtitleBgColor, s.subtitleBgSolid, uiSettings, ref), // Solid
                    ],
                  ),
                  const SizedBox(height: 24),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    decoration: BoxDecoration(
                      color: Colors.black45,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        color: Color(uiSettings.subtitleBgColor),
                        child: Text(
                          s.subtitleSample,
                          style: TextStyle(
                            color: Color(uiSettings.subtitleColor),
                            fontSize: uiSettings.subtitleFontSize,
                            fontWeight: FontWeight.bold,
                            shadows: const [Shadow(color: Colors.black87, blurRadius: 4)],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            s.sectionVideo,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppTheme.accentColor(uiSettings.gradientPreset),
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 12),
          glassCard(
            child: Column(
              children: [
                for (final fit in _fitChoices)
                  RadioListTile<BoxFit>(
                    value: fit,
                    groupValue: uiSettings.videoFit,
                    activeColor: AppTheme.accentColor(uiSettings.gradientPreset),
                    title: Text(s.fitLabel(fit), style: const TextStyle(color: Colors.white)),
                    onChanged: (v) {
                      if (v != null) ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(videoFit: v));
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            s.sectionPlaybackNetwork,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppTheme.accentColor(uiSettings.gradientPreset),
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 12),
          glassCard(
            child: Column(
              children: [
                SwitchListTile(
                  title: Text(s.hardwareAccel, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(s.hardwareAccelSub, style: const TextStyle(color: Colors.white70)),
                  value: uiSettings.hardwareAcceleration,
                  activeTrackColor: AppTheme.accentColor(uiSettings.gradientPreset).withValues(alpha: 0.45),
                  activeThumbColor: AppTheme.accentColor(uiSettings.gradientPreset),
                  onChanged: (v) => ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(hardwareAcceleration: v)),
                ),
                const Divider(color: Colors.white12, height: 1),
                SwitchListTile(
                  title: Text(s.dataSaver, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(s.dataSaverSub, style: const TextStyle(color: Colors.white70)),
                  value: uiSettings.dataSaverMode,
                  activeTrackColor: AppTheme.accentColor(uiSettings.gradientPreset).withValues(alpha: 0.45),
                  activeThumbColor: AppTheme.accentColor(uiSettings.gradientPreset),
                  onChanged: (v) => ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(dataSaverMode: v)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            s.bufferTitle,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppTheme.accentColor(uiSettings.gradientPreset),
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 4),
          Text(s.bufferSub, style: TextStyle(color: Colors.white.withValues(alpha: 0.45), fontSize: 13)),
          const SizedBox(height: 12),
          glassCard(
            child: Column(
              children: [
                for (final level in BufferLevel.values) ...[
                  RadioListTile<BufferLevel>(
                    value: level,
                    groupValue: uiSettings.bufferLevel,
                    activeColor: AppTheme.accentColor(uiSettings.gradientPreset),
                    title: Text(_bufferLabel(s, level), style: const TextStyle(color: Colors.white)),
                    subtitle: Text(_bufferDescription(level), style: const TextStyle(color: Colors.white54, fontSize: 12)),
                    onChanged: (v) {
                      if (v != null) {
                        ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(bufferLevel: v));
                      }
                    },
                  ),
                  if (level != BufferLevel.values.last) const Divider(color: Colors.white12, height: 1),
                ],
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline_rounded, size: 16, color: Colors.white38),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.bufferNote,
                          style: const TextStyle(color: Colors.white38, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            s.infoCardTitle,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppTheme.accentColor(uiSettings.gradientPreset),
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 12),
          glassCard(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(s.infoCardTitle, style: const TextStyle(color: Colors.white)),
                      ),
                      Text(
                        s.infoCardSeconds(uiSettings.infoCardSeconds),
                        style: TextStyle(
                          color: AppTheme.accentColor(uiSettings.gradientPreset),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: uiSettings.infoCardSeconds.toDouble(),
                    min: 1,
                    max: 30,
                    divisions: 29,
                    label: '${uiSettings.infoCardSeconds}s',
                    activeColor: AppTheme.accentColor(uiSettings.gradientPreset),
                    onChanged: (v) => ref
                        .read(appUiSettingsProvider.notifier)
                        .apply(uiSettings.copyWith(infoCardSeconds: v.round())),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            s.audioLangTitle,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppTheme.accentColor(uiSettings.gradientPreset),
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 4),
          Text(s.audioLangSub, style: TextStyle(color: Colors.white.withValues(alpha: 0.45), fontSize: 13)),
          const SizedBox(height: 12),
          glassCard(
            child: Column(
              children: [
                for (final lang in const ['auto', 'ar', 'en', 'ku']) ...[
                  RadioListTile<String>(
                    value: lang,
                    groupValue: uiSettings.audioLanguage,
                    activeColor: AppTheme.accentColor(uiSettings.gradientPreset),
                    title: Text(_audioLangLabel(s, lang), style: const TextStyle(color: Colors.white)),
                    onChanged: (v) {
                      if (v != null) {
                        ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(audioLanguage: v));
                      }
                    },
                  ),
                  if (lang != 'ku') const Divider(color: Colors.white12, height: 1),
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),
          glassCard(
            child: Column(
              children: [
                SwitchListTile(
                  title: Text(s.stillWatchingTitle, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(s.stillWatchingSub, style: const TextStyle(color: Colors.white70)),
                  value: uiSettings.stillWatching,
                  activeTrackColor: AppTheme.accentColor(uiSettings.gradientPreset).withValues(alpha: 0.45),
                  activeThumbColor: AppTheme.accentColor(uiSettings.gradientPreset),
                  onChanged: (v) => ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(stillWatching: v)),
                ),
                const Divider(color: Colors.white12, height: 1),
                SwitchListTile(
                  title: Text(s.resumeLastChannelTitle, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(s.resumeLastChannelSub, style: const TextStyle(color: Colors.white70)),
                  value: uiSettings.resumeLastChannel,
                  activeTrackColor: AppTheme.accentColor(uiSettings.gradientPreset).withValues(alpha: 0.45),
                  activeThumbColor: AppTheme.accentColor(uiSettings.gradientPreset),
                  onChanged: (v) => ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(resumeLastChannel: v)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _bufferLabel(AppStrings s, BufferLevel level) {
    return switch (level) {
      BufferLevel.low => s.bufferLow,
      BufferLevel.normal => s.bufferNormal,
      BufferLevel.high => s.bufferHigh,
    };
  }

  String _bufferDescription(BufferLevel level) {
    return switch (level) {
      BufferLevel.low => '15s start · 30s ahead',
      BufferLevel.normal => '32s start · 64s ahead',
      BufferLevel.high => '60s start · 120s ahead',
    };
  }

  String _audioLangLabel(AppStrings s, String lang) {
    return switch (lang) {
      'ar' => s.audioLangArabic,
      'en' => s.audioLangEnglish,
      'ku' => s.audioLangKurdish,
      _ => s.audioLangAuto,
    };
  }

  Widget _colorCircle(int colorValue, int activeColor, AppSettingsData uiSettings, WidgetRef ref) {
    final active = activeColor == colorValue;
    return GestureDetector(
      onTap: () => ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(subtitleColor: colorValue)),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: Color(colorValue),
          shape: BoxShape.circle,
          border: Border.all(color: active ? AppTheme.accentColor(uiSettings.gradientPreset) : Colors.white24, width: active ? 3 : 1),
          boxShadow: active ? [BoxShadow(color: AppTheme.accentColor(uiSettings.gradientPreset).withValues(alpha: 0.5), blurRadius: 8)] : [],
        ),
      ),
    );
  }

  Widget _bgCircle(int colorValue, int activeColor, String label, AppSettingsData uiSettings, WidgetRef ref) {
    final active = activeColor == colorValue;
    return GestureDetector(
      onTap: () => ref.read(appUiSettingsProvider.notifier).apply(uiSettings.copyWith(subtitleBgColor: colorValue)),
      child: Column(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Color(colorValue),
              shape: BoxShape.circle,
              border: Border.all(color: active ? AppTheme.accentColor(uiSettings.gradientPreset) : Colors.white24, width: active ? 3 : 1),
            ),
          ),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 12, color: active ? Colors.white : Colors.white54)),
        ],
      ),
    );
  }
}
