import 'playlist_service.dart';

/// ─────────────────────────────────────────────────────────────────────────────
///  CHANNEL CLASSIFIER — one source of truth for "is this a sport channel?"
///
///  The dashboard, the Sport header, the home tab and the TV UI all used to
///  carry their own copy of the same keyword list. That list matched on `bein`,
///  which is a *network*, not a genre: beIN Movies, beIN Drama, beIN Series,
///  beIN Gourmet and beIN Fatafeat all landed in the Sport tab, while every
///  real sport channel sat in the Sport tab too. Worse, because the Sport tab
///  filters channels *out* of Live TV, those nine channels vanished from their
///  proper tabs.
///
///  The rules below fix that by looking at the group first:
///
///    1. `type` wins (the admin portal can set 'sport' / 'movie' explicitly).
///    2. A sport group ("Sports", "Sport", "Spor", "SSC Sports"…) → sport.
///    3. A clearly different group (Movies, News, Cooking, …) → NOT sport,
///       whatever the channel is called. This is what keeps beIN Movies out.
///    4. Only for unlabelled/unknown groups do we fall back to a channel-name
///       match, and that match requires a full sport brand ("bein sports",
///       "sky sports", "alkass"…), never a bare "bein".
/// ─────────────────────────────────────────────────────────────────────────────
class ChannelClassifier {
  ChannelClassifier._();

  /// Groups that *are* sport. Matches "Sports", "Sport", "Spor", "eSports",
  /// plus the Arabic/Kurdish words so a translated group still works.
  static final RegExp _sportGroup = RegExp(
    r'(^|\W)(sports?|spor|esports?|athletic|athletics)($|\W)|رياضة|وەرزش|werzi',
  );

  /// Groups that are definitely something else. Checked after [_sportGroup],
  /// so "SSC Sports" still counts as sport while "Bein Movies" does not.
  static final RegExp _otherGroup = RegExp(
    r'(^|\W)(news|entertainment|movies?|films?|cinema|vod|series|kids|children|'
    r'religion|religious|music|documentar\w*|docs?|cooking|food|education\w*|'
    r'culture|culturel|general)($|\W)|أفلام|فیلم|هەواڵ',
  );

  /// Full sport brands only — deliberately NOT a bare "bein".
  static final RegExp _sportName = RegExp(
    r'(^|\W)(sports?|spor|espn|ssc|eurosports?|euro\s?sports?|alkass|'
    r'bein\s?sports?|ad\s?sports?|dubai\s?sports?|dubai\s?racing|'
    r'sky\s?sports?|tnt\s?sports?|nova\s?sports?|ziggo\s?sports?|'
    r'kora|ufc|fight\s?box|motogp|formula\s?1|f1)($|\W)',
  );

  /// Movie keywords, used only when `type` is unknown (legacy rows written
  /// before the catalogue started tagging every row).
  static const List<String> _movieKeywords = [
    'vod', 'box office', 'uhd', '4k', 'action', 'comedy', 'horror', 'drama',
    'thriller', 'animation', 'documentary',
  ];

  static bool isSportChannel(Channel c) {
    if (c.type == 'sport') return true;
    // Bundled catalogue rows are explicitly typed — the name heuristics must
    // never pull a film into the Sport tab ("Bloodsport", "Being John
    // Malkovich").
    if (c.type == 'movie') return false;

    final g = c.group.toLowerCase().trim();
    if (_sportGroup.hasMatch(g)) return true;
    if (_otherGroup.hasMatch(g)) return false;

    return _sportName.hasMatch(c.name.toLowerCase());
  }

  static bool isMovieChannel(Channel c) {
    // Priority 1: explicit type, set by the admin portal or the catalogue.
    if (c.type == 'movie') return true;
    if (c.type == 'live') return false;

    final g = c.group.toLowerCase();
    final n = c.name.toLowerCase();

    // Anything that explicitly marks itself as a live stream.
    if (g.contains('live tv') || g == 'live' || n.contains(' (live)')) return false;

    // A TV channel category is not VOD unless it says movie/cinema.
    if (g.contains('tv') && !g.contains('movie') && !g.contains('cinema')) return false;

    if (g == 'movies' || g == 'vod' || g == 'cinema' || g == 'films') return true;

    // Name heuristics last, so a channel called "AVA Movies" stays live.
    return _movieKeywords.any(n.contains) || g.contains('movie') || g.contains('film');
  }

  /// How long a freshly added channel keeps its NEW badge.
  static const Duration newWindow = Duration(days: 14);

  /// Groups that are "news". Matched against the group name only, because the
  /// catalogue calls this section plain `News` while the Arabic and Kurdish
  /// builds of a playlist may spell it their own way.
  static final RegExp _newsGroup = RegExp(
    r'(^|\W)(news\w*|noticias|nachrichten|haberler?)($|\W)|أخبار|الاخبار|هەواڵ|نووێژ',
  );

  /// True when [group] is a news category.
  static bool isNewsGroup(String group) => _newsGroup.hasMatch(group.toLowerCase().trim());

  /// Sorts group names so the news categories sit at the top of the page.
  ///
  /// The owner asked for news first; everything else keeps the order it
  /// already had, so this is the only rule the dashboard has to know about.
  /// Being stable, it only ever lifts news — it never reshuffles the rest.
  static List<String> newsFirst(List<String> groups) {
    final news = groups.where(isNewsGroup).toList();
    if (news.isEmpty) return groups;
    return [...news, ...groups.where((g) => !isNewsGroup(g))];
  }

  /// True when [c] was added recently enough to be surfaced at the top of the
  /// home page. Bundled catalogue rows carry `addedAt == 0`, so they are never
  /// "new" — only channels the owner actually published are.
  static bool isNewChannel(Channel c, {DateTime? now}) {
    if (c.addedAt <= 0) return false;
    final current = now ?? DateTime.now();
    final added = DateTime.fromMillisecondsSinceEpoch(c.addedAt);
    return current.difference(added) <= newWindow && !added.isAfter(current.add(newWindow));
  }
}
