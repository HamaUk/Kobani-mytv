import 'dart:async';
import '../../services/platform_service.dart';
import 'dart:ui';
import 'dart:math' as math;
import 'package:url_launcher/url_launcher.dart';

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart';
import 'package:animations/animations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dpad/dpad.dart';
import 'package:lottie/lottie.dart';
import 'package:video_player/video_player.dart';
import 'package:shared_preferences/shared_preferences.dart';


import '../../core/theme.dart';
import '../../core/time_and_quality.dart';
import '../../widgets/channel_logo_image.dart';
import '../../widgets/kobani_wordmark.dart';
import '../../l10n/app_strings.dart';
import '../../providers/app_locale_provider.dart';
import '../../providers/channel_library_provider.dart';
import '../../providers/local_sort_provider.dart';
import '../../providers/ui_settings_provider.dart';
import '../../services/palette_service.dart';
import '../../services/channel_classifier.dart';
import '../../services/rtdb.dart';
import '../../services/playlist_service.dart';
import '../../services/settings_service.dart';

import 'package:intl/intl.dart' as intl;
import '../onboarding/onboarding_screen.dart';
import '../player/player_screen.dart';
import '../player/movie_player_page.dart';
import '../settings/settings_screen.dart';
import 'movie_details_screen.dart';
import 'landscape_dashboard.dart';
import '../../services/update_service.dart';
import '../../widgets/update_prompt_dialog.dart';
import '../../services/analytics_service.dart';

