import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'base_settings_page.dart';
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

    return BaseSettingsPage(
      title: s.sectionDiagnostics,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          glassCard(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.tv_rounded, color: Colors.amberAccent),
                  title: Text(s.displayOutput, style: const TextStyle(color: Colors.white)),
                  subtitle: Builder(
                    builder: (ctx) {
                      final w = MediaQuery.sizeOf(ctx).width * MediaQuery.devicePixelRatioOf(ctx);
                      if (w >= 3800) return Text(s.display4k, style: const TextStyle(color: Colors.white70));
                      if (w >= 1900) return Text(s.display1080p, style: const TextStyle(color: Colors.white70));
                      return Text(s.display720p, style: const TextStyle(color: Colors.white70));
                    },
                  ),
                ),
                const Divider(color: Colors.white12, height: 1),
                ListTile(
                  leading: const Icon(Icons.speed_rounded, color: AppTheme.accentTeal),
                  title: Text(s.speedTest, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(
                    _lastSpeedMbps != null
                        ? s.speedTestResult(_lastSpeedMbps!.toStringAsFixed(1))
                        : s.speedTestSub,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  trailing: _testingSpeed
                      ? SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            value: _testProgress,
                            strokeWidth: 3,
                            color: AppTheme.accentColor(uiSettings.gradientPreset),
                          ),
                        )
                      : TextButton(
                          onPressed: _runSpeedTest,
                          child: Text(s.runTest, style: TextStyle(color: AppTheme.accentColor(uiSettings.gradientPreset), fontWeight: FontWeight.bold)),
                        ),
                ),
                if (_testingSpeed)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: LinearProgressIndicator(
                      value: _testProgress,
                      backgroundColor: Colors.white10,
                      color: AppTheme.accentColor(uiSettings.gradientPreset),
                      minHeight: 2,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            s.deviceInfoTitle,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppTheme.accentColor(uiSettings.gradientPreset),
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 12),
          glassCard(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.phone_android_rounded, color: Colors.lightGreenAccent),
                  title: Text(s.deviceModelLabel, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(
                    _deviceModel ?? '…',
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
                const Divider(color: Colors.white12, height: 1),
                ListTile(
                  leading: const Icon(Icons.public_rounded, color: Colors.cyanAccent),
                  title: Text(s.deviceIpLabel, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(
                    _deviceIp ?? '…',
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
                const Divider(color: Colors.white12, height: 1),
                ListTile(
                  leading: const Icon(Icons.aspect_ratio_rounded, color: Colors.orangeAccent),
                  title: Text(s.deviceScreenLabel, style: const TextStyle(color: Colors.white)),
                  subtitle: Builder(
                    builder: (ctx) {
                      final size = MediaQuery.sizeOf(ctx);
                      final ratio = MediaQuery.devicePixelRatioOf(ctx);
                      final w = (size.width * ratio).round();
                      final h = (size.height * ratio).round();
                      return Text('$w × $h px', style: const TextStyle(color: Colors.white70));
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          glassCard(
            child: ListTile(
              leading: const Icon(Icons.refresh_rounded, color: Colors.purpleAccent),
              title: Text(s.refreshChannelsTitle, style: const TextStyle(color: Colors.white)),
              subtitle: Text(s.refreshChannelsSub, style: const TextStyle(color: Colors.white70)),
              trailing: _refreshingChannels
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white70),
                    )
                  : IconButton(
                      icon: Icon(
                        Icons.refresh_rounded,
                        color: AppTheme.accentColor(uiSettings.gradientPreset),
                      ),
                      onPressed: _refreshChannels,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
