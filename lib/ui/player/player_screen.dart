import 'dart:async';
import 'dart:math' as math;


import 'package:flutter/material.dart';
import 'package:glassmorphism/glassmorphism.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../widgets/native_player_view.dart';
import 'package:simple_pip_mode/simple_pip.dart';
import 'dart:ui' show ImageFilter;
import 'package:animations/animations.dart';

import 'package:wakelock_plus/wakelock_plus.dart';
import 'fullscreen_player_page.dart';
import '../../services/optic_player.dart';
import '../../core/theme.dart';
import '../../widgets/channel_logo_image.dart';
import '../../widgets/player_control_button.dart';
import '../../widgets/kobani_wordmark.dart';
import '../../l10n/app_strings.dart';
import '../../providers/app_locale_provider.dart';
import '../../providers/channel_library_provider.dart';
import '../../providers/ui_settings_provider.dart';
import '../../providers/session_provider.dart';
import '../../services/playlist_service.dart';
import '../../services/platform_service.dart';
import '../../services/settings_service.dart';
import '../../services/analytics_service.dart';

import '../settings/settings_screen.dart';
import '../../widgets/dlna_device_dialog.dart';
import '../../services/dlna_service.dart';

enum _TvPanelType { none, progressbar, playlist }

class PlayerScreen extends ConsumerStatefulWidget {
  final List<Channel> channels;
  final int initialIndex;

