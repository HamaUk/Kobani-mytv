import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DeviceType { phone, tv, web }

/// Car head-unit / IVI markers (BYD DiLink, Android Automotive, aftermarket
/// units). These screens are touch-first wide panels with no telephony and no
/// battery, which is exactly what the TV-box heuristics look for — so they must
/// be excluded before those heuristics run.
final RegExp _automotiveWordPattern =
    RegExp(r'\b(car|vehicle|ivi|headunit|dilink)\b', caseSensitive: false);

const List<String> _automotiveKeywords = [
  'byd', 'dilink', 'di-link', 'di link',
  'automotive', 'headunit', 'head unit', 'head-unit',
  'cartablet', 'car tablet', 'carpad', 'car pad',
  'caraudio', 'car audio', 'carkit', 'ivi_', 'ivi-',
  'tesla', 'xpeng', 'geely', 'changan',
  'great wall', 'haval', 'denza', 'fangchengbao', 'yangwang',
];

/// True when the device looks like a car head unit rather than a TV or a phone.
bool looksLikeAutomotiveDevice({
  required String devStrings,
  required List<String> systemFeatures,
}) {
  if (systemFeatures.contains('android.hardware.type.automotive') ||
      systemFeatures.contains('android.software.automotive_projection')) {
    return true;
  }
  final lower = devStrings.toLowerCase();
  if (_automotiveKeywords.any(lower.contains)) return true;
  return _automotiveWordPattern.hasMatch(lower);
}

