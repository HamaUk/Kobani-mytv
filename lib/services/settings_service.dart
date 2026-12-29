import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme.dart';
import '../core/baz_theme.dart';

/// How much the player buffers before it starts.
///
/// Read by the native ExoPlayer ([NativeExoPlayer.buildPlayer]) when the
/// process starts, so a change takes effect after the app is reopened — the
/// same behaviour the reference settings screen describes.
enum BufferLevel { low, normal, high }

/// Persisted user preferences (read by [SettingsScreen] and [PlayerScreen]).
class AppSettingsData {
  final bool keepScreenOnWhilePlaying;
  final BoxFit videoFit;
  final bool autoHidePlayerControls;
  final bool showOnScreenClock;
  final bool reduceMotion;
  final AppGradientPreset gradientPreset;
  final double subtitleFontSize;
  final int subtitleColor; // ARGB
  final int subtitleBgColor; // ARGB
  final bool dataSaverMode;
  final bool hardwareAcceleration;

  // ── Playback / interface extras ──────────────────────────────────────────
  /// ExoPlayer buffer size — see [BufferLevel].
  final BufferLevel bufferLevel;

  /// Seconds the on-screen channel info panel stays up before it hides.
  final int infoCardSeconds;

  /// Use a 12-hour clock instead of 24-hour.
  final bool clock12h;

  /// Draw the resolution badge (HD / FHD / 4K) on channel cards.
  final bool showResolutionBadge;

  /// Pressing Back twice on the dashboard exits the app instead of doing
  /// nothing.
  final bool doubleBackToExit;

  /// Reopen the channel that was playing last time the app started.
  final bool resumeLastChannel;

  /// Ask "still watching?" after a long idle stretch of playback.
  final bool stillWatching;

  /// Preferred audio track language: `auto`, `ar`, `en` or `ku`.
  final String audioLanguage;

  /// Which palette family drives the accent.
  ///
  /// `false` keeps Brusk's original 8 gradient presets; `true` switches to the
  /// 6 Baz palettes. The two models are kept side by side so a user who never
  /// turns Baz on sees no change at all, and the existing saved
  /// [gradientPreset] keeps resolving either way.
  final bool useBazTheme;

  /// The active Baz palette (only read while [useBazTheme] is true).
  final BazPalette bazPalette;

  const AppSettingsData({
    this.keepScreenOnWhilePlaying = true,
    this.videoFit = BoxFit.fill,
    this.autoHidePlayerControls = true,
    this.showOnScreenClock = false,
    this.reduceMotion = true, // Changed to true per request
    this.gradientPreset = AppGradientPreset.emberGlow,
    this.subtitleFontSize = 20.0,
    this.subtitleColor = 0xFFFFFFFF, // White
    this.subtitleBgColor = 0x73000000, // 45% Black
    this.dataSaverMode = false,
    this.hardwareAcceleration = true,
    this.bufferLevel = BufferLevel.normal,
    this.infoCardSeconds = 5,
    this.clock12h = false,
    this.showResolutionBadge = true,
    this.doubleBackToExit = true,
    this.resumeLastChannel = false,
    this.stillWatching = false,
    this.audioLanguage = 'auto',
    this.useBazTheme = false,
    this.bazPalette = BazPalette.amber,
  });

  static Future<AppSettingsData> load() async {
    final p = await SharedPreferences.getInstance();

    return AppSettingsData(
      keepScreenOnWhilePlaying: p.getBool(_kKeepScreenOn) ?? true,
      videoFit: _decodeFit(p.getString(_kVideoFit) ?? 'fill'),
      autoHidePlayerControls: p.getBool(_kAutoHideControls) ?? true,
      showOnScreenClock: p.getBool(_kShowClock) ?? false,
      reduceMotion: p.getBool(_kReduceMotion) ?? true, // Changed fallback to true
      gradientPreset: _decodeGradientPreset(p.getString(_kGradientPreset)),
      subtitleFontSize: p.getDouble(_kSubtitleFontSize) ?? 20.0,
      subtitleColor: p.getInt(_kSubtitleColor) ?? 0xFFFFFFFF,
      subtitleBgColor: p.getInt(_kSubtitleBgColor) ?? 0x73000000,
      dataSaverMode: p.getBool(_kDataSaverMode) ?? false,
      hardwareAcceleration: p.getBool(_kHardwareAcceleration) ?? true,
      bufferLevel: _decodeBufferLevel(p.getString(_kBufferLevel)),
      infoCardSeconds: (p.getInt(_kInfoCardSeconds) ?? 5).clamp(1, 30),
      clock12h: p.getBool(_kClock12h) ?? false,
      showResolutionBadge: p.getBool(_kResolutionBadge) ?? true,
      doubleBackToExit: p.getBool(_kDoubleBackExit) ?? true,
      resumeLastChannel: p.getBool(_kResumeLastChannel) ?? false,
      stillWatching: p.getBool(_kStillWatching) ?? false,
      audioLanguage: _decodeAudioLanguage(p.getString(_kAudioLanguage)),
      useBazTheme: p.getBool(_kUseBazTheme) ?? false,
      bazPalette: decodeBazPalette(p.getString(_kBazPalette)),
    );
  }