import '../../services/tmdb_service.dart';
import '../../widgets/dynamic_background.dart';
import 'package:flutter_staggered_animations/flutter_staggered_animations.dart';
import 'package:google_nav_bar/google_nav_bar.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen>
    with SingleTickerProviderStateMixin {
  final TmdbService _tmdb = TmdbService();

  /// 0 Live TV, 1 Movies, 2 Sport
  int _navIndex = 0;
  bool _searchOpen = false;
  bool _tvHomeActive = true; 
  final TextEditingController _searchController = TextEditingController();
  bool _hasPromptedUpdate = false;
  String? _lastShownUpdateUrl;
  
  Channel? _focusedChannel;
  bool _sidebarFocused = false;
  String? _selectedTvGroup;
  String? _movieCategoryFilter;
  String? _movieYearFilter;

  // Professional TV State
  final GlobalKey<ScaffoldState> _tvScaffoldKey = GlobalKey<ScaffoldState>();
  int _tvTabIndex = 0;
  bool _tvTabReverse = false;

  // Dynamic palette state — updated whenever the focused channel changes
  ImagePalette _dynamicPalette = ImagePalette.fallback;
  // Sidebar shimmer animation
  late AnimationController _sidebarShimmerCtrl;
  late Animation<double> _sidebarShimmerAnim;

  Color get _accent {
    final settings = ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    final staticAccent = AppTheme.accentColor(settings.gradientPreset);
    return Color.lerp(staticAccent, _dynamicPalette.accent, 0.45) ?? staticAccent;
  }

  @override
  void initState() {
    super.initState();
    _sidebarShimmerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _sidebarShimmerAnim = CurvedAnimation(
      parent: _sidebarShimmerCtrl,
      curve: Curves.easeInOut,
    );

    // Track app open once per session
    Future.microtask(() {
      ref.read(analyticsServiceProvider).trackAppOpen();
    });

    // "Reopen the last channel on app start" — read once, after the first
    // frame so a dialog/route can be pushed safely.
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeResumeLastChannel());
  }

  // ── Resume last channel ──────────────────────────────────────────────────

  static const _kLastChannelUrl = 'last_watched_channel_url';

  /// Guards the resume flow so it runs once per process, not every time the
  /// dashboard happens to be rebuilt (a locale change replaces the widget).
  static bool _resumeAttempted = false;

  /// Reopens whatever was playing before the app was closed, when the
  /// `resumeLastChannel` preference is on. Runs at most once per launch.
  Future<void> _maybeResumeLastChannel() async {
    if (_resumeAttempted) return;
    _resumeAttempted = true;

    if (!mounted) return;
    final settings = ref.read(appUiSettingsProvider).asData?.value;
    if (settings == null || !settings.resumeLastChannel) return;

    final prefs = await SharedPreferences.getInstance();
    final url = prefs.getString(_kLastChannelUrl);
    if (url == null || url.isEmpty || !mounted) return;

    // The catalogue may still be loading at the first frame.
    List<Channel> channels;
    try {
      channels = await ref.read(channelsProvider.future);
    } catch (_) {
      return;
    }
    if (!mounted || channels.isEmpty) return;

    final index = channels.indexWhere((c) => c.url == url);
    if (index < 0) return;

    // Give the dashboard a moment to settle before pushing the player.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    _openPlayer(channels, channels[index]);
  }

  /// Records the channel the viewer is on so the next launch can resume it.
  Future<void> _rememberLastChannel(Channel channel) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kLastChannelUrl, channel.url);
    } catch (_) {
      // A failed write only costs the resume feature, never playback.
    }
  }

  // ── Double back to exit ──────────────────────────────────────────────────

  DateTime? _lastBackPress;

  /// Back handling for the dashboard. With `doubleBackToExit` on, the first
  /// press shows a hint and a second press within two seconds closes the app.
  /// With it off, Back does nothing at all — the preference's own description
  /// promises exactly that.
  Future<void> _handleBackPress(bool didPop, Object? result) async {
    if (didPop) return;

    final settings = ref.read(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    if (!settings.doubleBackToExit) return;

    final now = DateTime.now();
    final last = _lastBackPress;
    if (last != null && now.difference(last) <= const Duration(seconds: 2)) {
      _lastBackPress = null;
      await SystemNavigator.pop();
      return;
    }

    _lastBackPress = now;
    if (!mounted) return;
    final s = AppStrings(ref.read(appLocaleProvider));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(s.doubleBackHint),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  void dispose() {
    _searchController.dispose();
    _sidebarShimmerCtrl.dispose();
    super.dispose();
  }

  /// Extract the palette for [imageUrl] and update [_dynamicPalette].
  Future<void> _extractPalette(String? imageUrl) async {
    if (imageUrl == null || imageUrl.isEmpty) return;
    final palette = await PaletteService.instance.generate(imageUrl);
    if (mounted) setState(() => _dynamicPalette = palette);
  }

  Future<void> _openSettings() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (context) => const SettingsScreen()),
    );
    if (mounted) ref.invalidate(appUiSettingsProvider);
  }

  /// The landscape dashboard's own section key for the tab that is open, so
  /// rotating the phone lands on the same part of the library.
  String get _landscapeSection {
    switch (_navIndex) {
      case 1:
        return LandscapeDashboard.moviesSection;
      case 2:
        return LandscapeDashboard.sportSection;
      default:
        return LandscapeDashboard.liveSection;
    }
  }

  /// Movie / sport classification now lives in [ChannelClassifier] so the
  /// dashboard, the TV UI and the home tab cannot drift apart again.
  bool _isMovieChannel(Channel c) => ChannelClassifier.isMovieChannel(c);

  bool _isSportChannel(Channel c) => ChannelClassifier.isSportChannel(c);

  /// Newly published channels, newest first. Bundled catalogue rows have
  /// `addedAt == 0` so they never show up here.
  List<Channel> _newChannels(List<Channel> all) {
    final now = DateTime.now();
    return all.where((c) => ChannelClassifier.isNewChannel(c, now: now)).toList()
      ..sort((a, b) => b.addedAt.compareTo(a.addedAt));
  }

  /// Stable partition: channels published in the last [ChannelClassifier.newWindow]
  /// come first (newest first), everything else keeps its current order.
  ///
  /// This is what puts a freshly added channel at the very top of the home grid
  /// and of the Sport tab instead of leaving it buried among 368 bundled rows.
  List<Channel> _newFirst(List<Channel> channels) {
    final now = DateTime.now();
    final fresh = channels.where((c) => ChannelClassifier.isNewChannel(c, now: now)).toList()
      ..sort((a, b) => b.addedAt.compareTo(a.addedAt));
    if (fresh.isEmpty) return channels;
    final freshUrls = fresh.map((c) => c.url).toSet();
    return [
      ...fresh,
      ...channels.where((c) => !freshUrls.contains(c.url)),
    ];
  }

  List<Channel> _channelsForNav(List<Channel> all, List<Channel> favorites, List<Channel> recent) {
    switch (_navIndex) {
      case 0:
        // Live TV tab — newly published channels lead the grid.
        return _newFirst(
          all.where((c) => !_isMovieChannel(c) && !_isSportChannel(c)).toList(),
        );
      case 1:
        // Movies tab
        var movies = all.where(_isMovieChannel).toList();
        if (_movieCategoryFilter != null) {
          movies = movies.where((c) => c.group == _movieCategoryFilter).toList();
        }
        if (_movieYearFilter != null) {
          // See _buildMovieLibraryContent: bundled rows keep the year in
          // `description`, so match it there as well as in the name.
          movies = movies
              .where((c) =>
                  c.name.contains(_movieYearFilter!) ||
                  (c.description?.contains(_movieYearFilter!) ?? false))
              .toList();
        }
        return movies;
      case 2:
        // Sport tab — new sports channels first.
        return _newFirst(all.where(_isSportChannel).toList());
      default:
        // Fallback
        return all;
    }
  }

  Widget _buildMovieLibraryContent(BuildContext context, AppStrings s, List<Channel> all, AppSettingsData settings) {
    var movies = all.where(_isMovieChannel).toList();
    
    // Apply Filters
    if (_movieCategoryFilter != null) {
      movies = movies.where((m) => m.group == _movieCategoryFilter).toList();
    }
    if (_movieYearFilter != null) {
      // Bundled catalogue rows carry their year in `description` (the meta
      // line), not in the title, so match both.
      movies = movies
          .where((m) =>
              m.name.contains(_movieYearFilter!) ||
              (m.description?.contains(_movieYearFilter!) ?? false))
          .toList();
    }
    if (_searchController.text.isNotEmpty) {
      final query = _searchController.text.toLowerCase();
      movies = movies.where((m) => m.name.toLowerCase().contains(query)).toList();
    }

    final groups = _groupMap(movies);
    final sortedCategories = groups.keys.toList();

    return Column(
      children: [
        _buildMovieCinematicHeader(s, _groupMap(all.where(_isMovieChannel).toList()).keys.toList(), 16.0),
        Expanded(
          child: movies.isEmpty 
            ? _buildEmptyState(s, title: 'No movies found', subtitle: 'Try a different filter or search term')
            : ListView.builder(
                // Clear the floating bottom navigation bar (fade band + bar).
                padding: EdgeInsets.only(bottom: _navContentBottom(context) + 24),
                itemCount: sortedCategories.length,
                itemBuilder: (context, i) {
                  final cat = sortedCategories[i];
                  final catMovies = groups[cat] ?? [];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Text(
                          cat.toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 200,
                        child: settings.reduceMotion 
                          ? ListView.builder(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              itemCount: catMovies.length,
                              itemBuilder: (context, idx) => _buildVerticalMovieCard(catMovies[idx]),
                            )
                          : AnimationLimiter(
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                itemCount: catMovies.length,
                                itemBuilder: (context, idx) {
                                  final m = catMovies[idx];
                                  return AnimationConfiguration.staggeredList(
                                    position: idx,
                                    duration: const Duration(milliseconds: 375),
                                    child: SlideAnimation(
                                      horizontalOffset: 80.0,
                                      child: ScaleAnimation(
                                        scale: 0.9,
                                        child: FadeInAnimation(
                                          child: _buildVerticalMovieCard(m),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  );
                },
              ),
        ),
      ],
    );
  }

  Widget _buildVerticalMovieCard(Channel m) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: GestureDetector(
        onTap: () {
          final channels = ref.read(sortedChannelsProvider).asData?.value ?? [];
          _openPlayer(channels, m);
        },
        onLongPress: () {
          final favs = ref.read(favoritesProvider.notifier);
          final isFav = favs.isFavorite(m);
          favs.toggle(m);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isFav ? '${m.name} removed from favorites' : '${m.name} saved to favorites'),
            duration: const Duration(seconds: 2),
          ));
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                width: 130, // 2:3 Aspect ratio approx (140:210)
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white10),
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 4, offset: const Offset(0, 2))],
                ),
                clipBehavior: Clip.antiAlias,
                child: CachedNetworkImage(
                  imageUrl: m.logo ?? '',
                  fit: BoxFit.cover,
                  errorWidget: (context, url, error) => Container(
                    color: Colors.white.withOpacity(0.05),
                    child: const Center(child: Icon(Icons.movie_outlined, color: Colors.white24)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: 130,
              child: Text(
                m.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showChannelSheet(AppStrings s, List<Channel> allChannels, Channel channel) async {
    final fav = ref.read(favoritesProvider.notifier).isFavorite(channel);
    final isMovie = _isMovieChannel(channel);

    // Enrichment disabled per user request to avoid "random" images.
    const TmdbMovie? movieInfo = null;

    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surfaceElevated,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: movieInfo != null ? 0.6 : 0.35,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          expand: false,
          builder: (context, scrollController) {
            return SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        if (isMovie) ...[
                          const SizedBox(height: 12),
                          TextButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => MovieDetailsScreen(
                                    allChannels: allChannels,
                                    channel: channel,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.info_outline_rounded, size: 18),
                            label: const Text('More Details', style: TextStyle(fontWeight: FontWeight.bold)),
                            style: TextButton.styleFrom(foregroundColor: AppTheme.accentTeal),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (movieInfo != null && movieInfo.posterUrl != null)
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(movieInfo.posterUrl!, height: 180, fit: BoxFit.cover),
                      ),
                    ),
                  const SizedBox(height: 16),
                  Text(
                    channel.name,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  if (movieInfo != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(Icons.star_rounded, color: Theme.of(context).primaryColor, size: 18),
                        const SizedBox(width: 4),
                        Text(
                          movieInfo.rating.toStringAsFixed(1),
                          style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(context).primaryColor),
                        ),
                        if (movieInfo.releaseDate != null) ...[
                          const SizedBox(width: 12),
                          Text(
                            movieInfo.releaseDate!.split('-').first,
                            style: const TextStyle(color: Colors.white54),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      movieInfo.overview,
                      style: const TextStyle(height: 1.5, color: Colors.white70),
                    ),
                  ],
                  const SizedBox(height: 32),
                  ListTile(
                    leading: Icon(fav ? Icons.star_rounded : Icons.star_border_rounded, color: Theme.of(context).primaryColor),
                    title: Text(fav ? s.unfavoriteChannel : s.favoriteChannel),
                    onTap: () {
                      ref.read(favoritesProvider.notifier).toggle(channel);
                      Navigator.pop(ctx);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.play_circle_fill_rounded, color: AppTheme.accentTeal),
                    title: const Text('Play Now'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _openPlayer(allChannels, channel);
                    },
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            );
          },
        );
      },
    );
  }

  List<Channel> _applySearch(List<Channel> base) {
    final q = _searchController.text.trim().toLowerCase();
    if (q.isEmpty) return base;
    return base
        .where(
          (c) => c.name.toLowerCase().contains(q) || c.group.toLowerCase().contains(q),
        )
        .toList();
  }

  Map<String, List<Channel>> _groupMap(List<Channel> channels) {
    final groups = <String, List<Channel>>{};
    for (final channel in channels) {
      groups.putIfAbsent(channel.group, () => []).add(channel);
    }
    return groups;
  }

  void _openPlayer(List<Channel> allFlat, Channel channel) {
    final i = allFlat.indexOf(channel);
    final uiLocale = ref.read(appLocaleProvider);
    final s = AppStrings(uiLocale);

    // Remember the channel for the "reopen last channel" preference.
    _rememberLastChannel(channel);

    if (_isMovieChannel(channel)) {
      // GO TO DESCRIPTION PAGE (Netflix style)
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (context) => MovieDetailsScreen(
            allChannels: allFlat,
            channel: channel,
          ),
        ),
      );
    } else {
      // STANDARD TV PLAYER: Includes Guide & Sidebar
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (context) => PlayerScreen(
            channels: allFlat,
            initialIndex: i >= 0 ? i : 0,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AppUpdateData?>(updatePromptTriggerProvider, (previous, next) {
      if (next != null && next.apkUrl.isNotEmpty && _lastShownUpdateUrl != next.apkUrl) {
        _lastShownUpdateUrl = next.apkUrl;
        _hasPromptedUpdate = true;
        // Check SharedPreferences — if user already tapped update for this URL, skip
        getHandledUpdateUrl().then((handledUrl) {
          if (handledUrl == next.apkUrl) return; // already handled on this device
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              UpdatePromptDialog.show(context, next, AppStrings(ref.read(appLocaleProvider)));
            }
          });
        });
      }
    });

    // Also show on startup if an update is already active
    final currentUpdate = ref.watch(updatePromptTriggerProvider);
    if (currentUpdate != null && currentUpdate.apkUrl.isNotEmpty && _lastShownUpdateUrl != currentUpdate.apkUrl) {
      _lastShownUpdateUrl = currentUpdate.apkUrl;
      getHandledUpdateUrl().then((handledUrl) {
        if (handledUrl == currentUpdate.apkUrl) return; // already handled on this device
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            UpdatePromptDialog.show(context, currentUpdate, AppStrings(ref.read(appLocaleProvider)));
          }
        });
      });
    }

    final s = AppStrings(ref.watch(appLocaleProvider));
    final settings = ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    final channelsAsync = ref.watch(sortedChannelsProvider);

    return channelsAsync.when(
      data: (channels) {
        final favorites = ref.watch(favoritesProvider);
        final recent = ref.watch(recentChannelsProvider);
        
        final filteredForNav = _channelsForNav(channels, favorites, recent);
        final filtered = _applySearch(filteredForNav);
        final groups = _groupMap(filtered);
        final managedGroups = ref.watch(sortedGroupsProvider).asData?.value ?? [];

        final originalKeys = groups.keys.toList();
        final sortedGroupEntries = groups.entries.toList()
          ..sort((a, b) {
            final ga = managedGroups.firstWhere((g) => g.name == a.key, orElse: () => ChannelGroup(key: '', name: a.key, order: 999999));
            final gb = managedGroups.firstWhere((g) => g.name == b.key, orElse: () => ChannelGroup(key: '', name: b.key, order: 999999));
            if (ga.order != gb.order) return ga.order.compareTo(gb.order);
            return originalKeys.indexOf(a.key).compareTo(originalKeys.indexOf(b.key));
          });
        final isTv = ref.watch(deviceTypeProvider).asData?.value == DeviceType.tv;

        if (isTv) {
          return const SizedBox.shrink();
        }

        final heroImage = _focusedChannel?.logo ?? (filtered.isNotEmpty ? filtered.first.logo : null);

        // Landscape gets its own layout: a rail, a category row, a card grid
        // and a preview panel. Portrait keeps the shell below untouched.
        if (!portrait) {
          return PopScope(
            // Back is handled here so the "Press Back twice to exit"
            // preference can either close the app or do nothing at all.
            canPop: false,
            onPopInvokedWithResult: _handleBackPress,
            child: LandscapeDashboard(
              channels: channels,
              initialSection: _landscapeSection,
              onOpenChannel: (c) => _openPlayer(channels, c),
              onOpenSettings: _openSettings,
              banner: const _GlobalAnnouncementTicker(),
            ),
          );
        }


        return PopScope(
          // Back is handled here so the "Press Back twice to exit" preference
          // can either close the app or do nothing at all.
          canPop: false,
          onPopInvokedWithResult: _handleBackPress,
          child: Scaffold(
            backgroundColor: AppTheme.backgroundBlack,
            // Let the page content run behind the bottom navigation bar so the
            // bar's faded top edge blends into it instead of cutting a line.
            extendBody: portrait,
            body: DynamicBackground(
              preset: settings.gradientPreset,
              imageUrl: heroImage,
              child: SafeArea(
                // In landscape, respect left/right notch insets.
                // In portrait, don't add bottom since the nav bar handles it.
                bottom: false,
                left: portrait ? true : true,
                right: portrait ? true : true,
                child: _buildDashboardShell(
                  context,
                  s,
                  16.0,
                  // ── Movies tab: bundled MyTV catalogue ──────────────────
                  // Was `KurdfilmMoviesTab`, which pulled its list from
                  // app.kurdfilm.krd / beenar.net / movieskurdish.com and opened
                  // the films in a WebView. The movie rows now ship inside the
                  // APK (assets/catalogue/mytv_movies.dat) as ordinary Channels,
                  // so the tab reuses the app's own native movie library and
                  // player — no third-party sites, no WebView.
                  _navIndex == 1
                      ? _buildMovieLibraryContent(context, s, channels, settings)
                      : filtered.isEmpty
                              ? _buildEmptyState(s)
                              : _buildScrollableContent(
                              context,
                              s,
                              filteredForNav,
                              filtered,
                              groups,
                              settings,
                              settings.reduceMotion ? 100 : 220,
                              16.0,
                              managedGroups,
                              channels,
                            ),
                  settings,
                ),
              ),
            ),
            bottomNavigationBar: portrait
                ? _buildBottomNav(s, MediaQuery.paddingOf(context).bottom, settings)
                : null,
          ),
        );
      },
      loading: () => const Scaffold(
        backgroundColor: AppTheme.backgroundBlack,
      ),
      error: (e, _) => Scaffold(
        backgroundColor: AppTheme.backgroundBlack,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              '${s.channelLoadError}: $e',
              style: AppTheme.withRabarIfKurdish(
                s.locale,
                const TextStyle(color: Colors.white70),
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }

  /// Combined column/shell.
  Widget _buildDashboardShell(
    BuildContext context,
    AppStrings s,
    double pad,
    Widget expandedChild,
    AppSettingsData settings,
  ) {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    if (!landscape) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTopBar(context, s, pad),
          const _GlobalAnnouncementTicker(),
          if (_searchOpen) _buildSearchField(s, pad),
          Expanded(child: expandedChild),
        ],
      );
    }

    // Landscape: side rail + content column.
    // Wrap content in SafeArea to guard against right-side notch/camera.
    final isTv = ref.watch(deviceTypeProvider).asData?.value == DeviceType.tv;
    final contentDir = TextDirection.ltr;
    final insets = MediaQuery.paddingOf(context);
    final bodyColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isTv) _buildTopBar(context, s, pad),
        const _GlobalAnnouncementTicker(),
        if (_searchOpen) _buildSearchField(s, pad),
        Expanded(child: expandedChild),
      ],
    );

    return Row(
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSideRail(s, false, settings),
        Expanded(
          // Pad right side for potential notch/cutout in landscape
          child: Padding(
            padding: EdgeInsets.only(right: insets.right),
            child: Directionality(
              textDirection: contentDir,
              child: bodyColumn,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSideRail(AppStrings s, bool isTv, AppSettingsData settings) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    const railWidth = 100.0;
    final accent = _accent;

    return AnimatedBuilder(
      animation: _sidebarShimmerAnim,
      builder: (context, child) {
        return Container(
          width: railWidth,
          margin: const EdgeInsets.fromLTRB(12, 12, 0, 12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Stack(
                children: [
                  // ── Frosty base container ─────────────────────────────────
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28),
                      color: Colors.black.withOpacity(0.30),
                      border: Border.all(
                        color: Colors.white.withOpacity(0.09),
                        width: 1,
                      ),
                    ),
                  ),
                  // ── Palette ambient glow on left edge ─────────────────────
                  Positioned(
                    left: -20,
                    top: 0,
                    bottom: 0,
                    child: Opacity(
                      opacity: 0.12 + (_sidebarShimmerAnim.value * 0.08),
                      child: Container(
                        width: 60,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              accent.withOpacity(0.8),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // ── Shimmer sweep ─────────────────────────────────────────
                  Positioned.fill(
                    child: Opacity(
                      opacity: 0.04 + (_sidebarShimmerAnim.value * 0.04),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          gradient: LinearGradient(
                            begin: Alignment(
                              -1.2 + (_sidebarShimmerAnim.value * 2.4),
                              -1.2,
                            ),
                            end: Alignment(
                              -1.2 + (_sidebarShimmerAnim.value * 2.4) + 0.6,
                              1.2,
                            ),
                            colors: [
                              Colors.white.withOpacity(0),
                              Colors.white.withOpacity(0.8),
                              Colors.white.withOpacity(0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // ── Rail items ────────────────────────────────────────────
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final bool isCompact = constraints.maxHeight < 600;
                      return SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(6, isCompact ? 12 : 30, 6, math.max(bottom, 20)),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: constraints.maxHeight - math.max(bottom, 20) - (isCompact ? 12 : 30)),
                          child: IntrinsicHeight(
                            child: Column(
                              children: [
                                // Plain brand mark — the admin portal is no
                                // longer reachable from here; it opens from the
                                // settings footer now.
                                KobaniWordmark(height: isCompact ? 18 : 24),
                                SizedBox(height: isCompact ? 20 : 60),
                                _railItem(s, 0, Icons.live_tv_rounded, s.navLiveTv, _navIndex == 0, isCompact: isCompact),
                                SizedBox(height: isCompact ? 8 : 16),
                                _railItem(s, 1, Icons.movie_creation_rounded, s.navMovies, _navIndex == 1, isCompact: isCompact),
                                SizedBox(height: isCompact ? 8 : 16),
                                _railItem(s, 2, Icons.sports_basketball_rounded, s.navSport, _navIndex == 2, isCompact: isCompact),
                                const Spacer(),
                                SizedBox(height: isCompact ? 8 : 16),
                                _railItem(s, -1, Icons.settings_suggest_rounded, s.settingsTooltip, false, onTap: _openSettings, isCompact: isCompact),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _railItem(AppStrings s, int index, IconData icon, String label, bool selected, {VoidCallback? onTap, bool isCompact = false}) {
    final accent = _accent;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        if (onTap != null) {
          onTap();
        } else {
          setState(() => _navIndex = index);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutBack,
        width: isCompact ? 60 : 70,
        padding: EdgeInsets.symmetric(vertical: isCompact ? 8 : 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(isCompact ? 14 : 18),
          color: selected ? accent.withOpacity(0.15) : Colors.transparent,
          border: Border.all(
            color: selected ? accent : Colors.transparent,
            width: 1.5,
          ),
          boxShadow: selected ? [
            BoxShadow(color: accent.withOpacity(0.45), blurRadius: 22, spreadRadius: -2),
          ] : [],
        ),
        child: Column(
          children: [
            Icon(
              icon,
              color: selected ? accent : Colors.white.withOpacity(0.4),
              size: isCompact ? 24 : 34,
              shadows: selected ? [
                Shadow(color: accent.withOpacity(0.6), blurRadius: 12),
              ] : [],
            ),
            SizedBox(height: isCompact ? 4 : 6),
            Text(
              label.toUpperCase(),
              style: TextStyle(
                color: selected ? Colors.white : Colors.white.withOpacity(0.3),
                fontSize: isCompact ? 8 : 9,
                fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
                letterSpacing: 0.8,
              ),
              maxLines: 1,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    AppStrings s,
    double pad,
  ) {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    return Padding(
      padding: EdgeInsets.fromLTRB(pad * 0.5, landscape ? pad * 0.25 : pad * 0.75, pad * 0.5, landscape ? 4 : 8),
      child: Row(
        children: [
          // Glass Menu Button
          _glassContainer(
            borderRadius: BorderRadius.circular(14),
            child: IconButton(
              tooltip: s.settingsTooltip,
              icon: const Icon(Icons.settings_suggest_rounded, color: Colors.white, size: 22),
              onPressed: _openSettings,
            ),
          ),
          const SizedBox(width: 8),
          // Centered brand mark — plain logo only, no glass box or border around
          // it, and no tap gesture (the admin portal opens from the settings
          // footer instead).
          if (!landscape)
            Expanded(
              child: SizedBox(
                height: 44,
                child: Center(
                  child: KobaniWordmark(height: 26),
                ),
              ),
            )
          else
            const Spacer(),
          const SizedBox(width: 8),
          // Glass Search Toggle
          _glassContainer(
            borderRadius: BorderRadius.circular(14),
            child: IconButton(
              icon: Icon(
                _searchOpen ? Icons.close_rounded : Icons.search_rounded,
                color: _searchOpen ? _accent : Colors.white,
              ),
              onPressed: () {
                setState(() {
                  _searchOpen = !_searchOpen;
                  if (!_searchOpen) _searchController.clear();
                });
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Utility for consistent glassmorphism
  Widget _glassContainer({required Widget child, required BorderRadius borderRadius, double blur = 12}) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.25),
            borderRadius: borderRadius,
            border: Border.all(color: Colors.white.withOpacity(0.08), width: 1),
          ),
          child: child,
        ),
      ),
    );
  }

  TextStyle _searchFieldStyle(BuildContext context, {required double opacity}) {
    final isAndroid = Theme.of(context).platform == TargetPlatform.android;
    return TextStyle(
      color: Colors.white.withOpacity(opacity),
      fontSize: 16,
      fontFamily: isAndroid ? 'Roboto' : null,
    );
  }

  Widget _buildSearchField(AppStrings s, double pad) {
    return Padding(
      padding: EdgeInsets.fromLTRB(pad * 0.5, 0, pad * 0.5, 8),
      child: _glassContainer(
        borderRadius: BorderRadius.circular(16),
        blur: 15,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: _accent.withOpacity(0.7), size: 22),
              Expanded(
                child: CupertinoTextField(
                  controller: _searchController,
                  autofocus: true,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                  style: _searchFieldStyle(context, opacity: 1),
                  placeholder: s.searchHint,
                  placeholderStyle: _searchFieldStyle(context, opacity: 0.4),
                  cursorColor: _accent,
                  selectionControls: materialTextSelectionControls,
                  decoration: const BoxDecoration(color: Colors.transparent),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              if (_searchController.text.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.clear_rounded, color: Colors.white54, size: 20),
                  onPressed: () {
                    _searchController.clear();
                    setState(() {});
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(AppStrings s, {String? title, String? subtitle}) {
    final message = title ?? s.noChannelsInSection;
    final sub = subtitle;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Lottie.network(
              'https://lottie.host/e2b6a5b8-5c4d-4467-b50e-3b2d71c4639a/y8ZUr3K4M3.json',
              width: 140,
              height: 140,
              fit: BoxFit.contain,
            ),
            const SizedBox(height: 24),
            Text(
              message,
              style: AppTheme.withRabarIfKurdish(
                s.locale,
                TextStyle(color: Colors.white.withOpacity(0.45)),
              ),
              textAlign: TextAlign.center,
            ),
            if (sub != null) ...[
              const SizedBox(height: 8),
              Text(
                sub,
                style: AppTheme.withRabarIfKurdish(
                  s.locale,
                  TextStyle(color: Colors.white.withOpacity(0.22), fontSize: 13),
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildScrollableContent(
    BuildContext context,
    AppStrings s,
    List<Channel> allChannels,
    List<Channel> filteredFlat,
    Map<String, List<Channel>> groups,
    AppSettingsData settings,
    int animMs,
    double pad,
    List<ChannelGroup> managedGroups,
    List<Channel> fullChannels,
  ) {
    final isTv = ref.watch(deviceTypeProvider).asData?.value == DeviceType.tv;
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final crossCount = isTv ? 6 : (isLandscape ? 5 : 3);
    
    final featured = fullChannels.where((c) => c.featured).toList();
    
    // Sort by custom featured order defined in Admin Portal
    featured.sort((a, b) => a.featuredOrder.compareTo(b.featuredOrder));

    // Channels the owner published in the last two weeks. Shown in their own
    // row above the featured carousel so a new channel never gets buried in
    // a 368-row catalogue.
    final freshChannels = _newChannels(fullChannels).take(12).toList();

    // Show up to 5 featured items
    final slideChannels = featured.take(5).toList();

    // Prepare sorted groups based on Admin preference (with M3U fallback).
    // News categories are lifted to the top afterwards, keeping the admin
    // order intact for every other section.
    final originalKeys = groups.keys.toList();
    final sortedGroupEntries = groups.entries.toList()..sort((a, b) {
      final ga = managedGroups.firstWhere((g) => g.name == a.key, orElse: () => ChannelGroup(key: '', name: a.key, order: 999999));
      final gb = managedGroups.firstWhere((g) => g.name == b.key, orElse: () => ChannelGroup(key: '', name: b.key, order: 999999));
      if (ga.order != gb.order) return ga.order.compareTo(gb.order);
      return originalKeys.indexOf(a.key).compareTo(originalKeys.indexOf(b.key));
    });

    // News first: lift the news sections above the rest. Everything else keeps
    // the order the admin portal / M3U file gave it.
    final newsNames = sortedGroupEntries
        .map((e) => e.key)
        .where(ChannelClassifier.isNewsGroup)
        .toSet();
    final orderedGroupEntries = newsNames.isEmpty
        ? sortedGroupEntries
        : <MapEntry<String, List<Channel>>>[
            ...sortedGroupEntries.where((e) => newsNames.contains(e.key)),
            ...sortedGroupEntries.where((e) => !newsNames.contains(e.key)),
          ];

    final heroChannel = _focusedChannel ?? (filteredFlat.isNotEmpty ? filteredFlat.first : null);

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        // ── NEW CHANNELS ────────────────────────────────────────────────────
        // Sits above everything else, including the featured carousel, so a
        // channel the owner just published is the first thing on the page.
        if (_searchController.text.trim().isEmpty && freshChannels.isNotEmpty)
          SliverToBoxAdapter(
            child: _buildNewChannelsRow(context, s, freshChannels, fullChannels, pad, isTv),
          ),

        if (_navIndex == 1) // Movies Tab Cinematic Header
          SliverToBoxAdapter(
            child: _buildMovieCinematicHeader(s, groups.keys.toList(), pad),
          ),
        
        if (_navIndex == 2) // Sport Tab Header
          SliverToBoxAdapter(
            child: _buildSportHeader(s, pad),
          ),

        if (_navIndex == 0 &&
            !isLandscape &&
            _searchController.text.trim().isEmpty &&
            slideChannels.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(pad, 8, pad, 16),
              child: _FeaturedCarousel(
                slides: slideChannels,
                s: s,
                animMs: animMs,
                gradientPreset: settings.gradientPreset,
                reduceMotion: settings.reduceMotion,
                onWatch: (c) => _openPlayer(fullChannels, c),
              ),
            ),
          ),
        ...orderedGroupEntries.asMap().entries.map((groupEntry) {
          final i = groupEntry.key;
          final entry = groupEntry.value;
          return SliverToBoxAdapter(
            child: _StaggeredEntrance(
              index: i,
              reduceMotion: settings.reduceMotion,
              child: _buildGroupSection(
                context,
                s,
                allChannels,
                entry.key,
                entry.value,
                crossCount,
                animMs,
                pad,
                isTv,
                settings,
              ),
            ),
          );
        }),
        // Extra bottom padding: portrait = behind the bottom nav (fade band +
        // bar + system inset), landscape = safe area bottom inset.
        SliverToBoxAdapter(
          child: Builder(builder: (ctx) {
            final isLandscape = MediaQuery.orientationOf(ctx) == Orientation.landscape;
            final insets = MediaQuery.paddingOf(ctx);
            return SizedBox(
              height: isLandscape
                  ? math.max(insets.bottom + 20, 40)
                  : _navContentBottom(ctx) + 24,
            );
          }),
        ),
      ],
    );
  }

  Widget _buildSportHeader(AppStrings s, double pad) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(pad, 20, pad, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _accent.withOpacity(0.05),
            Colors.transparent,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.navSport.toUpperCase(),
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 1.5, color: Colors.white),
          ),
          const SizedBox(height: 8),
          Text(
            'Live Sports Channels',
            style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  Widget _buildMovieCinematicHeader(AppStrings s, List<String> categories, double pad) {
    final years = ['2026', '2025', '2024', '2023', '2022', '2021'];
    final sortedCats = categories.where((c) => c.toLowerCase() != 'general' && c.toLowerCase() != 'live tv').toList();
    
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(pad, 20, pad, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _accent.withOpacity(0.05),
            Colors.transparent,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                s.navMovies.toUpperCase(),
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 1.5, color: Colors.white),
              ),
              const Spacer(),
              if (_movieCategoryFilter != null || _movieYearFilter != null || _searchController.text.isNotEmpty)
                FilledButton.icon(
                  onPressed: () => setState(() { 
                    _movieCategoryFilter = null; 
                    _movieYearFilter = null; 
                    _searchController.clear();
                  }),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Clear All', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white.withOpacity(0.1),
                    foregroundColor: Colors.white70,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          
          // Filters and Search Row
          Row(
            children: [
              _buildFilterDropdown(
                label: _movieYearFilter ?? 'Year',
                icon: Icons.calendar_today_rounded,
                onTap: () => _showFilterSheet('Release Year', ['Any Year', ...years], _movieYearFilter ?? 'Any Year', (v) {
                  setState(() => _movieYearFilter = v == 'Any Year' ? null : v);
                }),
              ),
              const SizedBox(width: 8),
              _buildFilterDropdown(
                label: _movieCategoryFilter ?? 'Category',
                icon: Icons.movie_creation_rounded,
                onTap: () => _showFilterSheet('Categories', ['All Movies', ...sortedCats], _movieCategoryFilter ?? 'All Movies', (v) {
                  setState(() => _movieCategoryFilter = v == 'All Movies' ? null : v);
                }),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _glassContainer(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    height: 44,
                    child: Row(
                      children: [
                        const SizedBox(width: 12),
                        Icon(Icons.search_rounded, color: Theme.of(context).primaryColor, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            onChanged: (v) => setState(() {}),
                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                            decoration: InputDecoration(
                              hintText: 'SEARCH MOVIES...',
                              hintStyle: TextStyle(color: Colors.white.withOpacity(0.2), fontSize: 11, letterSpacing: 1),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(vertical: 12),
                              isDense: true,
                            ),
                          ),
                        ),
                        if (_searchController.text.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 16, color: Colors.white38),
                            onPressed: () => setState(() => _searchController.clear()),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showFilterSheet(String title, List<String> items, String selected, ValueChanged<String> onSelected) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141A22),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      isScrollControlled: true,
      builder: (context) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.5,
          maxChildSize: 0.8,
          minChildSize: 0.3,
          builder: (context, scrollController) {
            return SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2))),
                  const SizedBox(height: 16),
                  Text(title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollController,
                      itemCount: items.length,
                      itemExtent: 56.0,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final isSelected = item == selected;
                        return ListTile(
                          title: Text(item, style: TextStyle(color: isSelected ? _accent : Colors.white)),
                          trailing: isSelected ? Icon(Icons.check_rounded, color: _accent) : null,
                          onTap: () {
                            Navigator.pop(context);
                            onSelected(item);
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildFilterDropdown({required String label, required IconData icon, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(0.1)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white54, size: 16),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 60),
              child: Text(
                label,
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 2),
            const Icon(Icons.arrow_drop_down_rounded, color: Colors.white38, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _buildTvHeroSection(BuildContext context, AppStrings s, List<Channel> allChannels, Channel ch) {
    return Container(
      height: 380,
      margin: const EdgeInsets.fromLTRB(24, 24, 24, 40),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white10),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.4),
            blurRadius: 32,
            offset: const Offset(0, 16),
          )
        ],
      ),
      child: Stack(
        children: [
          // Background Mood Glow
          Positioned.fill(
             child: Opacity(
               opacity: 0.15,
               child: ChannelLogoImage(
                  logo: ch.logo,
                  channelName: ch.name,
                  fit: BoxFit.cover,
               ),
             ),
          ),
          Padding(
            padding: const EdgeInsets.all(48.0),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: _accent.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: _accent.withOpacity(0.3)),
                        ),
                        child: Text(
                          ch.group.toUpperCase(),
                          style: TextStyle(color: _accent, fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 1.2),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        ch.name,
                        style: AppTheme.withRabarIfKurdish(
                          s.locale,
                          const TextStyle(fontSize: 48, fontWeight: FontWeight.w900, color: Colors.white, height: 1.1),
                        ),
                      ),
                      const SizedBox(height: 32),
                      GestureDetector(
                        onTap: () => _openPlayer(allChannels, ch),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                          decoration: BoxDecoration(
                            color: _accent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.play_arrow_rounded, color: Colors.black, size: 28),
                              const SizedBox(width: 12),
                              Text(
                                s.watchNow,
                                style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 18),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 48),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 240, maxWidth: 240),
                      child: ChannelLogoImage(
                        logo: ch.logo,
                        channelName: ch.name,
                        fit: BoxFit.contain,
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

  Widget _buildGroupSection(
    BuildContext context,
    AppStrings s,
    List<Channel> allChannels,
    String title,
    List<Channel> sectionChannels,
    int crossCount,
    int animMs,
    double pad,
    bool isTv,
    AppSettingsData settings,
  ) {
    final isMovie = _navIndex == 1;
    final titleSize = isTv ? 22.0 : 16.0;
    
    if (isTv) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(left: pad + 8, bottom: 20),
              child: Text(
                title.toUpperCase(),
                style: AppTheme.withRabarIfKurdish(
                  s.locale,
                  TextStyle(
                    fontSize: titleSize,
                    fontWeight: FontWeight.w900,
                    color: Colors.white.withOpacity(0.9),
                    letterSpacing: 1.5,
                  ),
                ),
              ),
            ),
            SizedBox(
              height: isMovie ? 320 : 180,
              child: settings.reduceMotion
                ? ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.only(left: pad),
                    itemCount: sectionChannels.length,
                    itemExtent: isMovie ? 240.0 : 170.0,
                    itemBuilder: (context, index) {
                      final ch = sectionChannels[index];
                      return Container(
                        width: isMovie ? 220 : 150,
                        margin: const EdgeInsets.only(right: 20),
                        child: isMovie
                            ? _buildMovieTile(context, s, allChannels, ch, animMs)
                            : _buildGridChannelTile(context, s, allChannels, ch, animMs),
                      );
                    },
                  )
                : AnimationLimiter(
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.only(left: pad),
                      itemCount: sectionChannels.length,
                      itemExtent: isMovie ? 240.0 : 170.0,
                      itemBuilder: (context, index) {
                        final ch = sectionChannels[index];
                        return AnimationConfiguration.staggeredList(
                          position: index,
                          duration: const Duration(milliseconds: 375),
                          child: SlideAnimation(
                            horizontalOffset: 80.0,
                            child: ScaleAnimation(
                              scale: 0.9,
                              child: FadeInAnimation(
                              child: Container(
                                width: isMovie ? 220 : 150,
                                margin: const EdgeInsets.only(right: 20),
                                child: isMovie
                                    ? _buildMovieTile(context, s, allChannels, ch, animMs)
                                    : _buildGridChannelTile(context, s, allChannels, ch, animMs),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(left: pad, right: pad, top: 16, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 22,
                decoration: BoxDecoration(
                  color: _accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '$title |',
                style: AppTheme.withRabarIfKurdish(
                  s.locale,
                  TextStyle(fontSize: titleSize, fontWeight: FontWeight.bold, color: Colors.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: isMovie ? 3 : crossCount,
              crossAxisSpacing: isMovie ? 14 : 12,
              mainAxisSpacing: isMovie ? 16 : 16,
              childAspectRatio: isMovie ? 0.62 : 0.85,
            ),
            itemCount: sectionChannels.length,
            itemBuilder: (context, index) => isMovie
                ? _buildMovieTile(context, s, allChannels, sectionChannels[index], animMs)
                : _buildGridChannelTile(context, s, allChannels, sectionChannels[index], animMs),
          ),
        ],
      ),
    );
  }

  /// Horizontal strip of channels the owner published in the last two weeks.
  ///
  /// Deliberately sits above the featured carousel: a channel added from the
  /// admin portal is the thing the owner wants to see, and it would otherwise
  /// be buried among hundreds of bundled rows.
  Widget _buildNewChannelsRow(
    BuildContext context,
    AppStrings s,
    List<Channel> fresh,
    List<Channel> allChannels,
    double pad,
    bool isTv,
  ) {
    final cardWidth = isTv ? 170.0 : 116.0;
    final cardHeight = isTv ? 180.0 : 132.0;

    return Padding(
      padding: EdgeInsets.only(top: isTv ? 8 : 4, bottom: isTv ? 24 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: isTv ? 24 : 18,
                  decoration: BoxDecoration(
                    color: _accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  s.newChannelsLabel,
                  style: AppTheme.withRabarIfKurdish(
                    s.locale,
                    TextStyle(
                      fontSize: isTv ? 20 : 15,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _accent.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _accent.withOpacity(0.45)),
                  ),
                  child: Text(
                    '${fresh.length}',
                    style: AppTheme.withRabarIfKurdish(
                      s.locale,
                      TextStyle(
                        fontSize: isTv ? 13 : 11,
                        fontWeight: FontWeight.w800,
                        color: _accent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: isTv ? 14 : 10),
          SizedBox(
            height: cardHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.symmetric(horizontal: pad),
              itemCount: fresh.length,
              separatorBuilder: (_, __) => SizedBox(width: isTv ? 16 : 10),
              itemBuilder: (context, index) {
                final ch = fresh[index];
                return _buildNewChannelCard(context, s, allChannels, ch, cardWidth, isTv);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNewChannelCard(
    BuildContext context,
    AppStrings s,
    List<Channel> allChannels,
    Channel channel,
    double width,
    bool isTv,
  ) {
    const radius = 18.0;
    final focused = isTv && _focusedChannel == channel;

    return RepaintBoundary(
      child: SizedBox(
        width: width,
        child: GestureDetector(
          onTap: () => _openPlayer(allChannels, channel),
          onLongPress: () {
            final favs = ref.read(favoritesProvider.notifier);
            final wasFav = favs.isFavorite(channel);
            favs.toggle(channel);
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(wasFav
                  ? '${channel.name} removed from favorites'
                  : '${channel.name} saved to favorites'),
              duration: const Duration(seconds: 2),
            ));
          },
          child: Focus(
            onFocusChange: (f) {
              if (f && mounted) {
                setState(() => _focusedChannel = channel);
                _extractPalette(channel.logo);
              }
            },
            child: Column(
              children: [
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(radius),
                      color: const Color(0xFF141A22).withOpacity(0.85),
                      border: Border.all(
                        color: focused ? _accent : _accent.withOpacity(0.35),
                        width: focused ? 2.5 : 1.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: _accent.withOpacity(focused ? 0.4 : 0.14),
                          blurRadius: focused ? 20 : 10,
                          spreadRadius: focused ? 1 : 0,
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: ChannelLogoImage(
                              logo: channel.logo,
                              channelName: channel.name,
                              width: double.infinity,
                              height: double.infinity,
                              fit: BoxFit.contain,
                              fallback: Icon(
                                Icons.tv_rounded,
                                color: Colors.white24,
                                size: isTv ? 34 : 26,
                              ),
                            ),
                          ),
                          Positioned(
                            top: 6,
                            left: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: _accent,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                'NEW',
                                style: AppTheme.withRabarIfKurdish(
                                  s.locale,
                                  const TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.black,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  channel.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppTheme.withRabarIfKurdish(
                    s.locale,
                    TextStyle(
                      fontSize: isTv ? 13 : 11,
                      fontWeight: focused ? FontWeight.w900 : FontWeight.w600,
                      color: focused ? Colors.white : Colors.white70,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGridChannelTile(
    BuildContext context,
    AppStrings s,
    List<Channel> allChannels,
    Channel channel,
    int animMs,
  ) {
    const kTileRadius = 24.0;
    final isTv = ref.watch(deviceTypeProvider).asData?.value == DeviceType.tv;
    final focused = isTv && (_focusedChannel == channel);
    // Resolution badge — see AppSettingsData.showResolutionBadge.
    final showBadge = ref.watch(appUiSettingsProvider).asData?.value.showResolutionBadge ?? true;
    final badgeLabel = showBadge ? StreamQualityBadge.label(channel) : null;
    
    return RepaintBoundary(
      child: GestureDetector(
        onTap: () => _openPlayer(allChannels, channel),
        onLongPress: () {
          final favs = ref.read(favoritesProvider.notifier);
          final isFav = favs.isFavorite(channel);
          favs.toggle(channel);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isFav ? '${channel.name} removed from favorites' : '${channel.name} saved to favorites'),
            duration: const Duration(seconds: 2),
          ));
        },
      child: Focus(
        onFocusChange: (f) {
           if (f && mounted) {
             setState(() => _focusedChannel = channel);
             _extractPalette(channel.logo);
           }
        },
        child: Column(
          children: [
            Expanded(
              child: AnimatedContainer(
                duration: Duration(milliseconds: animMs),
                curve: Curves.easeOutCubic,
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(kTileRadius),
                  color: const Color(0xFF141A22).withOpacity(0.8),
                  border: Border.all(
                    color: focused ? _accent.withOpacity(0.8) : Colors.white.withOpacity(0.05),
                    width: focused ? 2.5 : 1.0,
                  ),
                  boxShadow: focused ? [
                    BoxShadow(
                      color: _accent.withOpacity(0.4),
                      blurRadius: 20,
                      spreadRadius: 1,
                    ),
                  ] : [],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(kTileRadius),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: ChannelLogoImage(
                          logo: channel.logo,
                          channelName: channel.name,
                          width: double.infinity,
                          height: double.infinity,
                          fit: BoxFit.contain,
                          fallback: Icon(Icons.tv_rounded, color: Colors.white24, size: isTv ? 40 : 28),
                        ),
                      ),
                      if (focused)
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Colors.white.withOpacity(0.1),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (badgeLabel != null)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.6),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: _accent.withOpacity(0.6), width: 1),
                            ),
                            child: Text(
                              badgeLabel!,
                              style: TextStyle(
                                color: _accent,
                                fontSize: isTv ? 11 : 9,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              channel.name,
              style: AppTheme.withRabarIfKurdish(
                s.locale,
                TextStyle(
                  fontSize: isTv ? 14 : 12, 
                  color: focused ? Colors.white : Colors.white70, 
                  fontWeight: focused ? FontWeight.w900 : FontWeight.w600,
                  letterSpacing: focused ? 0.5 : 0,
                ),
              ),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ));
  }

  /// Larger poster-style tile for Movies. The logo/poster fills
  /// the card and the title sits on a gradient strip at the bottom.
  Widget _buildMovieTile(
    BuildContext context,
    AppStrings s,
    List<Channel> allChannels,
    Channel channel,
    int animMs,
  ) {
    const kTileRadius = 18.0;

    final isTv = ref.watch(deviceTypeProvider).asData?.value == DeviceType.tv;
    final focused = isTv && (_focusedChannel == channel);

    return RepaintBoundary(
      child: GestureDetector(
        onTap: () => _openPlayer(allChannels, channel),
        onLongPress: () {
          final favs = ref.read(favoritesProvider.notifier);
          final isFav = favs.isFavorite(channel);
          favs.toggle(channel);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isFav ? '${channel.name} removed from favorites' : '${channel.name} saved to favorites'),
            duration: const Duration(seconds: 2),
          ));
        },
      child: Focus(
        onFocusChange: (f) {
          if (f && mounted) {
            setState(() => _focusedChannel = channel);
            _extractPalette(channel.logo);
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Poster: Use channel logo directly (no TMDB override)
            if (channel.logo != null && channel.logo!.isNotEmpty)
              ChannelLogoImage(
                logo: channel.logo,
                channelName: channel.name,
                width: double.infinity,
                height: double.infinity,
                fit: BoxFit.cover,
                fallback: _movieFallback(),
              )
            else
              _movieFallback(),
            // Gradient overlay bottom
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.transparent,
                      Colors.black.withOpacity(isTv ? 0.4 : 0.65),
                      Colors.black.withOpacity(isTv ? 0.8 : 0.92),
                    ],
                    stops: const [0, 0.45, 0.78, 1],
                  ),
                ),
              ),
            ),
            // Play icon center: hide on TV focus for cleaner look
            if (!isTv)
              Center(
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.45),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withOpacity(0.25)),
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white.withOpacity(0.85),
                    size: 22,
                  ),
                ),
              ),
            // Title
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Text(
                channel.name,
                style: AppTheme.withRabarIfKurdish(
                  s.locale,
                  TextStyle(
                    fontSize: isTv ? 14 : 12,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    shadows: [
                      Shadow(color: Colors.black.withOpacity(0.7), blurRadius: 6),
                    ],
                  ),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    ));
  }

  Widget _movieFallback() {
    return Container(
      color: const Color(0xFF1C2430),
      child: Center(
        child: Icon(
          Icons.movie_rounded,
          size: 40,
          color: _accent.withOpacity(0.2),
        ),
      ),
    );
  }

  /// Height of the transparent fade band that sits above the bar's buttons and
  /// melts the bar's top edge into the page content scrolling behind it.
  static const double _navFadeHeight = 36;

  /// Bottom padding that page content must reserve so its last row can scroll
  /// clear of the bottom navigation bar (which now floats over the body).
  double _navContentBottom(BuildContext context) =>
      _navFadeHeight + kBottomNavigationBarHeight + MediaQuery.viewPaddingOf(context).bottom;

  Widget _buildBottomNav(AppStrings s, double bottomInset, AppSettingsData settings) {
    final accent = _accent;
    // The bar's own surface colour.
    const base = Color(0xFF080C12);

    return Theme(
      data: Theme.of(context).copyWith(
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Fade band: starts at fully transparent (alpha 0) at its very top
          // edge and ramps to the bar's solid colour at its bottom, so there is
          // no hard line where the bar meets the content.
          IgnorePointer(
            child: Container(
              height: _navFadeHeight,
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    base.withOpacity(0.0),
                    base.withOpacity(0.10),
                    base.withOpacity(0.36),
                    base.withOpacity(0.72),
                    base.withOpacity(0.94),
                    base,
                  ],
                  stops: const [0.0, 0.22, 0.46, 0.70, 0.88, 1.0],
                ),
              ),
            ),
          ),
          BottomNavigationBar(
            // Solid bar below the fade, zero elevation so it casts no shadow
            // line of its own.
            backgroundColor: base,
            type: BottomNavigationBarType.fixed,
            selectedItemColor: accent,
            unselectedItemColor: Colors.white38,
            currentIndex: _navIndex,
            elevation: 0,
            onTap: (index) {
              HapticFeedback.selectionClick();
              setState(() => _navIndex = index);
            },
            items: [
              BottomNavigationBarItem(
                icon: const ImageIcon(AssetImage('assets/images/flixy/ic_tv.png'), size: 24),
                label: s.navLiveTv,
              ),
              BottomNavigationBarItem(
                icon: const ImageIcon(AssetImage('assets/images/flixy/ic_play_border.png'), size: 24),
                label: s.navMovies,
              ),
              BottomNavigationBarItem(
                icon: const Icon(Icons.sports_soccer_rounded, size: 26),
                label: s.navSport,
              ),
            ],
          ),
        ],
      ),
    );
  }



  /// Category Sidebar (Pane 2) specifically for TV.
  Widget _buildTvCategoryRail(AppStrings s) {
    final channelsAsync = ref.watch(sortedChannelsProvider);
    return channelsAsync.when(
      data: (all) {
        final favorites = ref.watch(favoritesProvider);
        final toGroup = _channelsForNav(all, favorites, []);
        final groups = _groupMap(toGroup);
        // News categories lead the rail, matching the main page order.
        final sortedKeys = ChannelClassifier.newsFirst(groups.keys.toList());
        final selected = _selectedTvGroup;

        return Column(
          children: [
            const SizedBox(height: 48),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  _tvCategoryItem('All', toGroup.length, selected == null, () {
                    setState(() => _selectedTvGroup = null);
                  }),
                  const SizedBox(height: 8),
                  for (final g in sortedKeys) ...[
                    _tvCategoryItem(g, groups[g]?.length ?? 0, selected == g, () {
                      setState(() => _selectedTvGroup = g);
                    }),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ],
        );
      },
      loading: () => Center(child: CircularProgressIndicator(strokeWidth: 2)),
      error: (_, __) => const SizedBox.shrink(),
    );
  }


  // ── TV-only methods — Ghosten-Player exact layout ──────────────────────────

  PreferredSizeWidget _buildTvTopAppbar(AppStrings s, AppSettingsData settings) {
    return _GhostenTvAppBar(
      activeIndex: _tvTabIndex,
      tabs: [s.navHome, s.navMovies, s.navSport, s.navFavorites],
      onTabChange: (i) {
        setState(() {
          _tvTabReverse = i < _tvTabIndex;
          _tvTabIndex = i;
          _selectedTvGroup = null;
        });
      },
      onSearchTap: () {
        setState(() => _searchOpen = !_searchOpen);
      },
      onSettingsTap: () => _tvScaffoldKey.currentState?.openEndDrawer(),
    );
  }

  Widget _buildTvLiveTvTab(AppStrings s, List<Channel> all, List<Channel> favs, AppSettingsData settings) {
    // Exclude both Movies and Sports from the general Live TV tab to keep categories clean
    final live = all.where((c) => !_isMovieChannel(c) && !_isSportChannel(c)).toList();
    return _buildTvDualPaneView(s, live, settings);
  }

  Widget _buildTvMoviesTab(AppStrings s, List<Channel> all, List<Channel> favs, AppSettingsData settings) {
    return _buildMovieLibraryContent(context, s, all, settings);
  }

  Widget _buildTvSportTab(AppStrings s, List<Channel> all, List<Channel> favs, AppSettingsData settings) {
    final sport = all.where(_isSportChannel).toList();
    return _buildTvDualPaneView(s, sport, settings);
  }

  Widget _buildTvFavoritesTab(AppStrings s, List<Channel> favs, AppSettingsData settings) {
    return _buildTvDualPaneView(s, favs, settings);
  }

  /// Ghosten-exact dual-pane: left groups (flex 2) + right channel grid (flex 3)
  Widget _buildTvDualPaneView(AppStrings s, List<Channel> channels, AppSettingsData settings) {
    final groups = _groupMap(channels);
    // News categories lead the group column, matching the main page order.
    final sortedKeys = ChannelClassifier.newsFirst(groups.keys.toList());
    final displayChannels = _selectedTvGroup == null
        ? channels
        : groups[_selectedTvGroup] ?? [];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Left pane: group list (Ghosten flex:2) ──
        Flexible(
          flex: 2,
          child: Material(
            type: MaterialType.transparency,
            clipBehavior: Clip.hardEdge,
            child: DpadRegion(
              memoryKey: 'tv_sidebar',
              child: ListView.separated(
                padding: const EdgeInsets.only(left: 36, right: 12, top: 80, bottom: 60),
                itemCount: sortedKeys.length + 1,
                separatorBuilder: (_, __) => const SizedBox(height: 4),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    // "All" entry
                    return _tvGhostenGroupTile(
                      label: 'All channels',
                      count: channels.length,
                      selected: _selectedTvGroup == null,
                      autofocus: true,
                      onTap: () => setState(() => _selectedTvGroup = null),
                    );
                  }
                  final g = sortedKeys[index - 1];
                  return _tvGhostenGroupTile(
                    label: g,
                    count: groups[g]?.length ?? 0,
                    selected: _selectedTvGroup == g,
                    onTap: () => setState(() => _selectedTvGroup = g),
                  );
                },
              ),
            ),
          ),
        ),
        // ── Right pane: channel grid (Ghosten flex:3, maxCrossAxisExtent 198) ──
        if (channels.isNotEmpty)
          Flexible(
            flex: 3,
            child: displayChannels.isEmpty
                ? _buildEmptyState(s)
                : DpadRegion(
                    memoryKey: 'tv_grid',
                    child: settings.reduceMotion
                        ? ScrollConfiguration(
                            behavior: ScrollConfiguration.of(context),
                            child: GridView.builder(
                              padding: const EdgeInsets.only(left: 8, right: 48, top: 80, bottom: 60),
                              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 198,
                                mainAxisSpacing: 16,
                                crossAxisSpacing: 16,
                              ),
                              itemCount: displayChannels.length,
                              itemBuilder: (context, idx) => _tvGhostenChannelCard(channels, displayChannels[idx]),
                            ),
                          )
                        : AnimationLimiter(
                            child: ScrollConfiguration(
                              behavior: ScrollConfiguration.of(context),
                              child: GridView.builder(
                                padding: const EdgeInsets.only(left: 8, right: 48, top: 80, bottom: 60),
                                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 198,
                                  mainAxisSpacing: 16,
                                  crossAxisSpacing: 16,
                                ),
                                itemCount: displayChannels.length,
                                itemBuilder: (context, idx) {
                                  final ch = displayChannels[idx];
                                  return AnimationConfiguration.staggeredGrid(
                                    position: idx,
                                    duration: const Duration(milliseconds: 375),
                                    columnCount: 4, // Estimate or dynamic
                                    child: ScaleAnimation(
                                      child: FadeInAnimation(
                                        child: _tvGhostenChannelCard(channels, ch),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                  ),
          ),
      ],
    );
  }

  /// Ghosten-exact group item (SlidableSettingItem port)
  Widget _tvGhostenGroupTile({
    required String label,
    required int count,
    required bool selected,
    required VoidCallback onTap,
    bool autofocus = false,
  }) {
    return Material(
      color: selected ? Theme.of(context).colorScheme.secondaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        autofocus: autofocus,
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: ListTile(
          selected: selected,
          selectedTileColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          visualDensity: VisualDensity.compact,
          title: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              color: selected
                  ? Theme.of(context).colorScheme.onSecondaryContainer
                  : Theme.of(context).colorScheme.onSurface,
            ),
          ),
          trailing: Text(
            count.toString(),
            style: TextStyle(
              color: selected
                  ? Theme.of(context).colorScheme.secondary
                  : Theme.of(context).colorScheme.outline,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }

  /// Ghosten-exact channel card (FocusableImage port)
  Widget _tvGhostenChannelCard(List<Channel> all, Channel ch) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => _openPlayer(all, ch),
        onLongPress: () {
          final favs = ref.read(favoritesProvider.notifier);
          final isFav = favs.isFavorite(ch);
          favs.toggle(ch);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isFav ? '${ch.name} removed from favorites' : '${ch.name} saved to favorites'),
            duration: const Duration(seconds: 2),
          ));
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
          // Logo centered with padding 36 (exact Ghosten)
          ch.logo != null && ch.logo!.isNotEmpty
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: ChannelLogoImage(
                    logo: ch.logo,
                    channelName: ch.name,
                    fit: BoxFit.contain,
                  ),
                )
              : Center(
                  child: Icon(
                    Icons.live_tv_outlined,
                    size: 50,
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  ),
                ),
          // Title + group at bottom-left (exact Ghosten)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  ch.name,
                  style: Theme.of(context).textTheme.titleSmall,
                  overflow: TextOverflow.ellipsis,
                ),
                if (ch.group.isNotEmpty)
                  Text(
                    ch.group,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.secondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildTvSettingsDrawer(AppStrings s) {
    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          width: 400,
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.7),
            border: Border(left: BorderSide(color: Colors.white.withOpacity(0.1))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(48, 80, 48, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const KobaniWordmark(height: 32),
                    const SizedBox(height: 40),
                    Text(
                      'SETTINGS',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: 2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'CONFIGURE YOUR EXPERIENCE',
                      style: TextStyle(color: Colors.white.withOpacity(0.3), fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.5),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  children: [
                    _tvGhostenSettingsItem(Icons.palette_rounded, 'APPEARANCE', 'Theme & Gradients', _openSettings),
                    _tvGhostenSettingsItem(Icons.tune_rounded, 'VIDEO ENGINE', 'Codec & Buffering', () {}),
                    _tvGhostenSettingsItem(Icons.dns_rounded, 'SERVER STATUS', 'Database Connection', () {}),
                    _tvGhostenSettingsItem(Icons.shield_rounded, 'PRIVACY', 'Security & Access', () {}),
                    _tvGhostenSettingsItem(Icons.info_rounded, 'ABOUT', 'Version 2.0.4 Premium', () {}),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tvGhostenSettingsItem(IconData icon, String label, String subtitle, VoidCallback onTap) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      visualDensity: VisualDensity.compact,
      onTap: onTap,
    );
  }

  Widget _buildTvCinemaTile(AppStrings s, List<Channel> all, Channel ch) =>
      _tvGhostenChannelCard(all, ch);

  Widget _tvCategoryItem(String label, int count, bool active, VoidCallback onTap) =>
      _tvGhostenGroupTile(label: label, count: count, selected: active, onTap: onTap);

  Widget _buildTvMenuItem(IconData icon, String label, String subtitle, VoidCallback onTap) =>
      _tvGhostenSettingsItem(icon, label, subtitle, onTap);
}

// ── Ghosten-exact auto-hiding TV AppBar ─────────────────────────────────────
class _GhostenTvAppBar extends StatefulWidget implements PreferredSizeWidget {
  const _GhostenTvAppBar({
    required this.activeIndex,
    required this.tabs,
    required this.onTabChange,
    required this.onSearchTap,
    required this.onSettingsTap,
  });

  final int activeIndex;
  final List<String> tabs;
  final ValueChanged<int> onTabChange;
  final VoidCallback onSearchTap;
  final VoidCallback onSettingsTap;

  @override
  State<_GhostenTvAppBar> createState() => _GhostenTvAppBarState();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
}

class _GhostenTvAppBarState extends State<_GhostenTvAppBar> {
  bool _show = true;
  ScrollNotificationObserverState? _scrollObserver;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scrollObserver?.removeListener(_handleScroll);
    final scaffoldState = Scaffold.maybeOf(context);
    if (scaffoldState != null && (scaffoldState.isDrawerOpen || scaffoldState.isEndDrawerOpen)) return;
    _scrollObserver = ScrollNotificationObserver.maybeOf(context);
    _scrollObserver?.addListener(_handleScroll);
  }

  @override
  void dispose() {
    _scrollObserver?.removeListener(_handleScroll);
    super.dispose();
  }

  void _handleScroll(ScrollNotification note) {
    if (note is ScrollUpdateNotification && !(Scaffold.maybeOf(context)?.isEndDrawerOpen ?? false)) {
      final oldShow = _show;
      final metrics = note.metrics;
      switch (metrics.axisDirection) {
        case AxisDirection.up:
        case AxisDirection.down:
          _show = metrics.extentBefore < 100;
          break;
        default:
          break;
      }
      if (_show != oldShow) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageTransitionSwitcher(
      reverse: _show,
      duration: const Duration(milliseconds: 600),
      transitionBuilder: (child, animation, secondaryAnimation) {
        return SharedAxisTransition(
          animation: animation,
          secondaryAnimation: secondaryAnimation,
          transitionType: SharedAxisTransitionType.vertical,
          fillColor: Colors.transparent,
          child: child,
        );
      },
      child: _show
          ? Padding(
              padding: const EdgeInsets.only(left: 36, right: 48),
              child: Row(
                children: [
                  // Search button (Ghosten-exact: TextButton.icon)
                  TextButton.icon(
                    label: const Text('Search'),
                    onPressed: widget.onSearchTap,
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      foregroundColor: Theme.of(context).colorScheme.onSurface,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.search_rounded, size: 20, color: Colors.grey),
                  ),
                  const SizedBox(width: 60),
                  // Tabs — Ghosten-exact animated underline
                  _TvTabs(
                    activeIndex: widget.activeIndex,
                    tabs: widget.tabs,
                    onTabChange: widget.onTabChange,
                  ),
                  const Spacer(),
                  // Settings icon (Ghosten-exact TVIconButton port)
                  _GhostenTvIconButton(
                    onPressed: widget.onSettingsTap,
                    icon: const Icon(Icons.settings_outlined),
                  ),
                  const SizedBox(width: 12),
                  // Clock
                  const _TvClock(),
                ],
              ),
            )
          : const SizedBox(),
    );
  }
}

// ── Ghosten TVIconButton port — focus border on focus ────────────────────────
class _GhostenTvIconButton extends StatefulWidget {
  const _GhostenTvIconButton({required this.onPressed, required this.icon});
  final VoidCallback? onPressed;
  final Widget icon;

  @override
  State<_GhostenTvIconButton> createState() => _GhostenTvIconButtonState();
}

class _GhostenTvIconButtonState extends State<_GhostenTvIconButton> {
  bool _focused = false;
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (_focused != _focusNode.hasFocus) setState(() => _focused = _focusNode.hasFocus);
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: widget.onPressed,
      icon: widget.icon,
      focusNode: _focusNode,
      style: IconButton.styleFrom(
        side: _focused
            ? BorderSide(
                width: 4,
                color: Theme.of(context).colorScheme.inverseSurface,
                strokeAlign: 2,
              )
            : null,
      ),
    );
  }
}

// ── Restored _FeaturedCarousel (mobile use only) ─────────────────────────────
class _FeaturedCarousel extends StatefulWidget {
  const _FeaturedCarousel({
    required this.slides,
    required this.s,
    required this.animMs,
    required this.gradientPreset,
    required this.reduceMotion,
    required this.onWatch,
  });

  final List<Channel> slides;
  final AppStrings s;
  final int animMs;
  final AppGradientPreset gradientPreset;
  final bool reduceMotion;
  final void Function(Channel channel) onWatch;

  @override
  State<_FeaturedCarousel> createState() => _FeaturedCarouselState();
}

class _FeaturedCarouselState extends State<_FeaturedCarousel> with TickerProviderStateMixin {
  static const _autoAdvance = Duration(seconds: 8);
  late final PageController _pageController;
  late final AnimationController _pulseController;
  Timer? _autoTimer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _pulseController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000))..repeat(reverse: true);
    _armAutoAdvance();
  }

  @override
  void didUpdateWidget(covariant _FeaturedCarousel old) {
    super.didUpdateWidget(old);
    if (!_sameSlideOrder(old.slides, widget.slides)) {
      _autoTimer?.cancel();
      _index = 0;
      if (_pageController.hasClients) _pageController.jumpToPage(0);
      setState(() {});
      _armAutoAdvance();
    }
  }

  bool _sameSlideOrder(List<Channel> a, List<Channel> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].url != b[i].url) return false;
    }
    return true;
  }

  void _armAutoAdvance() {
    _autoTimer?.cancel();

    if (widget.slides.length <= 1) {
      return;
    }

    _autoTimer = Timer.periodic(_autoAdvance, (_) {
      if (!mounted || !_pageController.hasClients) return;
      final next = (_index + 1) % widget.slides.length;
      _pageController.animateToPage(
        next,
        duration: Duration(milliseconds: widget.animMs.clamp(200, 500)),
        curve: Curves.easeInOut,
      );
    });
  }

  void _onPageChanged(int i) {
    setState(() {
      _index = i;
    });
    _armAutoAdvance();
  }
  @override
  void dispose() {
    _autoTimer?.cancel();
    _pageController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final accent = AppTheme.accentColor(widget.gradientPreset);

    return SizedBox(
      height: 215,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // ── Slide pages ────────────────────────────────────────────────
          PageView.builder(
            controller: _pageController,
            onPageChanged: _onPageChanged,
            itemCount: widget.slides.length,
            physics: const BouncingScrollPhysics(),
            itemBuilder: (context, i) {
              final ch = widget.slides[i];
              final hasBackdrop = ch.backdrop != null && ch.backdrop!.isNotEmpty;

              return AnimatedBuilder(
                animation: _pageController,
                builder: (context, child) {
                  double page = 0.0;
                  if (_pageController.position.haveDimensions) {
                    page = _pageController.page ?? 0.0;
                  }
                  final diff = (i - page).abs();
                  final scale = (1.0 - diff * 0.10).clamp(0.88, 1.0);
                  final opacity = (1.0 - diff * 0.45).clamp(0.0, 1.0);

                  return Transform.scale(
                    scale: scale,
                    child: Opacity(
                      opacity: opacity,
                      child: child,
                    ),
                  );
                },
                child: GestureDetector(
                  onTap: () => widget.onWatch(ch),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withOpacity(0.18),
                        blurRadius: 28,
                        spreadRadius: -6,
                        offset: const Offset(0, 12),
                      ),
                      BoxShadow(
                        color: Colors.black.withOpacity(0.5),
                        blurRadius: 18,
                        spreadRadius: -4,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // ── Backdrop image ─────────────────
                      if (hasBackdrop)
                        ChannelLogoImage(
                          logo: ch.backdrop,
                          width: double.infinity,
                          height: double.infinity,
                          fit: BoxFit.cover,
                          fallback: _heroFallback(),
                        )
                      else
                        _heroFallback(),

                      // ── Vignette gradient (bottom only) ──────────────────────
                      Positioned(
                        bottom: 0, left: 0, right: 0,
                        height: 80,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [Colors.black.withOpacity(0.8), Colors.transparent],
                            ),
                          ),
                        ),
                      ),

                      // ── Channel Name Overlay ─────────────────
                      Positioned(
                        bottom: 16,
                        left: 20,
                        right: 20,
                        child: Text(
                          ch.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.withRabarIfKurdish(
                            s.locale,
                            const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              shadows: [
                                Shadow(
                                  color: Colors.black54,
                                  blurRadius: 10,
                                  offset: Offset(0, 4),
                                )
                              ]
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
          ),

          // ── Pill indicator dots ────────────────────────────────────────
          if (widget.slides.length > 1)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  widget.slides.length,
                  (i) => AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    curve: Curves.easeOutCubic,
                    width: _index == i ? 22 : 6,
                    height: 4,
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    decoration: BoxDecoration(
                      color: _index == i ? accent : Colors.white24,
                      borderRadius: BorderRadius.circular(4),
                      boxShadow: _index == i ? [
                        BoxShadow(color: accent.withOpacity(0.6), blurRadius: 6),
                      ] : [],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _heroFallback() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppTheme.backgroundBlack, const Color(0xFF1A222E), AppTheme.surfaceGray],
        ),
      ),
      child: Center(
        child: Opacity(
          opacity: 0.05,
          child: Icon(Icons.live_tv_rounded, size: 200, color: Colors.white),
        ),
      ),
    );
  }
}







class _GlobalAnnouncementTicker extends ConsumerWidget {
  const _GlobalAnnouncementTicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appUiSettingsProvider).asData?.value ?? const AppSettingsData();
    final accent = AppTheme.accentColor(settings.gradientPreset);
    return StreamBuilder<RtdbEvent>(
      stream: Rtdb.instance.ref(Rtdb.announcementRecordPath).onValue,
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data?.snapshot.value == null) {
          return const SizedBox.shrink();
        }
        
        final data = rtdbMap(snapshot.data?.snapshot.value);
        // `active` can arrive as a bool, the string "true" or 1 from the console.
        final active = rtdbBool(data['active']);
        // Replace newlines with a separator so all lines are shown horizontally
        final rawText = rtdbString(data['text']);
        final text = rawText.replaceAll(RegExp(r'\n+'), '   •   ');

        if (!active || text.trim().isEmpty) return const SizedBox.shrink();

        return Container(
          height: 40,
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                accent.withOpacity(0.15),
                Colors.transparent,
              ],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            border: Border(
              bottom: BorderSide(color: accent.withOpacity(0.25), width: 1),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.2),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      accent.withOpacity(0.2),
                      Colors.transparent,
                    ],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.campaign_rounded,
                      color: accent,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: accent.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: accent.withOpacity(0.3)),
                      ),
                      child: Text(
                        'ANNOUNCEMENT',
                        style: TextStyle(
                          color: accent,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _MarqueeText(text: text, accent: accent),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MarqueeText extends StatefulWidget {
  final String text;
  final Color accent;
  const _MarqueeText({required this.text, required this.accent});

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText> with SingleTickerProviderStateMixin {
  late ScrollController _scrollController;
  late double _scrollPosition = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startScrolling());
  }

  @override
  void didUpdateWidget(covariant _MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _scrollPosition = 0;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }
  }

  void _startScrolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 30), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_scrollController.hasClients) {
        final max = _scrollController.position.maxScrollExtent;
        if (max > 0) {
          _scrollPosition += 1.5; // Slightly faster scroll
          if (_scrollPosition >= max) {
            _scrollPosition = 0;
          }
          _scrollController.jumpTo(_scrollPosition);
        }
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: _scrollController,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      // Add padding at the start so the text enters cleanly if it's long
      padding: EdgeInsets.only(left: MediaQuery.sizeOf(context).width),
      children: [
        Center(
          child: Text(
            widget.text,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              letterSpacing: 0.5,
              height: 1.2,
            ),
          ),
        ),
        // Add trailing space so it finishes scrolling cleanly before looping
        SizedBox(width: MediaQuery.sizeOf(context).width),
      ],
    );
  }
}



class _TvClock extends ConsumerStatefulWidget {
  const _TvClock();

  @override
  ConsumerState<_TvClock> createState() => _TvClockState();
}

class _TvClockState extends ConsumerState<_TvClock> {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (t) => setState(() {}));
  }
  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final use12 = ref.watch(appUiSettingsProvider).asData?.value.clock12h ?? false;
    final time = TimeFormat.clock(DateTime.now(), use12Hour: use12);
    return Text(
      time,
      style: const TextStyle(color: Colors.white70, fontSize: 22, fontWeight: FontWeight.bold),
    );
  }
}

class _TvTabs extends StatefulWidget {
  const _TvTabs({
    required this.tabs,
    required this.onTabChange,
    required this.activeIndex,
    this.nextFocusNode,
  });
  final List<String> tabs;
  final ValueChanged<int> onTabChange;
  final int activeIndex;
  final FocusNode? nextFocusNode;

  @override
  State<_TvTabs> createState() => _TvTabsState();
}

class _TvTabsState extends State<_TvTabs> {
  double _lineWidth = 0;
  double _lineOffset = 0;
  bool _tabFocused = false;
  late int _active = widget.activeIndex;
  late final _tabKeys = List.generate(widget.tabs.length, (_) => GlobalKey());

  @override
  void didUpdateWidget(covariant _TvTabs old) {
    super.didUpdateWidget(old);
    if (widget.activeIndex != _active) {
      _active = widget.activeIndex;
      setState(() {});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Future.delayed(const Duration(milliseconds: 10)).then((_) {
      if (mounted && _tabKeys[_active].currentContext != null) {
        setState(() => _updateActiveLine(_tabKeys[_active].currentContext!));
      }
    });
  }

  void _updateActiveLine(BuildContext ctx) {
    final box = ctx.findRenderObject()! as RenderBox;
    final parentBox = box.parent?.parent?.parent?.parent as RenderBox?;
    if (parentBox == null) return;
    final offset = box.globalToLocal(Offset.zero, ancestor: parentBox);
    _lineWidth = box.size.width;
    _lineOffset = -offset.dx;
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    return Focus(
      autofocus: true,
      onFocusChange: (f) => setState(() => _tabFocused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent || event is KeyRepeatEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft && _active > 0) {
            _active -= 1;
            widget.onTabChange(_active);
            if (_tabKeys[_active].currentContext != null) {
              _updateActiveLine(_tabKeys[_active].currentContext!);
            }
            setState(() {});
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            if (_active < widget.tabs.length - 1) {
              _active += 1;
              widget.onTabChange(_active);
              if (_tabKeys[_active].currentContext != null) {
                _updateActiveLine(_tabKeys[_active].currentContext!);
              }
              setState(() {});
            } else {
              final siblings = node.parent!.children.toList();
              final index = siblings.indexOf(node);
              if (index + 1 < siblings.length) siblings[index + 1].requestFocus();
            }
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: widget.tabs.indexed.map((tab) {
                return GestureDetector(
                  onTap: () {
                    _active = tab.$1;
                    widget.onTabChange(_active);
                    if (_tabKeys[_active].currentContext != null) {
                      _updateActiveLine(_tabKeys[_active].currentContext!);
                    }
                    setState(() {});
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
                    child: Text(
                      tab.$2,
                      key: _tabKeys[tab.$1],
                      style: Theme.of(context).textTheme.titleMedium!.copyWith(
                        color: tab.$1 == _active && _tabFocused ? color : Colors.grey,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            if (_lineWidth > 0)
              AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeOut,
                width: _tabFocused ? _lineWidth : _lineWidth * 0.6,
                height: 2,
                margin: EdgeInsets.only(
                    left: _tabFocused ? _lineOffset : _lineOffset + _lineWidth * 0.2),
                decoration: BoxDecoration(
                  color: _tabFocused ? color : Colors.grey,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(2),
                    topRight: Radius.circular(2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
class _StaggeredEntrance extends StatelessWidget {
  final Widget child;
  final int index;
  final bool reduceMotion;

  const _StaggeredEntrance({
    required this.child,
    required this.index,
    this.reduceMotion = false,
  });

  @override
  Widget build(BuildContext context) {
    if (reduceMotion) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 600 + (index * 50).clamp(0, 400)),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 20 * (1.0 - value)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