class PlatformService {
  static Future<DeviceType> getDeviceType() async {
    if (kIsWeb) return DeviceType.web;

    if (Platform.isAndroid) {
      // 1. A mode picked by hand on the Device mode settings page wins. Onboarding
      //    also writes `device_mode`, so only the explicit flag is trusted for
      //    "tv": an older build could auto-store "tv" for a car head unit it
      //    misread as a TV box, and that stale value must not win over the
      //    automotive check below.
      try {
        final prefs = await SharedPreferences.getInstance();
        final mode = prefs.getString('device_mode');
        final explicit = prefs.getBool('device_mode_explicit') ?? false;
        if (mode == 'tv') {
          if (explicit) return DeviceType.tv;
          if (!await isAutomotiveDevice()) return DeviceType.tv;
          // Self-heal the stale value so the next start is instant and correct.
          await prefs.setString('device_mode', 'phone');
        }
        // An explicit "touch" choice must also win over the TV heuristics
        // below, otherwise the setting would appear to do nothing.
        if (mode == 'phone' && explicit) return DeviceType.phone;
      } catch (e) {
        debugPrint('Caught error reading device_mode: $e');
      }

      // 2. Native check. `isTelevision` already excludes car head units, and
      //    `isAutomotive` is queried as a belt-and-braces guard for the Dart
      //    fallback below (in case the native side is an older shell). Each
      //    call is isolated: a missing method must not skip the other one.
      try {
        const platform = MethodChannel('com.optic.iptv/device');
        try {
          final isAutomotive = await platform.invokeMethod<bool>('isAutomotive');
          if (isAutomotive == true) return DeviceType.phone;
        } catch (_) {}
        try {
          final isTv = await platform.invokeMethod<bool>('isTelevision');
          if (isTv == true) return DeviceType.tv;
        } catch (e) {
          debugPrint('MethodChannel isTelevision error: $e');
        }
      } catch (e) {
        debugPrint('MethodChannel unavailable: $e');
      }

      // 3. Fallback device info checks in Dart
      try {
        final deviceInfo = DeviceInfoPlugin();
        final androidInfo = await deviceInfo.androidInfo;

        final devStrings = '${androidInfo.model} ${androidInfo.device} ${androidInfo.product} '
                '${androidInfo.brand} ${androidInfo.hardware} ${androidInfo.manufacturer} '
                '${androidInfo.display} ${androidInfo.board} ${androidInfo.fingerprint}'
            .toLowerCase();

        // A car head unit is a touch panel in a wide landscape shell with no
        // telephony and no battery: everything below would call it a TV box.
        if (looksLikeAutomotiveDevice(
          devStrings: devStrings,
          systemFeatures: androidInfo.systemFeatures,
        )) {
          return DeviceType.phone;
        }

        final isTv = androidInfo.systemFeatures.contains('android.software.leanback') ||
            androidInfo.systemFeatures.contains('android.hardware.type.television') ||
            !androidInfo.systemFeatures.contains('android.hardware.touchscreen');
        if (isTv) return DeviceType.tv;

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
      // Fallback: Dart-level network interface check.
      // Skipped on car head units, where "ppp0"/"ccmni0" is the built-in modem,
      // not a tunnel — treating it as a sniffer blocked playback entirely.
      try {
        if (await isFixedOrientationDevice()) return false;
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

      // 3. Emulator / Virtual Device Detection.
      //    Skipped on car head units: Chinese IVI ROMs routinely ship a
      //    "generic"/"unknown" fingerprint, which this check would report as an
      //    emulator and block the whole app behind the security warning.
      try {
        if (!await isFixedOrientationDevice()) {
          final androidInfo = await DeviceInfoPlugin().androidInfo;
          if (!androidInfo.isPhysicalDevice) {
            foundApps.add('Emulator/Virtual Device Detected');
          }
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


/// Cached result of the automotive probe. The probe costs a native round trip
/// plus a device_info lookup, and it runs from every player build, from the
/// security loop and from the orientation helpers. The device identity cannot
/// change while the app runs, so a definitive answer is kept forever.
bool? _automotiveCache;

/// True when this device is a car head unit / IVI unit (BYD DiLink, Android
/// Automotive, aftermarket Chinese units).
///
/// The native side owns the authoritative answer (`isAutomotive`, backed by
/// `FEATURE_AUTOMOTIVE`, `UI_MODE_TYPE_CAR`, build strings and
/// `ro.build.characteristics`). The Dart fallback mirrors it so the
/// classification still works when the native channel is unavailable.
///
/// An inconclusive probe (both the channel and device_info failed) answers
/// `false` but is NOT cached, so a transient startup failure cannot pin the
/// device to the wrong mode for the rest of the session.
Future<bool> isAutomotiveDevice() async {
  final cached = _automotiveCache;
  if (cached != null) return cached;

  final probe = await _probeAutomotiveDevice();
  if (probe == null) return false;
  return _automotiveCache = probe;
}

/// `null` means the probe could not reach a verdict.
Future<bool?> _probeAutomotiveDevice() async {
  if (kIsWeb || !Platform.isAndroid) return false;

  try {
    const platform = MethodChannel('com.optic.iptv/device');
    final isAutomotive = await platform.invokeMethod<bool>('isAutomotive');
    if (isAutomotive == true) return true;
    // An explicit `false` from the native side is authoritative.
    if (isAutomotive == false) return false;
  } catch (_) {}

  try {
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final devStrings = '${androidInfo.model} ${androidInfo.device} ${androidInfo.product} '
            '${androidInfo.brand} ${androidInfo.hardware} ${androidInfo.manufacturer} '
            '${androidInfo.display} ${androidInfo.board} ${androidInfo.fingerprint}'
        .toLowerCase();
    return looksLikeAutomotiveDevice(
      devStrings: devStrings,
      systemFeatures: androidInfo.systemFeatures,
    );
  } catch (_) {
    return null;
  }
}

/// True when the screen is a fixed-orientation touch panel such as a car head
/// unit, where forcing portrait would letterbox or rotate the whole UI away.
///
/// Currently the same set as [isAutomotiveDevice]; kept as a named concept
/// because orientation is the reason the UI cares about it.
Future<bool> isFixedOrientationDevice() => isAutomotiveDevice();

/// Applies the right orientation for the current device.
///
/// Phones get the historical behaviour (portrait in menus, landscape in the
/// player). A fixed landscape panel such as a BYD DiLink head unit is left
/// untouched, because `setPreferredOrientations` there only causes a rotation
/// animation and a stretched/letterboxed frame.
Future<void> applyPreferredOrientations({
  required bool landscape,
  required bool isTvLayout,
  bool? fixedPanel,
}) async {
  final locked = fixedPanel ?? await isFixedOrientationDevice();
  if (locked || isTvLayout) return;

  if (landscape) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  } else {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }
}

