# Installing BRUSK 4K on a BYD DiLink 5.0 head unit

This note covers what was changed in the app so a DiLink 5.0 (and similar
Android Automotive / Chinese IVI) head unit runs the normal touch interface,
and how to install and verify it.

## Why a head unit used to break

DiLink and comparable IVI units are *wide, touch-first landscape panels with no
telephony and no battery*. The app's original TV-box heuristics looked for
exactly that combination, so a car was classified as a TV box and got the
D-pad TV shell (`TvMainActivity`) instead of the touch UI. Three further
guards then compounded the problem:

| Guard | What it did on a car |
|---|---|
| `setPreferredOrientations(portraitUp)` | Rotated/letterboxed a fixed-landscape screen, and the player never came back |
| `isVpnOrProxyActive()` interface scan | The built-in modem exposes `ppp0`/`ccmni0`, which the scan treated as a packet sniffer and **refused to open any stream** |
| Emulator check (`isPhysicalDevice`) | IVI ROMs often report a `generic`/`unknown` fingerprint, which was reported as "Emulator/Virtual Device Detected" and blocked the whole app behind the security warning |

## What changed

**1. One shared device classification — `DeviceEnvironment.kt`**

A new native helper answers "is this a car head unit?" from
`FEATURE_AUTOMOTIVE`, `UI_MODE_TYPE_CAR`, the build strings, and
`ro.build.characteristics` / `ro.byd.model`. It is cached, and it is used by
`MainActivity`, by the player engine, and (mirrored in Dart) by
`platform_service.dart`. The check runs **before** every TV heuristic.

**2. Orientation is left alone on a fixed panel**

`applyPreferredOrientations()` replaces the raw `setPreferredOrientations`
calls in `player_screen.dart`, `movie_player_page.dart` and
`fullscreen_player_page.dart`. Phones keep the old behaviour; a fixed landscape
panel is never asked to rotate.

**3. The VPN/proxy guard no longer trusts interface names on a car**

`DeviceEnvironment.isVpnOrProxyActive()` still catches real interception —
`TRANSPORT_VPN`, a loopback HTTP proxy (what HttpCanary/PCAPdroid install), and
the JVM proxy properties — but it drops the `ppp`/`tun` interface-name scan and
the `NET_CAPABILITY_NOT_VPN` fallback on automotive devices. A *remote* proxy is
likewise only a violation on phones, because IVI ROMs and carriers configure one
on the built-in modem for their own data routing.

**4. Emulator detection is skipped on a car**

Chinese IVI ROMs ship `generic`/`unknown` fingerprints. Those units are no
longer accused of being an emulator.

**5. A manual override that actually wins**

`Settings → Device mode` offers **Touch (car / phone / tablet)** and
**TV (remote control)**. The choice is stored with `device_mode_explicit=true`,
which is the only flag that can override the hardware check.

This matters for units that already ran an older build: those builds wrote
`device_mode=tv` for every misread car, and that stale value used to be honoured
before any hardware check. Now a non-explicit `tv` is re-verified, and it
self-heals to `phone` on an automotive device — so upgrading fixes the stuck
units instead of preserving the bug.

## Installing

1. Build the APK on a computer (`build_release.bat`, or `flutter build apk --release`).
   This workspace is a Flutter project; the on-device APK builder cannot compile
   it because no Flutter SDK exists for phones.
2. Copy the APK to the head unit (USB stick, or `adb install -r BRUSK-4K.apk`).
3. On the unit, allow installs from unknown sources, then open the APK.
4. First launch shows the onboarding language screen, then the dashboard.

The APK targets `minSdkVersion 24` and ships `arm64-v8a` **and**
`armeabi-v7a`, so it installs on 64-bit and 32-bit DiLink units.

## Verifying on the unit

- The app must open the **touch dashboard**, not a D-pad TV interface.
- Enter a channel: it must start playing. If it stops with the security warning
  naming "Active VPN/Proxy Detected", check that no VPN is configured in
  Android settings; on a car the only remaining legitimate signals are
  `TRANSPORT_VPN` and a loopback proxy.
- If the unit is still treated as a TV box, open `Settings → Device mode` and
  pick **Touch**. If it is wrongly treated as touch when you want the TV shell,
  pick **TV**.

## Known limits

- **Runtime-fetched fonts.** The onboarding screen asks `google_fonts` for
  Plus Jakarta Sans, Orbitron and Noto Kufi Arabic, which download over the
  network on first use. On a head unit with no connectivity the onboarding may
  fall back to a system font. Bundling those fonts as assets would remove the
  dependency; that is not done here.
- **32-bit units** get the app, but `libffmpegJNI.so` is only needed for audio
  formats the hardware decoder lacks.

## What was verified here, and what was not

Verified on this device:

- `DeviceEnvironment.kt` compiles cleanly with `kotlinc` against Android API 34.
- All edited Dart files parse cleanly under the Dart 3.14 SDK.
- The previously built APK (`BRUSK 4K` 2.0.1, versionCode 17) declares
  `minSdkVersion 24`, ships `arm64-v8a` + `armeabi-v7a`, and does not require
  touchscreen, leanback or television features.

Not verified:

- **No APK was rebuilt after these changes.** This is a Flutter project and the
  Flutter SDK has no phone build; the on-device builder refuses it. Compile and
  test on a computer before installing.
- `MainActivity.kt` and `NativeExoPlayer.kt` could not be compiled in isolation
  because the Flutter embedding jar is not present on this device. Their changes
  are small and were reviewed by hand.
- Nothing was run on an actual DiLink 5.0 unit.
