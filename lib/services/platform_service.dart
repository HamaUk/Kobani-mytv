import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DeviceType { phone, tv, web }

class PlatformService {
  static Future<DeviceType> getDeviceType() async {
    if (kIsWeb) return DeviceType.web;

    if (Platform.isAndroid) {
      // 1. First check user preference if explicitly set to tv
      try {
        final prefs = await SharedPreferences.getInstance();
        final mode = prefs.getString('device_mode');
        if (mode == 'tv') return DeviceType.tv;
      } catch (e) {
        debugPrint('Caught error reading device_mode: $e');
      }

      // 2. Call native Android hardware check via MethodChannel (comprehensive checks)
      try {
        const platform = MethodChannel('com.optic.iptv/device');
        final isTv = await platform.invokeMethod<bool>('isTelevision');
        if (isTv == true) return DeviceType.tv;
      } catch (e) {
        debugPrint('MethodChannel isTelevision error: $e');
      }

      // 3. Fallback device info checks in Dart
      try {
        final deviceInfo = DeviceInfoPlugin();
        final androidInfo = await deviceInfo.androidInfo;

        final isTv = androidInfo.systemFeatures.contains('android.software.leanback') ||
            androidInfo.systemFeatures.contains('android.hardware.type.television') ||
            !androidInfo.systemFeatures.contains('android.hardware.touchscreen');
        if (isTv) return DeviceType.tv;

        final devStrings = '${androidInfo.model} ${androidInfo.device} ${androidInfo.product} ${androidInfo.brand} ${androidInfo.hardware} ${androidInfo.manufacturer}'.toLowerCase();
        final tvKeywords = [
          'mytv', 'my tv', 'my-tv', 'my_tv', 'tvbox', 'tv_box', 'tv box',
          'smarttv', 'smart tv', 'amlogic', 'rockchip', 'allwinner', 'mstar',
          'x96', 'tx3', 't95', 'h96', 'tanix', 'mxq', 'a95x', 'hk1', 'vontar',
          'mecool', 'beelink', 'minix', 'mibox', 'mitv', 'firetv', 'aft', 'shield', 'bravia', 'stb', 'ott'
        ];
        if (tvKeywords.any((k) => devStrings.contains(k))) {
          return DeviceType.tv;
        }

        // Also check if model/product contains "tv" or "box"
        if (RegExp(r'\b(tv|box|stb)\b').hasMatch(androidInfo.model.toLowerCase()) ||
            RegExp(r'\b(tv|box|stb)\b').hasMatch(androidInfo.device.toLowerCase())) {
          return DeviceType.tv;
        }
      } catch (e) {
        debugPrint('DeviceInfo check error: $e');
      }

      // If user had manually selected phone mode on a real phone
      try {
        final prefs = await SharedPreferences.getInstance();
        final mode = prefs.getString('device_mode');
        if (mode == 'phone') return DeviceType.phone;
      } catch (_) {}
    }

    return DeviceType.phone;
  }
}

final deviceTypeProvider = FutureProvider<DeviceType>((ref) async {
  return PlatformService.getDeviceType();
});

class SecurityService {
  static const _channel = MethodChannel('com.optic.iptv/device');

  // Comprehensive blacklist of packet sniffers, MITM proxies, and VPN apps
  static const _blacklistedPackages = [
    // ── Packet Capture / Sniffer Apps ──────────────────────────────────
    // HttpCanary (used in the screenshot)
    'com.guoshi.httpcanary',
    'com.guoshi.httpcanary.premium',
    // PCAPdroid variants
    'com.emanuelef.remote_capture',
    'com.egorovandmax.android.pcapreader',
    'com.egorovandmax.pcapdroid',
    // Packet Capture (no-root MITM via local VPN)
    'app.greyshirts.sslcapture',
    // Kismet Android packet capture
    'com.kismetwireless.android.pcapcapture',
    // EvBad Packet Capture
    'com.evbadroid.packetcapture',
    // tPacketCapture
    'jp.co.taosoftware.android.packetcapture',
    // Koushik Dutta tether (often used as traffic relay)
    'com.koushikdutta.tether',
    // Network Packet Capture
    'com.minhui.networkcapture',
    // PCAPRemote (Wireshark remote capture)
    'com.egorovandreyrm.pcapremote',

    // ── MITM Proxy / Debugging Tools ───────────────────────────────────
    // Reqable (modern HTTPS sniffer/debugger)
    'com.reqable.android',
    // Proxyman
    'com.proxyman.android',
    // HTTP Toolkit (multiple package variants)
    'tech.httptoolkit.android',
    'tech.httptoolkit.android.v1',
    'com.netsparker.httptoolkit',
    // GrayMitten Proxy Capture
    'com.greaymitten.proxycapture',
    // JRummy Network Monitor
    'com.jrummyapps.network.monitor',
    // HTTP Capture
    'com.daasuu.httpcapture',
    // Fiddler Everywhere
    'com.telerik.fiddler',
    // Burp Suite
    'net.portswigger.burp',

    // ── VPN-based Traffic Analyzers ────────────────────────────────────
    // Nighthawk VPN Pro (traffic analyzer)
    'com.nighthawkapps.vpnpro',
    // Sniffer VPN Capture
    'com.sniffer.vpn.capture',
    // Vysor (USB mirror, can relay traffic)
    'com.koushikdutta.vysor',
    // Fingbox / network scanner
    'org.secfirst.fingbox',

    // ── Frida / Dynamic Instrumentation Tools ──────────────────────────
    // Frida server wrappers
    'com.elementary.frida',
    're.frida.server',
    'com.fridatools',
    // Kali NetHunter (full hacking suite)
    'com.offsec.nethunter',
    // Needle (iOS/Android pentest framework)
    'com.sensepost.needle',

    // ── Root / Hook Frameworks ─────────────────────────────────────────
    // Xposed / LSPosed (can hook any method call)
    'de.robv.android.xposed.installer',
    'org.lsposed.manager',
    'io.github.lsposed.manager',

    // ── General Network / SSH Tools (often used in sniffer pipelines) ──
    // Termux (can run tcpdump, mitmproxy, etc.)
    'com.termux',
    // JuiceSSH (SSH tunneling)
    'com.sonelli.juicessh',
    // ConnectBot (SSH tunneling)
    'org.connectbot',
  ];

