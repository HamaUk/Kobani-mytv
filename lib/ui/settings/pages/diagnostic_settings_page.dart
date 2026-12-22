import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'base_settings_page.dart';
import '../settings_kit.dart';
import '../../../core/theme.dart';
import '../../../l10n/app_strings.dart';
import '../../../providers/app_locale_provider.dart';
import '../../../providers/ui_settings_provider.dart';
import '../../../services/local_catalogue.dart';
import '../../../services/playlist_service.dart';

class DiagnosticSettingsPage extends ConsumerStatefulWidget {
  const DiagnosticSettingsPage({super.key});

  @override
  ConsumerState<DiagnosticSettingsPage> createState() => _DiagnosticSettingsPageState();
}

class _DiagnosticSettingsPageState extends ConsumerState<DiagnosticSettingsPage> {
  bool _testingSpeed = false;
  double? _lastSpeedMbps;
  double _testProgress = 0;

  String? _deviceModel;
  String? _deviceIp;
  bool _refreshingChannels = false;

  @override
  void initState() {
    super.initState();
    _loadDeviceInfo();
  }

  Future<void> _loadDeviceInfo() async {
    String model = 'Unknown';
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      model = '${info.manufacturer} ${info.model}'.trim();
    } catch (_) {
      // Not Android or plugin unavailable — fall back to the OS name.
    }
    final ip = await _resolveLocalIp();
    if (!mounted) return;
    setState(() {
      _deviceModel = model;
      _deviceIp = ip;
    });
  }

  /// Best-effort LAN IPv4 address. Returns null when no interface is up,
  /// which the row renders as an ellipsis.
  Future<String?> _resolveLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !addr.isLinkLocal) return addr.address;
        }
      }
    } catch (_) {
      // Socket access can be denied — leave it unset.
    }
    return null;
  }

  Future<void> _refreshChannels() async {
    if (_refreshingChannels) return;
    setState(() => _refreshingChannels = true);

    try {
      // Drop the in-memory cache and re-read both providers so the dashboard
      // picks up admin-published rows on its next build.
      LocalCatalogue.instance.invalidate();
      ref.invalidate(channelsProvider);
      ref.invalidate(groupsProvider);
      await ref.read(channelsProvider.future);
    } catch (_) {
      // The snackbar below still tells the viewer the reload ran; a failure
      // here only means the dashboard keeps its previous list.
    }

    if (!mounted) return;
    setState(() => _refreshingChannels = false);

    final s = AppStrings(ref.read(appLocaleProvider));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(s.refreshChannelsDone),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _runSpeedTest() async {
    if (_testingSpeed) return;
    setState(() {
      _testingSpeed = true;
      _testProgress = 0;
      _lastSpeedMbps = null;
    });

    final dio = Dio();
    const testUrl = 'https://speed.cloudflare.com/__down?bytes=10485760';
    final startTime = DateTime.now();

    try {
      await dio.get(
        testUrl,
        onReceiveProgress: (count, total) {
          if (mounted) setState(() => _testProgress = count / 10485760);
        },
        options: Options(responseType: ResponseType.bytes),
      );

      final endTime = DateTime.now();
      final durationMs = endTime.difference(startTime).inMilliseconds;
      final megabits = (10485760 * 8) / 1000000;
      final seconds = durationMs / 1000;
      final mbps = megabits / seconds;

      if (mounted) {
        setState(() {
          _lastSpeedMbps = mbps;
          _testingSpeed = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _testingSpeed = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Speed test failed. Check your connection.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final uiLocale = ref.watch(appLocaleProvider);
    final s = AppStrings(uiLocale);
    final uiSettings = ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    final accent = AppTheme.accentColor(uiSettings.gradientPreset);
    final reduceMotion = uiSettings.reduceMotion;

    return BaseSettingsPage(
      title: s.sectionDiagnostics,
      subtitle: s.sectionDiagnosticsSub,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          SettingsStyle.pagePadding,
          16,
          SettingsStyle.pagePadding,
          32,
        ),
        children: [
          SettingsEntrance(
            index: 0,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(label: s.displayOutput, accent: accent),
          ),
          SettingsEntrance(
            index: 1,
            reduceMotion: reduceMotion,
            child: SettingsCard(
              accent: accent,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  SettingsIconChip(icon: Icons.tv_rounded, color: const Color(0xFFFF9F0A)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Builder(
                      builder: (ctx) {
                        final w = MediaQuery.sizeOf(ctx).width * MediaQuery.devicePixelRatioOf(ctx);
                        final String label;
                        if (w >= 3800) {
                          label = s.display4k;
                        } else if (w >= 1900) {
                          label = s.display1080p;
                        } else {
                          label = s.display720p;
                        }
                        return Text(
                          label,
                          style: const TextStyle(
                            color: SettingsStyle.title,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),

          SettingsEntrance(
            index: 2,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(label: s.speedTest, accent: accent),
          ),
          SettingsEntrance(
            index: 3,
            reduceMotion: reduceMotion,
            child: SettingsCard(
              accent: accent,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SettingsIconChip(icon: Icons.speed_rounded, color: accent),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              s.speedTest,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: SettingsStyle.title,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _lastSpeedMbps != null
                                  ? s.speedTestResult(_lastSpeedMbps!.toStringAsFixed(1))
                                  : s.speedTestSub,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: SettingsStyle.subtitle,
                                fontSize: 12.5,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_testingSpeed) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: _testProgress,
                        backgroundColor: Colors.white.withValues(alpha: 0.08),
                        color: accent,
                        minHeight: 6,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${(_testProgress * 100).clamp(0, 100).toStringAsFixed(0)}%',
                      style: TextStyle(
                        color: accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ] else
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        onPressed: _runSpeedTest,
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: Text(s.runTest),
                        style: FilledButton.styleFrom(
                          backgroundColor: accent.withValues(alpha: 0.16),
                          foregroundColor: accent,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: accent.withValues(alpha: 0.32)),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),

          SettingsEntrance(
            index: 4,
            reduceMotion: reduceMotion,
            child: SettingsSectionHeader(label: s.deviceInfoTitle, accent: accent),
          ),
          SettingsEntrance(
            index: 5,
            reduceMotion: reduceMotion,
            child: SettingsCard(
              accent: accent,
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  _InfoRow(
                    icon: Icons.phone_android_rounded,
                    color: const Color(0xFF30D158),
                    label: s.deviceModelLabel,
                    value: _deviceModel ?? '…',
                  ),
                  const SizedBox(height: 12),
                  _InfoRow(
                    icon: Icons.public_rounded,
                    color: const Color(0xFF64D2FF),
                    label: s.deviceIpLabel,
                    value: _deviceIp ?? '…',
                  ),
                  const SizedBox(height: 12),
                  Builder(
                    builder: (ctx) {
                      final size = MediaQuery.sizeOf(ctx);
                      final ratio = MediaQuery.devicePixelRatioOf(ctx);
                      final w = (size.width * ratio).round();
                      final h = (size.height * ratio).round();
                      return _InfoRow(
                        icon: Icons.aspect_ratio_rounded,
                        color: const Color(0xFFFF9F0A),
                        label: s.deviceScreenLabel,
                        value: '$w × $h px',
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SettingsStyle.sectionGap),

          SettingsEntrance(
            index: 6,
            reduceMotion: reduceMotion,
            child: SettingsCard(
              accent: accent,
              child: SettingsNavTile(
                title: s.refreshChannelsTitle,
                subtitle: s.refreshChannelsSub,
                icon: Icons.refresh_rounded,
                iconColor: const Color(0xFFBF5AF2),
                accent: accent,
                onTap: _refreshingChannels ? () {} : _refreshChannels,
                trailing: _refreshingChannels
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2, color: accent),
                      )
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Label/value row used in the device info card.
class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SettingsIconChip(icon: icon, color: color, size: 36),
        const SizedBox(width: 13),
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: SettingsStyle.subtitle,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: SettingsStyle.title,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}
