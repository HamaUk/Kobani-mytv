import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'local_catalogue.dart';
import '../services/optic_player.dart';

class Channel {
  final String pbId;
  final String name;
  final String url;
  final String group;
  final String? logo;
  final String? backdrop;
  final String? subtitleUrl;
  final String? description;
  final String type; // 'live', 'movie' or 'sport'
  final bool featured;
  final int order;
  final int featuredOrder;

  /// Epoch millis when the owner published this channel. `0` for rows that ship
  /// inside the APK, which is what makes "NEW" only mean genuinely new
  /// additions. See [ChannelClassifier.isNewChannel].
  final int addedAt;
  final String? userAgent;
  final String? url2;
  final String? url2Name;
  final String? url3;
  final String? url3Name;
  final String? drmScheme;
  final String? drmLicense;
  final String? referer;
  final String? url2DrmScheme;
  final String? url2DrmLicense;
  final String? url2Referer;
  final String? url2UserAgent;
  final String? url3DrmScheme;
  final String? url3DrmLicense;
  final String? url3Referer;
  final String? url3UserAgent;

  Channel({
    this.pbId = '',
    required this.name,
    required this.url,
    this.group = 'General',
    this.logo,
    this.backdrop,
    this.subtitleUrl,
    this.description,
    this.type = 'live',
    this.featured = false,
    this.order = 999999,
    this.featuredOrder = 999999,
    this.addedAt = 0,
    this.userAgent,
    this.url2,
    this.url2Name,
    this.url3,
    this.url3Name,
    this.drmScheme,
    this.drmLicense,
    this.referer,
    this.url2DrmScheme,
    this.url2DrmLicense,
    this.url2Referer,
    this.url2UserAgent,
    this.url3DrmScheme,
    this.url3DrmLicense,
    this.url3Referer,
    this.url3UserAgent,
  });

  // Bug 9 note: These are intentional pass-through stubs.
  // Real URL decryption is handled by NativeExoPlayer.kt (decryptUrl method)
  // at the native layer just before ExoPlayer opens the stream.
  // Having these as no-ops in Dart avoids double-decryption.
  static String decrypt(String b64Text) => b64Text;
  static String encrypt(String plainText) => plainText;

