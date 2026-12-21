import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'local_database.dart';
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
const _kPublishedPath = 'sync/global/managedPlaylist';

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
  /// Channels the owner published from the admin portal (stored in the local
  /// store under `sync/global/managedPlaylist`) are merged in front of the
  /// bundled rows. The admin panel already writes them; before this they were
  /// saved but never shown, which is why a freshly added channel was invisible.
  Future<List<Channel>> all() async {
    final live = await channels();
    final vod = await movies();
    final published = await _published();
    return [...published, ...live, ...vod];
  }

  /// Admin-published channels, newest first.
  ///
  /// Read on every [all] call so a channel added in the admin portal shows up
  /// as soon as the dashboard invalidates `channelsProvider` — the catalogue
  /// cache below only covers the bundled assets, which cannot change at
  /// runtime.
  Future<List<Channel>> _published() async {
    try {
      final snap = await LocalDatabase.instance.ref(_kPublishedPath).get();
      final raw = snap.value;
      if (raw is! Map) return const [];

      final out = <Channel>[];
      for (final entry in raw.entries) {
        if (entry.value is! Map) continue;
        final map = Map<String, dynamic>.from(entry.value as Map);
        final channel = Channel.fromMap(map);
        if (channel.url.trim().isEmpty) continue;
        // Records written before `addedAt` existed fall back to nothing, so a
        // legacy row is never badged NEW just because it was migrated.
        out.add(channel);
      }

      out.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      return out;
    } catch (e) {
      debugPrint('LocalCatalogue: could not read published channels: $e');
      return const [];
    }
  }

  /// Drop the in-memory cache (used by the refresh paths).
  void invalidate() {
    _channels = null;
    _movies = null;
  }
}