  Future<void> persist() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kKeepScreenOn, keepScreenOnWhilePlaying);
    await p.setString(_kVideoFit, _encodeFit(videoFit));
    await p.setBool(_kAutoHideControls, autoHidePlayerControls);
    await p.setBool(_kShowClock, showOnScreenClock);
    await p.setBool(_kReduceMotion, reduceMotion);
    await p.setString(_kGradientPreset, gradientPreset.name);
    await p.setDouble(_kSubtitleFontSize, subtitleFontSize);
    await p.setInt(_kSubtitleColor, subtitleColor);
    await p.setInt(_kSubtitleBgColor, subtitleBgColor);
    await p.setBool(_kDataSaverMode, dataSaverMode);
    await p.setBool(_kHardwareAcceleration, hardwareAcceleration);
    await p.setString(_kBufferLevel, bufferLevel.name);
    await p.setInt(_kInfoCardSeconds, infoCardSeconds);
    await p.setBool(_kClock12h, clock12h);
    await p.setBool(_kResolutionBadge, showResolutionBadge);
    await p.setBool(_kDoubleBackExit, doubleBackToExit);
    await p.setBool(_kResumeLastChannel, resumeLastChannel);
    await p.setBool(_kStillWatching, stillWatching);
    await p.setString(_kAudioLanguage, audioLanguage);
    await p.setBool(_kUseBazTheme, useBazTheme);
    await p.setString(_kBazPalette, bazPalette.name);
  }

  AppSettingsData copyWith({
    bool? keepScreenOnWhilePlaying,
    BoxFit? videoFit,
    bool? autoHidePlayerControls,
    bool? showOnScreenClock,
    bool? reduceMotion,
    AppGradientPreset? gradientPreset,
    double? subtitleFontSize,
    int? subtitleColor,
    int? subtitleBgColor,
    bool? dataSaverMode,
    bool? hardwareAcceleration,
    BufferLevel? bufferLevel,
    int? infoCardSeconds,
    bool? clock12h,
    bool? showResolutionBadge,
    bool? doubleBackToExit,
    bool? resumeLastChannel,
    bool? stillWatching,
    String? audioLanguage,
    bool? useBazTheme,
    BazPalette? bazPalette,
  }) {
    return AppSettingsData(
      keepScreenOnWhilePlaying: keepScreenOnWhilePlaying ?? this.keepScreenOnWhilePlaying,
      videoFit: videoFit ?? this.videoFit,
      autoHidePlayerControls: autoHidePlayerControls ?? this.autoHidePlayerControls,
      showOnScreenClock: showOnScreenClock ?? this.showOnScreenClock,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      gradientPreset: gradientPreset ?? this.gradientPreset,
      subtitleFontSize: subtitleFontSize ?? this.subtitleFontSize,
      subtitleColor: subtitleColor ?? this.subtitleColor,
      subtitleBgColor: subtitleBgColor ?? this.subtitleBgColor,
      dataSaverMode: dataSaverMode ?? this.dataSaverMode,
      hardwareAcceleration: hardwareAcceleration ?? this.hardwareAcceleration,
      bufferLevel: bufferLevel ?? this.bufferLevel,
      infoCardSeconds: infoCardSeconds ?? this.infoCardSeconds,
      clock12h: clock12h ?? this.clock12h,
      showResolutionBadge: showResolutionBadge ?? this.showResolutionBadge,
      doubleBackToExit: doubleBackToExit ?? this.doubleBackToExit,
      resumeLastChannel: resumeLastChannel ?? this.resumeLastChannel,
      stillWatching: stillWatching ?? this.stillWatching,
      audioLanguage: audioLanguage ?? this.audioLanguage,
      useBazTheme: useBazTheme ?? this.useBazTheme,
      bazPalette: bazPalette ?? this.bazPalette,
    );
  }

  static String _encodeFit(BoxFit fit) {
    return switch (fit) {
      BoxFit.contain => 'contain',
      BoxFit.cover => 'cover',
      BoxFit.fill => 'fill',
      BoxFit.fitWidth => 'fitWidth',
      BoxFit.fitHeight => 'fitHeight',
      BoxFit.scaleDown => 'scaleDown',
      BoxFit.none => 'none',
    };
  }

  static BoxFit _decodeFit(String key) {
    return switch (key) {
      'contain' => BoxFit.contain, // Bug 8 fix: was missing, caused setting to reset to fill
      'cover' => BoxFit.cover,
      'fill' => BoxFit.fill,
      'fitWidth' => BoxFit.fitWidth,
      'fitHeight' => BoxFit.fitHeight,
      'scaleDown' => BoxFit.scaleDown,
      'none' => BoxFit.none,
      _ => BoxFit.fill,
    };
  }

  static AppGradientPreset _decodeGradientPreset(String? raw) {
    if (raw == null) return AppGradientPreset.emberGlow;
    return AppGradientPreset.values.firstWhere(
      (v) => v.name == raw,
      orElse: () => AppGradientPreset.emberGlow,
    );
  }

  static BufferLevel _decodeBufferLevel(String? raw) {
    return switch (raw) {
      'low' => BufferLevel.low,
      'high' => BufferLevel.high,
      _ => BufferLevel.normal,
    };
  }

  static String _decodeAudioLanguage(String? raw) {
    return switch (raw) {
      'ar' || 'en' || 'ku' => raw!,
      _ => 'auto',
    };
  }

  /// Resolve a persisted Baz palette name, falling back to Amber.
  ///
  /// Public because the theme page and the theme builder both need to agree
  /// on the fallback.
  static BazPalette decodeBazPalette(String? raw) {
    if (raw == null) return BazPalette.amber;
    return BazPalette.values.firstWhere(
      (v) => v.name == raw,
      orElse: () => BazPalette.amber,
    );
  }

  static String labelForFit(BoxFit fit) {
    return switch (fit) {
      BoxFit.contain => 'Contain (letterbox)',
      BoxFit.cover => 'Cover (crop)',
      BoxFit.fill => 'Stretch',
      BoxFit.fitWidth => 'Fit width',
      BoxFit.fitHeight => 'Fit height',
      BoxFit.scaleDown => 'Scale down',
      BoxFit.none => 'None (native size)',
    };
  }
}

const _kKeepScreenOn = 'settings_keep_screen_on';
const _kVideoFit = 'settings_video_fit';
const _kAutoHideControls = 'settings_auto_hide_controls';
const _kShowClock = 'settings_show_clock';
const _kReduceMotion = 'settings_reduce_motion';
const _kGradientPreset = 'settings_gradient_preset';
const _kSubtitleFontSize = 'settings_subtitle_font_size';
const _kSubtitleColor = 'settings_subtitle_color';
const _kSubtitleBgColor = 'settings_subtitle_bg_color';
const _kDataSaverMode = 'settings_data_saver_mode';
const _kHardwareAcceleration = 'settings_hardware_acceleration';
const _kBufferLevel = 'settings_buffer_level';
const _kInfoCardSeconds = 'settings_info_card_seconds';
const _kClock12h = 'settings_clock_12h';
const _kResolutionBadge = 'settings_resolution_badge';
const _kDoubleBackExit = 'settings_double_back_exit';
const _kResumeLastChannel = 'settings_resume_last_channel';
const _kStillWatching = 'settings_still_watching';
const _kAudioLanguage = 'settings_audio_language';
const _kUseBazTheme = 'settings_use_baz_theme';
const _kBazPalette = 'settings_baz_palette';