  static int _parseInt(dynamic value, [int defaultValue = 999999]) {
    if (value == null) return defaultValue;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value) ?? defaultValue;
    return defaultValue;
  }

  static bool _parseBool(dynamic value) {
    if (value == null) return false;
    if (value is bool) return value;
    if (value is String) return value.toLowerCase() == 'true' || value == '1';
    if (value is num) return value == 1;
    return false;
  }

  factory Channel.fromMap(Map<dynamic, dynamic> map) {
    return Channel(
      pbId: map['id']?.toString() ?? map['pbId']?.toString() ?? '',
      name: map['name'] ?? 'Unknown',
      url: decrypt(map['url']?.toString() ?? ''),
      group: map['group'] ?? map['category'] ?? 'General',
      logo: map['logo'] ?? map['icon_url'],
      backdrop: map['backdrop'] as String?,
      subtitleUrl: map['subtitleUrl'] as String?,
      description: map['description'] as String?,
      type: map['type'] as String? ?? 'live',
      featured: _parseBool(map['featured']),
      order: _parseInt(map['order']),
      featuredOrder: _parseInt(map['featured_order']),
      addedAt: _parseInt(map['addedAt'] ?? map['added_at'], 0),
      userAgent: map['userAgent'] as String? ?? map['user_agent'] as String?,
      url2: map['url2'] != null ? decrypt(map['url2'] as String) : null,
      url2Name: map['url2Name'] as String?,
      url3: map['url3'] != null ? decrypt(map['url3'] as String) : null,
      url3Name: map['url3Name'] as String?,
      drmScheme: map['drmScheme'] as String?,
      drmLicense: map['drmLicense'] as String?,
      referer: map['referer'] as String?,
      url2DrmScheme: map['url2DrmScheme'] as String?,
      url2DrmLicense: map['url2DrmLicense'] as String?,
      url2Referer: map['url2Referer'] as String?,
      url2UserAgent: map['url2UserAgent'] as String?,
      url3DrmScheme: map['url3DrmScheme'] as String?,
      url3DrmLicense: map['url3DrmLicense'] as String?,
      url3Referer: map['url3Referer'] as String?,
      url3UserAgent: map['url3UserAgent'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
    'pbId': pbId,
    'name': name,
    'url': url,
    'group': group,
    'logo': logo,
    'backdrop': backdrop,
    'subtitleUrl': subtitleUrl,
    'description': description,
    'type': type,
    'featured': featured,
    'order': order,
    'featured_order': featuredOrder,
    'addedAt': addedAt,
    'userAgent': userAgent,
    'url2': url2,
    'url2Name': url2Name,
    'url3': url3,
    'url3Name': url3Name,
    'drmScheme': drmScheme,
    'drmLicense': drmLicense,
    'referer': referer,
    'url2DrmScheme': url2DrmScheme,
    'url2DrmLicense': url2DrmLicense,
    'url2Referer': url2Referer,
    'url2UserAgent': url2UserAgent,
    'url3DrmScheme': url3DrmScheme,
    'url3DrmLicense': url3DrmLicense,
    'url3Referer': url3Referer,
    'url3UserAgent': url3UserAgent,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Channel && name == other.name && url == other.url;

  @override
  int get hashCode => Object.hash(name, url);
}

/// Kept for callers that just want "the channel list, now" (deep links,
/// notifications). It used to read the SharedPreferences cache that the
/// Local store stream populated; with a bundled catalogue the snapshot *is* the
/// cache, so this simply returns the local data.
Future<List<Channel>> loadCachedChannels() => LocalCatalogue.instance.all();

// ─────────────────────────────────────────────────────────────────────────────
//  BUNDLED CATALOGUE
//
//  The channel + movie list now comes from the assets shipped inside the APK
//  (see local_catalogue.dart). No backend, no login, no network.
//
//  The old implementation streamed /api/kobani-init and subscribed to the
//  `managedPlaylist` collection in realtime. That is all gone: the catalogue is
//  a static snapshot, so a plain FutureProvider is enough and the dashboard can
//  never hang on a network call.
// ─────────────────────────────────────────────────────────────────────────────
final channelsProvider = FutureProvider<List<Channel>>((ref) async {
  // Live channels first, then the movie rows — the dashboard splits them by
  // `type`, so a single flat list is what it expects.
  return LocalCatalogue.instance.all();
});

class ChannelGroup {
  final String key;
  final String name;
  final int order;

  ChannelGroup({
    required this.key,
    required this.name,
    this.order = 999999,
  });

  factory ChannelGroup.fromMap(String key, Map<dynamic, dynamic> map) {
    int parsedOrder = 999999;
    final orderVal = map['order'];
    if (orderVal is int) parsedOrder = orderVal;
    else if (orderVal is double) parsedOrder = orderVal.toInt();
    else if (orderVal is String) parsedOrder = int.tryParse(orderVal) ?? 999999;

    return ChannelGroup(
      key: key,
      name: map['name'] ?? 'Unknown',
      order: parsedOrder,
    );
  }
}

/// The group list is derived from the bundled catalogue itself: every distinct
/// `group` value becomes a [ChannelGroup], ordered by how many entries it has
/// (biggest first) so the meaty categories lead. Live groups come before movie
/// groups because the live rows are first in the catalogue list.
final groupsProvider = FutureProvider<List<ChannelGroup>>((ref) async {
  final channels = await ref.watch(channelsProvider.future);
  final counts = <String, int>{};
  for (final c in channels) {
    counts[c.group] = (counts[c.group] ?? 0) + 1;
  }
  final names = counts.keys.toList()
    ..sort((a, b) {
      final byCount = counts[b]!.compareTo(counts[a]!);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  return [
    for (var i = 0; i < names.length; i++)
      ChannelGroup(key: names[i], name: names[i], order: i),
  ];
});


// ExoPlayer-backed player provider (replaces the former media_kit/mpv provider)
final playerProvider = Provider<OpticPlayer>((ref) {
  final player = OpticPlayer();
  ref.onDispose(() => player.dispose());
  return player;
});