  const PlayerScreen({
    super.key,
    required this.channels,
    required this.initialIndex,
  });

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> with WidgetsBindingObserver {
  Color get _accent => AppTheme.accentColor(_settings.gradientPreset);


  // OpticPlayer (ExoPlayer backend)
  OpticPlayer? _player;
  
  late int _index;
  late String _selectedGroup;
  int _activeServerIndex = 0;
  AppSettingsData _settings = const AppSettingsData();

  Timer? _clockTimer;
  bool _muted = false;
  bool _showEngineSplash = true;
  /// Full-screen loading overlay only after sustained stalls (avoids flicker on fast joins).
  bool _showBufferingOverlay = false;
  Timer? _bufferingOverlayTimer;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _controlsVisible = true;
  Timer? _hideTimer;
  bool _isPlaying = true; 
  BoxFit _viewFit = BoxFit.fill;
  final FocusNode _playerFocus = FocusNode();
  final FocusNode _playPauseFocusNode = FocusNode();
  bool _isFullscreen = false;
  bool _streamFailed = false;

  String? _safeOrigin(String? referer) {
    if (referer == null || referer.trim().isEmpty) return null;
    try {
      final uri = Uri.tryParse(referer.trim());
      if (uri != null && (uri.isScheme('http') || uri.isScheme('https'))) {
        return uri.origin;
      }
    } catch (_) {}
    return null;
  }
  bool _fullscreenOverlayVisible = false;
  Timer? _fullscreenOverlayTimer;

  // TV Overhaul State
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _showLeftDrawer = false;
  bool _showRightDrawer = false;
  String? _selectedTvGroup;
  
  // Ghosten Panel Architecture
  final ValueNotifier<_TvPanelType> _activePanel = ValueNotifier(_TvPanelType.none);

  bool _reversePanelTransition = false;
  Timer? _panelTimer;
  
  // Technical Media Info
  String _bitrate = "0 kbps";
  String _fps = "-";
  String _codec = "-";
  String _resolution = "-";
  Timer? _mediaInfoTimer;
  StreamSubscription? _techInfoSubscription;
  int _retryCount = 0;

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  
  // Movie / Subtitle System removed (Logic moved to MoviePlayerPage)

  Channel get _current => widget.channels[_index];

  /// Hide corner logo for live-style streams; keep for movies / VOD-style groups.
  bool get _hideChannelLogoOverlay {
    final g = _current.group.toLowerCase();
    final u = _current.url.toLowerCase();
    if (g.contains('live')) return true;
    if (u.contains('.m3u8')) return true;
    return false;
  }

  List<String> get _groupNames {
    final set = <String>{};
    for (final c in widget.channels) {
      final isMovie = c.type == 'movie' || 
                      c.group.toLowerCase().contains('movie') || 
                      c.group.toLowerCase().contains('cinema');
      if (!isMovie) {
        set.add(c.group);
      }
    }
    final list = set.toList();
    final managedGroups = ref.read(groupsProvider).value ?? [];
    list.sort((a, b) {
      final ga = managedGroups.firstWhere((g) => g.name == a, orElse: () => ChannelGroup(key: '', name: a, order: 999999));
      final gb = managedGroups.firstWhere((g) => g.name == b, orElse: () => ChannelGroup(key: '', name: b, order: 999999));
      if (ga.order != gb.order) return ga.order.compareTo(gb.order);
      return set.toList().indexOf(a).compareTo(set.toList().indexOf(b));
    });
    return list;
  }

  List<Channel> get _channelsInSelectedGroup {
    return widget.channels.where((c) {
      final isMovie = c.type == 'movie' || 
                      c.group.toLowerCase().contains('movie') || 
                      c.group.toLowerCase().contains('cinema');
      return !isMovie && c.group == _selectedGroup;
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _index = widget.initialIndex.clamp(0, widget.channels.length - 1);
    _selectedGroup = widget.channels[_index].group;

    // Enable wakelock to prevent screen sleep
    WakelockPlus.enable();

    _initFlow();
    
    // Track initial channel start
    Future.microtask(() {
      ref.read(analyticsServiceProvider).trackChannelStart(_current.url, _current.name);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(recentChannelsProvider.notifier).record(_current);
      _activePanel.addListener(_onPanelChanged);
      _configureNativePlayer();
      _startTechInfoTicker();
    });
  }

  void _onPanelChanged() {
    _panelTimer?.cancel();
    if (_activePanel.value != _TvPanelType.none) {
      // Duration comes from the "Channel info card duration" preference.
      _panelTimer = Timer(Duration(seconds: _settings.infoCardSeconds), () {
        if (mounted && _activePanel.value != _TvPanelType.none) {
          setState(() {
            _reversePanelTransition = true;
            _activePanel.value = _TvPanelType.none;
          });
        }
      });
    }
  }

  void _startTechInfoTicker() {
    // _mediaInfoTimer = Timer.periodic(const Duration(seconds: 5), (t) => _extractMediaInfo());
  }

  Future<void> _extractMediaInfo() async {
    final p = _player;
    if (p == null || !mounted) return;
    
    // Native ExoPlayer — media info is not exposed via MethodChannel yet.
    // Show static values for now; future: add native event for video format info.
    if (_bitrate != "— kbps" || _fps != "— FPS" || _resolution != "Native" || _codec != "ExoPlayer") {
      setState(() {
        _bitrate = "— kbps";
        _fps = "— FPS";
        _resolution = "Native";
        _codec = "ExoPlayer";
      });
    }
  }

  Future<void> _initFlow() async {
    // Load settings and start player init in parallel to reduce startup time
    final s = await AppSettingsData.load();
    if (!mounted) return;
    setState(() => _settings = s);
    _ensureClockTimer();
    _startIdleGuard();
    await _initPlayer();
  }

  void _configureNativePlayer() {
    // ExoPlayer is configured automatically by video_player plugin — no-op.
    // Hardware decoding, adaptive HLS, and low-latency live TV are built in.
  }

  void _onPlayerBuffering(bool buffering) {
    _bufferingOverlayTimer?.cancel();
    if (!buffering) {
      if (_showBufferingOverlay && mounted) {
        setState(() => _showBufferingOverlay = false);
      }
      return;
    }
    _bufferingOverlayTimer = Timer(const Duration(milliseconds: 800), () {
      if (!mounted) return;
      setState(() => _showBufferingOverlay = true);
    });
  }

  Future<void> _initPlayer() async {
    for (final s in _subscriptions) s.cancel();
    _subscriptions.clear();

    final old = _player;
    _player = null;
    await old?.dispose();

    final p = OpticPlayer();
    _player = p;
    // "Data saver" caps the stream at SD. It used to be saved and then ignored
    // by the player, so enabling it on a slow connection changed nothing.
    await p.setMaxResolution(_settings.dataSaverMode ? 480 : 1080);
    // Preferred audio track, from the "Default audio language" preference.
    await p.setAudioLanguage(_settings.audioLanguage);

    _subscriptions.add(p.stream.volume.listen((v) {
      if (mounted && v > 0 && _muted) setState(() => _muted = false);
      if (mounted && v == 0 && !_muted) setState(() => _muted = true);
    }));
    _subscriptions.add(p.stream.buffering.listen(_onPlayerBuffering));
    _subscriptions.add(p.stream.position.listen((pos) {
      if (mounted) setState(() => _position = pos);
    }));
    _subscriptions.add(p.stream.duration.listen((d) {
      if (mounted) setState(() => _duration = d);
    }));
    _subscriptions.add(p.stream.playing.listen((pl) {
      if (mounted) setState(() => _isPlaying = pl);
    }));
    _subscriptions.add(p.stream.error.listen((err) {
      if (err != null) _handlePlayerError(err);
    }));

    // VPN/Proxy detection from native ExoPlayer — fires when VPN detected mid-stream
    p.vpnDetected.addListener(() {
      if (p.vpnDetected.value && mounted) {
        // Force a security re-check to show the global lockout overlay
        ref.refresh(securityCheckProvider);
      }
    });

    _viewFit = _settings.videoFit;

    String currentUrl = _current.url;
    String? currentUrl2 = _current.url2;
    String? currentUrl3 = _current.url3;
    
    String? activeUserAgent = _current.userAgent;
    String? activeReferer = _current.referer;
    String? activeDrmScheme = _current.drmScheme;
    String? activeDrmLicense = _current.drmLicense;
    String? activeUrl2DrmScheme = _current.url2DrmScheme;
    String? activeUrl2DrmLicense = _current.url2DrmLicense;
    String? activeUrl2Referer = _current.url2Referer;
    String? activeUrl2UserAgent = _current.url2UserAgent;
    String? activeUrl3DrmScheme = _current.url3DrmScheme;
    String? activeUrl3DrmLicense = _current.url3DrmLicense;
    String? activeUrl3Referer = _current.url3Referer;
    String? activeUrl3UserAgent = _current.url3UserAgent;
    // Resolve URL based on current channel data

    List<String> validUrls = [currentUrl];
    if (currentUrl2 != null && currentUrl2.trim().isNotEmpty) validUrls.add(currentUrl2);
    if (currentUrl3 != null && currentUrl3.trim().isNotEmpty) validUrls.add(currentUrl3);

    if (_activeServerIndex >= validUrls.length) {
      _activeServerIndex = 0;
    }

    if (_activeServerIndex == 1) {
      activeUserAgent = activeUrl2UserAgent ?? activeUserAgent;
      activeReferer = activeUrl2Referer;
      activeDrmScheme = activeUrl2DrmScheme;
      activeDrmLicense = activeUrl2DrmLicense;
    } else if (_activeServerIndex == 2) {
      activeUserAgent = activeUrl3UserAgent ?? activeUserAgent;
      activeReferer = activeUrl3Referer;
      activeDrmScheme = activeUrl3DrmScheme;
      activeDrmLicense = activeUrl3DrmLicense;
    }

    await p.open(
      validUrls[_activeServerIndex],
      headers: {
        'User-Agent': activeUserAgent ?? 'SmartIPTV',
        'X-Optic-Security-Token': 'k4k-secure-stream-99X',
        if (activeReferer != null && activeReferer.isNotEmpty) ...{
          'Referer': activeReferer,
          if (_safeOrigin(activeReferer) != null)
            'Origin': _safeOrigin(activeReferer)!,
        },
      },
      drmScheme: activeDrmScheme,
      drmLicense: activeDrmLicense,
    );
    await p.play();

    if (mounted) setState(() => _showEngineSplash = false);
  }

  void _ensureClockTimer() {
    _clockTimer?.cancel();
    if (_settings.showOnScreenClock) {
      // _clockTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      //   if (mounted) setState(() {});
      // });
    }
  }

  @override
  void deactivate() {
    // Stop playback when navigating away
    _player?.stop();
    super.deactivate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WakelockPlus.disable();
    _clockTimer?.cancel();
    _idleTimer?.cancel();
    _bufferingOverlayTimer?.cancel();
    _fullscreenOverlayTimer?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _activePanel.dispose();
    _panelTimer?.cancel();
    _techInfoSubscription?.cancel();
    _mediaInfoTimer?.cancel();
    _hideTimer?.cancel();
    _playPauseFocusNode.dispose();
    _playerFocus.dispose();
    _player?.stop();
    _player?.dispose();
    
    // Track channel stop on exit
    ref.read(analyticsServiceProvider).trackChannelStop(_current.url, _current.name);
    
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Refresh global security provider
      ref.refresh(securityCheckProvider);
      
      // Stop and pop player if VPN/Proxy was enabled while in background
      SecurityService.isVpnOrProxyActive().then((isVpn) {
        if (isVpn && mounted) {
          _player?.stop();
          _player?.dispose();
          Navigator.of(context).pop();
        }
      });
    }
  }

  Future<void> _toggleMute() async {
    if (_muted) {
      await _player?.setVolume(100);
      setState(() => _muted = false);
    } else {
      await _player?.setVolume(0);
      setState(() => _muted = true);
    }
  }

  void _selectChannelByIndex(int fullListIndex) {
    if (fullListIndex < 0 || fullListIndex >= widget.channels.length) return;
    final oldName = _current.name;
    final oldUrl = _current.url;
    setState(() {
      _index = fullListIndex;
      _selectedGroup = widget.channels[_index].group;
      _activeServerIndex = 0;
      _retryCount = 0;
    });
    final newName = _current.name;
    final newUrl = _current.url;

    if (oldName != newName || oldUrl != newUrl) {
      final analytics = ref.read(analyticsServiceProvider);
      analytics.trackChannelStop(oldUrl, oldName);
      analytics.trackChannelStart(newUrl, newName);
    }

    ref.read(recentChannelsProvider.notifier).record(_current);
    if (oldUrl != newUrl) {
      unawaited(_reopenCurrentStream());
    }
  }

  void _handlePlayerError(dynamic err) {
    if (!mounted) return;

    List<String> validUrls = [_current.url];
    if (_current.url2 != null && _current.url2!.trim().isNotEmpty) validUrls.add(_current.url2!);
    if (_current.url3 != null && _current.url3!.trim().isNotEmpty) validUrls.add(_current.url3!);

    if (_activeServerIndex + 1 < validUrls.length) {
      _activeServerIndex++;
      _retryCount = 0;
      debugPrint('Stream error: $err. Failing over to Server ${_activeServerIndex + 1}');
      _snack('Switching to Server ${_activeServerIndex + 1}...');
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) _reopenCurrentStream();
      });
      return;
    }