  /// Uses the native Android ConnectivityManager to check if VPN or
  /// system proxy is active. Far more reliable than Dart's NetworkInterface.
  static Future<bool> isVpnOrProxyActive() async {
    try {
      final result = await _channel.invokeMethod<bool>('isVpnOrProxyActive');
      return result ?? false;
    } catch (e) {
      debugPrint('Native VPN check failed, falling back to Dart: $e');
      // Fallback: Dart-level network interface check
      try {
        final interfaces = await NetworkInterface.list(
            includeLoopback: false, type: InternetAddressType.any);
        for (final iface in interfaces) {
          final name = iface.name.toLowerCase();
          if (name.contains('tun') ||
              name.contains('tap') ||
              name.contains('ppp') ||
              name.contains('ipsec') ||
              name.startsWith('utun')) {
            return true;
          }
        }
      } catch (e) { debugPrint('Caught error in platform_service.dart: $e'); }
      return false;
    }
  }

  static Future<List<String>> checkInstalledBlacklistedPackages() async {
    final found = <String>[];
    if (!Platform.isAndroid) return found;

    // One batched native call for the whole blacklist. The previous version
    // awaited `isPackageInstalled` once per entry (~40 sequential round trips),
    // and because the global security gate waits on this future, that loop was
    // a large part of why a cold start felt slow.
    try {
      final installed = await _channel.invokeListMethod<String>(
        'installedPackages',
        {'packageNames': _blacklistedPackages},
      );
      if (installed != null) return installed;
    } catch (e) {
      debugPrint('Batch package check failed, falling back: $e');
    }

    // Fallback for an older native shell that only knows the single-package
    // method. Still awaited in parallel so it cannot serialise the startup.
    final results = await Future.wait(_blacklistedPackages.map((pkg) async {
      try {
        final isInstalled = await _channel
            .invokeMethod<bool>('isPackageInstalled', {'packageName': pkg});
        return isInstalled == true ? pkg : null;
      } catch (_) {
        return null;
      }
    }));
    for (final pkg in results) {
      if (pkg != null) found.add(pkg);
    }
    return found;
  }

  static Future<List<String>> checkMaliciousApps({bool checkPackages = true}) async {
    final foundApps = <String>[];

    // 1. Native VPN/Proxy check (most reliable)
    try {
      if (await isVpnOrProxyActive()) {
        foundApps.add('Active VPN/Proxy Detected');
      }
    } catch (e) {
      debugPrint('VPN check failed: $e');
    }

    // 2. Check for sniffing/hacking apps (Android only)
    if (Platform.isAndroid && checkPackages) {
      final pkgs = await checkInstalledBlacklistedPackages();
      foundApps.addAll(pkgs);

      // 3. Emulator / Virtual Device Detection
      try {
        final androidInfo = await DeviceInfoPlugin().androidInfo;
        if (!androidInfo.isPhysicalDevice) {
          foundApps.add('Emulator/Virtual Device Detected');
        }
      } catch (e) {
        debugPrint('Failed to check physical device: $e');
      }
    }

    return foundApps;
  }
}

final securityCheckProvider = StreamProvider<List<String>>((ref) async* {
  bool isDisposed = false;
  ref.onDispose(() {
    isDisposed = true;
  });

  var installedThreats = <String>[];

  // Immediate initial comprehensive check
  try {
    installedThreats = await SecurityService.checkInstalledBlacklistedPackages();
    final initial = <String>[];
    if (await SecurityService.isVpnOrProxyActive()) {
      initial.add('Active VPN/Proxy Detected');
    }
    initial.addAll(installedThreats);
    yield initial;
  } catch (e) {
    debugPrint('Security check initial failed: $e');
    yield <String>[];
  }

  // Continuous monitoring loop
  int tick = 0;
  while (!isDisposed) {
    await Future.delayed(const Duration(seconds: 2));
    if (isDisposed) break;

    try {
      tick++;
      final currentViolations = <String>[];

      // 1. Check VPN / Proxy state
      if (await SecurityService.isVpnOrProxyActive()) {
        currentViolations.add('Active VPN/Proxy Detected');
      }

      // 2. Re-verify installed packages periodically (or whenever a threat was previously found)
      if (tick % 3 == 0 || installedThreats.isNotEmpty) {
        installedThreats = await SecurityService.checkInstalledBlacklistedPackages();
      }

      // 3. Combine both VPN violations and installed threats
      currentViolations.addAll(installedThreats);

      yield currentViolations;
    } catch (e) {
      debugPrint('Security loop check error: $e');
    }
  }
});

