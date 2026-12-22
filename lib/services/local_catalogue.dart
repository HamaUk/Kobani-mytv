import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'rtdb.dart';
import 'playlist_service.dart';

/// ─────────────────────────────────────────────────────────────────────────────
///  LOCAL CATALOGUE  —  bundled, offline, no login, no PocketBase
///
///  Reads two gzipped JSON snapshots shipped as Flutter assets:
///
///    assets/catalogue/mytv_channels.dat   368 live channels
///    assets/catalogue/mytv_movies.dat     12,811 VOD rows
///
///  Both are arrays of flat objects with single-letter keys:
///
///    i = id            n = name           u = stream url
///    g = group         m = image/poster   p = plot
///    r = rating        y = year
///
///  The assets are intentionally gzip-compressed. They are named `.dat` (not
///  `.gz`) because aapt2 transparently un-gzips assets whose name ends in `.gz`,
///  which would inflate the APK by roughly 8 MB.
///
///  Everything below runs purely from the APK — no network, no credentials.
/// ─────────────────────────────────────────────────────────────────────────────

const _kChannelsAsset = 'assets/catalogue/mytv_channels.dat';
const _kMoviesAsset = 'assets/catalogue/mytv_movies.dat';

/// Where the admin portal stores channels the owner publishes.
const _kPublishedPath = Rtdb.playlistPath;

/// Decode the gzip bytes into a JSON list. Works on Android/iOS/desktop.
List<dynamic> _decodeGzipJson(ByteData data) {
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  final text = utf8.decode(gzip.decode(bytes));
  final decoded = jsonDecode(text);
  return decoded is List ? decoded : const [];
}

/// Map one MyTV row onto the app's [Channel] model.
///
/// `type` is set explicitly so the dashboard's heuristics
/// ([_isMovieChannel] in dashboard_screen.dart) never have to guess: live rows
/// become 'live', movie rows become 'movie'. This keeps a channel that happens
/// to be called "Action TV" out of the movies tab, and a film out of Live TV.
Channel _channelFromRow(dynamic raw, {required bool isMovie}) {
  final m = raw is Map ? raw : const {};
  final id = m['i']?.toString() ?? '';
  final name = (m['n']?.toString() ?? '').trim();
  final url = (m['u']?.toString() ?? '').trim();
  final group = (m['g']?.toString() ?? '').trim();
  final image = (m['m']?.toString() ?? '').trim();
  final plot = (m['p']?.toString() ?? '').trim();
  final rating = (m['r']?.toString() ?? '').trim();
  final year = (m['y']?.toString() ?? '').trim();

  // Pack rating + year into the description so the detail sheet has something
  // useful to show without adding new fields to Channel.
  final meta = <String>[
    if (year.isNotEmpty) year,
    if (rating.isNotEmpty) '★ $rating',
  ].join('  ·  ');
  final description = [
    if (meta.isNotEmpty) meta,
    if (plot.isNotEmpty) plot,
  ].join('\n');

  return Channel(
    pbId: id,
    name: name.isEmpty ? 'Unknown' : name,
    url: url,
    group: group.isEmpty ? (isMovie ? 'Movies' : 'General') : group,
    logo: image.isEmpty ? null : image,
    description: description.isEmpty ? null : description,
    type: isMovie ? 'movie' : 'live',
  );
}

class LocalCatalogue {
  LocalCatalogue._();
  static final LocalCatalogue instance = LocalCatalogue._();

  List<Channel>? _channels;
  List<Channel>? _movies;

  /// Live TV rows. Rows with an empty stream URL are dropped — they would be
  /// dead tiles in the grid.
  Future<List<Channel>> channels() async {
    final cached = _channels;
    if (cached != null) return cached;

    try {
      final data = await rootBundle.load(_kChannelsAsset);
      final rows = _decodeGzipJson(data);
      final out = <Channel>[];
      for (final row in rows) {
        final c = _channelFromRow(row, isMovie: false);
        if (c.url.isNotEmpty) out.add(c);
      }
      _channels = out;
      debugPrint('LocalCatalogue: ${out.length} live channels');
      return out;
    } catch (e) {
      debugPrint('LocalCatalogue: failed to load channels: $e');
      _channels = const [];
      return const [];
    }
  }

  /// VOD rows.
  Future<List<Channel>> movies() async {
    final cached = _movies;
    if (cached != null) return cached;

    try {
      final data = await rootBundle.load(_kMoviesAsset);
      final rows = _decodeGzipJson(data);
      final out = <Channel>[];
      for (final row in rows) {
        final c = _channelFromRow(row, isMovie: true);
        if (c.url.isNotEmpty) out.add(c);
      }
      _movies = out;
      debugPrint('LocalCatalogue: ${out.length} movies');
      return out;
    } catch (e) {
      debugPrint('LocalCatalogue: failed to load movies: $e');
      _movies = const [];
      return const [];
    }
  }

  /// Both sets in one list — what the dashboard's single channel list wants.
  /// Live channels first so they keep the top of the grid.
  ///
  /// Channels the owner published from the admin portal (Realtime Database node
  /// `sync/global/managedPlaylist`) are merged in front of the bundled rows.
  Future<List<Channel>> all() async {
    final live = await channels();
    final vod = await movies();
    final published = await _published();
    return [...published, ...live, ...vod];
  }

  /// Admin-published channels, newest first.
  ///
  /// The read is bounded: the bundled catalogue must always be able to paint,
  /// even on a cold offline start where the Realtime Database has nothing
  /// cached yet. Records are also pushed to [_publishedCache] whenever the node
  /// changes, so the next [all] call is instant and a live edit from the admin
  /// panel shows up on the next `channelsProvider` refresh without a network
  /// round trip.
  Future<List<Channel>> _published() async {
    _watchPublished();
    try {
      final snap = await Rtdb.instance.ref(_kPublishedPath).get().timeout(
            const Duration(seconds: 5),
            onTimeout: () => const RtdbSnapshot(null, null),
          );
      final parsed = _parsePublished(snap.value);
      if (parsed.isNotEmpty || snap.exists) _publishedCache = parsed;
      return _publishedCache;
    } catch (e) {
      debugPrint('LocalCatalogue: could not read published channels: $e');
      return _publishedCache;
    }
  }

  /// Last known published rows, kept so a failed or slow read still shows the
  /// channels the owner already published.
  List<Channel> _publishedCache = const [];

  StreamSubscription<RtdbEvent>? _publishedSub;

  /// Subscribes once to the published-playlist node; the Realtime Database
  /// keeps this node synced on disk, so the cache is warm before the next read.
  void _watchPublished() {
    if (_publishedSub != null) return;
    try {
      _publishedSub = Rtdb.instance.ref(_kPublishedPath).onValue.listen((event) {
        _publishedCache = _parsePublished(event.snapshot.value);
      });
    } catch (e) {
      debugPrint('LocalCatalogue: could not watch published channels: $e');
    }
  }

  static List<Channel> _parsePublished(dynamic raw) {
    if (raw is! Map) return const [];

    final out = <Channel>[];
    for (final value in raw.values) {
      if (value is! Map) continue;
      final channel = Channel.fromMap(rtdbMap(value));
      if (channel.url.trim().isEmpty) continue;
      // Records written before `addedAt` existed fall back to nothing, so a
      // legacy row is never badged NEW just because it was migrated.
      out.add(channel);
    }

    out.sort((a, b) => b.addedAt.compareTo(a.addedAt));
    return out;
  }

  /// Drop the in-memory cache (used by the refresh paths).
  void invalidate() {
    _channels = null;
    _movies = null;
  }
}