    if (_retryCount < 2) {
      _retryCount++;
      debugPrint('Stream error, retrying ($_retryCount / 2): $err');
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) _reopenCurrentStream();
      });
    } else {
      _snack('All servers failed. Stream connection timed out.', error: true);
      setState(() {
        _streamFailed = true;
      });
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? Colors.redAccent : Colors.black87,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _reopenCurrentStream() async {
    setState(() {
      _streamFailed = false;
    });
    final p = _player;
    if (p == null) return;

    List<String> validUrls = [_current.url];
    if (_current.url2 != null && _current.url2!.trim().isNotEmpty) validUrls.add(_current.url2!);
    if (_current.url3 != null && _current.url3!.trim().isNotEmpty) validUrls.add(_current.url3!);

    if (_activeServerIndex >= validUrls.length) _activeServerIndex = 0;

    await p.open(
      validUrls[_activeServerIndex],
      headers: {
        'User-Agent': _current.userAgent ?? 'SmartIPTV',
        'X-Optic-Security-Token': 'k4k-secure-stream-99X',
        if (_current.referer != null && _current.referer!.isNotEmpty) ...{
          'Referer': _current.referer!,
          if (_safeOrigin(_current.referer) != null)
            'Origin': _safeOrigin(_current.referer)!,
        },
      },
      drmScheme: _current.drmScheme,
      drmLicense: _current.drmLicense,
    );
    await p.play();
  }

  // Subtitle search and VOD logic removed (Moved to MoviePlayerPage)

  Future<void> _toggleFullscreen() async {
    if (_isFullscreen) return;
    if (_player == null) return;

    final result = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) {
          final groupChannels = _channelsInSelectedGroup.isEmpty ? [_current] : _channelsInSelectedGroup;
          final groupIndex = groupChannels.indexOf(_current).clamp(0, groupChannels.length - 1);
          return FullscreenPlayerPage(
            player: _player!,
            channels: groupChannels,
            initialIndex: groupIndex,
            activeServerIndex: _activeServerIndex,
            uiLocale: ref.read(appLocaleProvider),
            strings: AppStrings(ref.read(appLocaleProvider)),
          onServerChanged: (newServerIndex) {
            if (mounted) {
              setState(() {
                _activeServerIndex = newServerIndex;
                _retryCount = 0;
              });
            }
          },
          onChannelChanged: (oldCh, newCh) {
            if (mounted) {
              setState(() {
                final idx = widget.channels.indexOf(newCh);
                if (idx >= 0) {
                  _index = idx;
                  _selectedGroup = newCh.group;
                }
              });
            }
          },
        );
        },
      ),
    );

    if (result is int && mounted) {
      setState(() {
        _index = result;
        _selectedGroup = widget.channels[_index].group;
      });
    }

    final isTv = MediaQuery.of(context).size.shortestSide >= 600;
    // Car head units (BYD DiLink and friends) are fixed-landscape panels: never
    // force them back to portrait, it only rotates and letterboxes the screen.
    await applyPreferredOrientations(landscape: false, isTvLayout: isTv);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    
    // After the orientation settles, reopen the stream explicitly.
    // A plain play() is not enough — the Android lifecycle change on rotation
    // causes the native player to stop, so we must fully reopen the current stream.
    if (mounted) {
      // Give the orientation animation time to complete before reopening.
      await Future.delayed(const Duration(milliseconds: 400));
      if (mounted) {
        _reopenCurrentStream();
      }
    }
  }

  Future<void> _playPause() async {
    _noteUserActivity();
    await _player?.playOrPause();
  }

  // ── "Still watching?" idle guard ────────────────────────────────────────
  /// How long playback may run with no button pressed before we ask.
  static const Duration _idlePromptAfter = Duration(hours: 4);

  /// How long the dialog waits before it stops playback on its own.
  static const Duration _idlePromptGrace = Duration(minutes: 1);

  Timer? _idleTimer;
  bool _idlePromptOpen = false;

  /// When the viewer last touched a control. The periodic [_idleTimer] tick
  /// compares against this, so any interaction anywhere resets the countdown
  /// without every call site having to cancel and re-arm a timer.
  DateTime _lastUserActivity = DateTime.now();

  /// Starts the idle guard, replacing any ticker already running. Called when
  /// the player opens and whenever the preference changes, so switching
  /// "Still watching?" on takes effect without restarting playback.
  void _startIdleGuard() {
    _lastUserActivity = DateTime.now();
    _idleTimer?.cancel();
    if (!_settings.stillWatching) return;

    _idleTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted || _idlePromptOpen) return;
      if (!_settings.stillWatching) return;
      if (_player == null) return;
      if (DateTime.now().difference(_lastUserActivity) < _idlePromptAfter) return;
      _maybeShowStillWatching();
    });
  }

  /// Marks a viewer interaction, pushing the prompt back.
  void _noteUserActivity() {
    _lastUserActivity = DateTime.now();
  }

  void _maybeShowStillWatching() {
    if (!mounted || _idlePromptOpen) return;
    _idlePromptOpen = true;

    final s = AppStrings(ref.read(appLocaleProvider));
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        // Auto-stop after the grace period unless the viewer answers.
        final autoStop = Timer(_idlePromptGrace, () {
          if (dialogContext.mounted) Navigator.of(dialogContext).pop();
          _stopFromIdlePrompt();
        });

        return AlertDialog(
          backgroundColor: const Color(0xFF141A22),
          title: Text(s.stillWatchingTitle, style: const TextStyle(color: Colors.white)),
          content: Text(s.stillWatchingBody, style: const TextStyle(color: Colors.white70)),
          actions: [
            TextButton(
              onPressed: () {
                autoStop.cancel();
                Navigator.of(dialogContext).pop();
                _stopFromIdlePrompt();
              },
              child: Text(s.stillWatchingNo, style: const TextStyle(color: Colors.white70)),
            ),
            FilledButton(
              onPressed: () {
                autoStop.cancel();
                Navigator.of(dialogContext).pop();
                _idlePromptOpen = false;
                _noteUserActivity();
              },
              style: FilledButton.styleFrom(backgroundColor: _accent),
              child: Text(s.stillWatchingYes, style: const TextStyle(color: Colors.black)),
            ),
          ],
        );
      },
    );
  }

  void _stopFromIdlePrompt() {
    _idlePromptOpen = false;
    _idleTimer?.cancel();
    _player?.stop();
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _seekTo(Duration absolute) async {
    await _player?.seek(absolute);
  }

  Future<void> _seekRelative(Duration offset) async {
    final target = _position + offset;
    final clamped = target < Duration.zero ? Duration.zero : (target > _duration ? _duration : target);
    await _seekTo(clamped);
  }

  Future<void> _enterPiP() async {
    SimplePip().enterPipMode();
  }


  @override
  Widget build(BuildContext context) {
    final uiLocale = ref.watch(appLocaleProvider);
    final s = AppStrings(uiLocale);
    final bottomPad = MediaQuery.of(context).padding.bottom;

    if (_player == null) {
      return const Scaffold(backgroundColor: Colors.black, body: Center(child: CircularProgressIndicator()));
    }

    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Colors.black,
      endDrawer: const Drawer(
        child: SettingsScreen(),
      ),
      body: SafeArea(
        left: true, right: true, bottom: !isLandscape, top: true,
        // Any touch anywhere on the player counts as "still watching".
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _noteUserActivity(),
          child: isLandscape
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 5,
                    child: Column(
                      children: [
                        _buildMobileHeader(s, uiLocale),
                        Expanded(child: _buildVideoView()),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: Row(
                      children: [
                        // Channel list sits next to the video; the category
                        // rail is the far-right column.
                        _buildMobileChannelPane(s, uiLocale, bottomPad),
                        Container(width: 1, color: Colors.white.withValues(alpha: 0.05)),
                        _buildMobileCategoryPane(s, uiLocale),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                children: [
                  // 1. Top Header (Logo, Name, Settings)
                  _buildMobileHeader(s, uiLocale),
                  
                  // 2. Video Area (Below Header)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.5),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: _buildVideoView(),
                    ),
                  ),
                  
                  // 3. Channel Lists (Bottom)
                  Expanded(
                    child: Row(
                      children: [
                        _buildMobileCategoryPane(s, uiLocale),
                        Container(width: 1, color: Colors.white.withValues(alpha: 0.05)),
                        _buildMobileChannelPane(s, uiLocale, bottomPad),
                      ],
                    ),
                  ),
                ],
              ),
        ),
      ),
    );
  }

  // Subtitle search and VOD logic removed (Moved to MoviePlayerPage)

  Widget _buildVideoView() {
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onTap: _playPause,
            child: _player != null
                ? NativePlayerView(player: _player!)
                : const Center(child: CircularProgressIndicator(color: Colors.white24)),
          ),
          

          if (_streamFailed)
            Container(
              color: Colors.black87,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.wifi_off_rounded, color: Colors.white54, size: 64),
                    const SizedBox(height: 16),
                    const Text('Stream Connection Lost', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    const Text('Please check your internet or try another server.', style: TextStyle(color: Colors.white54, fontSize: 14)),
                    const SizedBox(height: 24),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFD4AF37),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Retry Connection', style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: () {
                        _retryCount = 0;
                        _reopenCurrentStream();
                      },
                    ),
                  ],
                ),
              ),
            ),
          // Server Selector (Top Horizontal List)
          if (!_isFullscreen)
            Positioned(
              top: 16,
              left: 80,
              right: 16,
              child: Builder(builder: (context) {
                final sLoc = AppStrings(ref.watch(appLocaleProvider));
                List<Map<String, dynamic>> servers = [
                  {'index': 0, 'name': sLoc.serverName(1).toUpperCase()},
                ];

                if (_current.url2 != null && _current.url2!.trim().isNotEmpty) {
                  final n = (_current.url2Name != null && _current.url2Name!.trim().isNotEmpty) ? _current.url2Name! : sLoc.serverName(2);
                  servers.add({'index': 1, 'name': n.toUpperCase()});
                }

                if (_current.url3 != null && _current.url3!.trim().isNotEmpty) {
                  final n = (_current.url3Name != null && _current.url3Name!.trim().isNotEmpty) ? _current.url3Name! : sLoc.serverName(3);
                  servers.add({'index': 2, 'name': n.toUpperCase()});
                }

                if (servers.length <= 1) return const SizedBox.shrink();

                return SizedBox(
                  height: 36,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: servers.length,
                    itemBuilder: (context, i) {
                      final s = servers[i];
                      final isSelected = _activeServerIndex == s['index'];
                      return Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: InkWell(
                          onTap: () {
                            if (_activeServerIndex != s['index']) {
                              setState(() {
                                _activeServerIndex = s['index'];
                                _retryCount = 0;
                              });
                              _reopenCurrentStream();
                            }
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOut,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? _accent.withValues(alpha: 0.18)
                                  : Colors.black.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? _accent.withValues(alpha: 0.75)
                                    : Colors.white.withValues(alpha: 0.12),
                                width: isSelected ? 1.2 : 1,
                              ),
                              boxShadow: isSelected
                                  ? [
                                      BoxShadow(
                                        color: _accent.withValues(alpha: 0.30),
                                        blurRadius: 14,
                                        spreadRadius: -4,
                                      ),
                                    ]
                                  : const [],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isSelected) ...[
                                  Container(
                                    width: 5,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      color: _accent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Text(
                                  s['name'],
                                  style: TextStyle(
                                    color: isSelected
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.72),
                                    fontSize: 11.5,
                                    fontWeight: isSelected
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              }),
            ),
          // Quality and Fullscreen (Bottom Right)
          if (!_isFullscreen)
            Positioned(
              bottom: 8,
              right: 8,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Material(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(11),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _toggleFullscreen,
                      borderRadius: BorderRadius.circular(11),
                      child: Container(
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.10),
                          ),
                        ),
                        child: const Icon(
                          Icons.fullscreen_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }



  Widget _buildMobileScaffold(Locale uiLocale, AppStrings s, double bottomPad) {
    return Container(
      color: Colors.black,
      child: Column(
        children: [
          _buildMobileHeader(s, uiLocale),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.5),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: _buildVideoView(),
            ),
          ),
          Expanded(
            child: Row(
              children: [
                _buildMobileChannelPane(s, uiLocale, bottomPad),
                Container(width: 1, color: _accent.withValues(alpha: 0.1)),
                _buildMobileCategoryPane(s, uiLocale),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Player header above the video: brand mark on the left, the live channel
  /// name in the middle, cast + settings on the right. One slim band (tinted
  /// surface, hairline edge, accent glow bleeding in from the left) so it
  /// reads as part of the video rather than a separate toolbar.
  Widget _buildMobileHeader(AppStrings s, Locale uiLocale) {
    final g = _current.group.toLowerCase();
    final isLive = _current.type != 'movie' &&
        !g.contains('movie') &&
        !g.contains('cinema');

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0A0E14).withValues(alpha: 0.92),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Subtle accent glow bleeding in from the left edge.
          Positioned(
            left: -30,
            top: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Container(
                width: 110,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      _accent.withValues(alpha: 0.16),
                      _accent.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(
              children: [
                // ── Brand ─────────────────────────────────────────────────
                const KobaniWordmark(height: 20),
                const SizedBox(width: 12),
                Container(
                  width: 1,
                  height: 20,
                  color: Colors.white.withValues(alpha: 0.10),
                ),
                const SizedBox(width: 12),
                // ── Channel name + group ──────────────────────────────────
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          if (isLive) ...[
                            _livePill(),
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Text(
                              _current.name.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.withRabarIfKurdish(
                                uiLocale,
                                const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.4,
                                  height: 1.15,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _current.group.trim().isEmpty
                            ? s.channelListTitle
                            : _current.group.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.withRabarIfKurdish(
                          uiLocale,
                          TextStyle(
                            color: Colors.white.withValues(alpha: 0.42),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.4,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // ── Actions ───────────────────────────────────────────────
                _headerAction(
                  icon: Icons.cast_connected_rounded,
                  tooltip: 'Cast',
                  onTap: () async {
                    final connected = await showDialog<bool>(
                      context: context,
                      builder: (_) => const DlnaDeviceDialog(),
                    );
                    if (connected == true && _player != null) {
                      // DLNA casting takes over, pause the local player.
                      _player!.pause();
                      ref
                          .read(dlnaServiceProvider)
                          .castUrl(_current.url, title: _current.name);
                    }
                  },
                ),
                const SizedBox(width: 6),
                _headerAction(
                  icon: Icons.settings_outlined,
                  tooltip: s.settingsTooltip,
                  onTap: () async {
                    await Navigator.push<void>(
                      context,
                      MaterialPageRoute(builder: (_) => const SettingsScreen()),
                    );
                    if (mounted) {
                      final newSettings = await AppSettingsData.load();
                      setState(() => _settings = newSettings);
                      // Re-arm the idle guard: the toggle may just have been
                      // switched on.
                      _startIdleGuard();
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Small LIVE badge in the header: accent dot inside a tinted capsule.
  Widget _livePill() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: _accent.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: _accent.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: _accent,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(color: _accent.withValues(alpha: 0.8), blurRadius: 5),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Text(
              'LIVE',
              style: TextStyle(
                color: _accent,
                fontSize: 8,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.8,
                height: 1.1,
              ),
            ),
          ],
        ),
      );

  /// One header action button: glass circle with a hairline edge and a soft
  /// accent glow when pressed.
  Widget _headerAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(11),
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
          ),
          child: Icon(
            icon,
            color: Colors.white.withValues(alpha: 0.78),
            size: 19,
          ),
        ),
      ),
    );
  }

  // Subtitle modal removed (Logic moved to MoviePlayerPage)

  Widget _buildMobileVideoOverlay() {
    final p = _player;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black45, Colors.transparent, Colors.black45],
        ),
      ),
      child: Stack(
        children: [
          if (p != null)
            Center(
              child: ValueListenableBuilder<bool>(
                valueListenable: p.buffering,
                builder: (_, buf, __) => buf
                    ? CircularProgressIndicator(color: _accent, strokeWidth: 3)
                    : const SizedBox(),
              ),
            ),
          Positioned(
            right: 8,
            bottom: 8,
            child: Material(
              color: Colors.black38,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _toggleFullscreen,
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.fullscreen_rounded, color: Colors.white, size: 22),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Vertical category rail on the far right: a slim column with a small
  /// header, then one accent-lit card per category (icon, count badge, short
  /// label). Same visual language as the landscape dashboard rail so the two
  /// screens feel like one app.
  Widget _buildMobileCategoryPane(AppStrings s, Locale uiLocale) {
    final groups = _groupNames;
    final counts = <String, int>{};
    for (final c in widget.channels) {
      final isMovie = c.type == 'movie' ||
          c.group.toLowerCase().contains('movie') ||
          c.group.toLowerCase().contains('cinema');
      if (!isMovie) counts[c.group] = (counts[c.group] ?? 0) + 1;
    }

    return Container(
      width: 78,
      decoration: BoxDecoration(
        color: const Color(0xFF080C12),
        border: Border(
          left: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
        ),
      ),
      child: Column(
        children: [
          // ── Rail header ───────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
            child: Column(
              children: [
                Text(
                  s.categoriesTitle.toUpperCase(),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.withRabarIfKurdish(
                    uiLocale,
                    TextStyle(
                      color: Colors.white.withValues(alpha: 0.45),
                      fontSize: 8,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: 20,
                  height: 2,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    gradient: LinearGradient(
                      colors: [
                        _accent.withValues(alpha: 0.0),
                        _accent,
                        _accent.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // ── Category entries ──────────────────────────────────────────
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(5, 2, 5, 12),
              itemCount: groups.length,
              itemBuilder: (context, i) {
                final g = groups[i];
                final selected = g == _selectedGroup;
                final count = counts[g] ?? 0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _categoryRailItem(
                    uiLocale: uiLocale,
                    label: g,
                    count: count,
                    selected: selected,
                    onTap: () => setState(() => _selectedGroup = g),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// One entry of the category rail: icon over a small label, with a count
  /// badge tucked in the corner. The selected entry is accent-lit with a soft
  /// halo so the eye finds it without the rail getting loud.
  Widget _categoryRailItem({
    required Locale uiLocale,
    required String label,
    required int count,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: selected
              ? _accent.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.02),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? _accent.withValues(alpha: 0.55)
                : Colors.white.withValues(alpha: 0.05),
            width: selected ? 1.2 : 1,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: _accent.withValues(alpha: 0.35),
                    blurRadius: 16,
                    spreadRadius: -4,
                  ),
                ]
              : const [],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Icon + count badge
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  selected
                      ? Icons.live_tv_rounded
                      : Icons.folder_outlined,
                  color: selected
                      ? _accent
                      : Colors.white.withValues(alpha: 0.45),
                  size: 19,
                ),
                if (count > 0)
                  Positioned(
                    right: -10,
                    top: -5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? _accent
                            : Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        '$count',
                        style: TextStyle(
                          color: selected ? Colors.black : Colors.white70,
                          fontSize: 7.5,
                          fontWeight: FontWeight.w900,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.withRabarIfKurdish(
                uiLocale,
                TextStyle(
                  color: selected
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.55),
                  fontSize: 9,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  height: 1.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileChannelPane(AppStrings s, Locale uiLocale, double bottomPad) {
    final channels = _channelsInSelectedGroup;
    return Expanded(
      child: Container(
        color: Colors.black,
        child: ListView.separated(
          padding: EdgeInsets.fromLTRB(0, 8, 8, bottomPad + 20),
          itemCount: channels.length,
          separatorBuilder: (_, __) => Divider(color: Colors.white.withValues(alpha: 0.04), height: 1),
          itemBuilder: (context, i) {
            final ch = channels[i];
            final fullIdx = widget.channels.indexOf(ch);
            final active = ch.url == _current.url;
            return InkWell(
              onTap: () => _selectChannelByIndex(fullIdx),
              child: Material(
                key: ValueKey('mobile_${ch.url}_$fullIdx'),
                color: active ? _accent.withValues(alpha: 0.08) : Colors.transparent,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      // Channel number
                      SizedBox(
                        width: 28,
                        child: Text(
                          '${fullIdx + 1}',
                          style: TextStyle(
                            color: active ? _accent : Colors.white24,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                      // Channel logo
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: ChannelLogoImage(
                          logo: ch.logo,
                          channelName: ch.name,
                          width: 32,
                          height: 32,
                        ),
                      ),
                      const SizedBox(width: 8),
                      // TV Icon as requested
                      Icon(
                        Icons.live_tv_rounded,
                        size: 14,
                        color: active ? _accent.withValues(alpha: 0.9) : Colors.white24,
                      ),
                      const SizedBox(width: 8),
                      // Channel name
                      Expanded(
                        child: Text(
                          ch.name,
                          style: AppTheme.withRabarIfKurdish(
                            uiLocale,
                            TextStyle(
                              color: active ? _accent : Colors.white.withValues(alpha: 0.8),
                              fontSize: 13,
                              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      // Active indicator
                      if (active)
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: _accent,
                            shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: _accent.withValues(alpha: 0.5), blurRadius: 6)],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _GhostenPlayerInfoView extends StatelessWidget {
  const _GhostenPlayerInfoView({required this.channel});
  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Live pill: accent dot inside a tinted capsule.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: accent.withValues(alpha: 0.5)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(color: accent.withValues(alpha: 0.8), blurRadius: 5),
                      ],
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'LIVE',
                    style: TextStyle(
                      color: accent,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.9,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Flexible(
              child: Text(
                channel.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.8,
                  height: 1.1,
                  shadows: [
                    Shadow(color: Colors.black, blurRadius: 14),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          channel.group.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: accent.withValues(alpha: 0.85),
            fontSize: 13,
            fontWeight: FontWeight.w800,
            letterSpacing: 2.6,
          ),
        ),
      ],
    );
  }
}

