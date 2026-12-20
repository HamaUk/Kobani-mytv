import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `startWith` on Stream comes from rxdart — getDashboardDataStream uses it.
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

final analyticsServiceProvider = Provider((ref) => AnalyticsService());

class AnalyticsService {
  String? _userId;
  late String _sessionId;
  bool _appOpenTracked = false;

  AnalyticsService() {
    _sessionId = _generateId();
    _initUserId();
  }

  String _generateId() {
    return DateTime.now().millisecondsSinceEpoch.toString() + '_' + Random().nextInt(100000).toString();
  }

  Future<void> _initUserId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _userId = prefs.getString('analytics_user_id');
      if (_userId == null) {
        _userId = _generateId();
        await prefs.setString('analytics_user_id', _userId!);
      }
    } catch (e) {
      debugPrint('Analytics init error: $e');
      _userId = _generateId();
    }
  }

  Future<void> trackAppOpen() async {
    if (_appOpenTracked) return; // Only track once per session
    _appOpenTracked = true;
    await _postEvent('app_open');
  }

  Future<void> trackChannelStart(String channelId, String channelName) async {
    await _postEvent('channel_start', channelId: channelId, channelName: channelName);
  }

  Future<void> trackChannelStop(String channelId, String channelName) async {
    await _postEvent('channel_stop', channelId: channelId, channelName: channelName);
  }

  /// ─────────────────────────────────────────────────────────────────────────
  ///  Events are kept on the device.
  ///
  ///  They used to be POSTed to a PocketBase `analytics_events` collection.
  ///  That backend is gone, so the counters are accumulated locally instead —
  ///  same numbers, no network round trip and no server to pay for.
  /// ─────────────────────────────────────────────────────────────────────────
  Future<void> _postEvent(String eventType, {String? channelId, String? channelName}) async {
    try {
      if (_userId == null) await _initUserId();

      final prefs = await SharedPreferences.getInstance();
      final events = _readEvents(prefs);

      events.add({
        'user_id': _userId ?? '',
        'session_id': _sessionId,
        'event_type': eventType,
        'channel_id': channelId ?? '',
        'channel_name': channelName ?? '',
        'created': DateTime.now().toUtc().toIso8601String().replaceFirst('T', ' '),
      });

      // Keep the newest 2000 events so the dashboard stays responsive.
      if (events.length > _maxEvents) {
        events.removeRange(0, events.length - _maxEvents);
      }

      await prefs.setString(_kEventsKey, _encode(events));
    } catch (e) {
      debugPrint('Failed to store analytics event: $e');
    }
  }

  static const String _kEventsKey = 'analytics_events_local';
  static const int _maxEvents = 2000;

  List<Map<String, dynamic>> _readEvents(SharedPreferences prefs) {
    final raw = prefs.getString(_kEventsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (e) {
      debugPrint('Analytics cache unreadable, starting fresh: $e');
    }
    return [];
  }

  String _encode(List<Map<String, dynamic>> events) => jsonEncode(events);

  Stream<AnalyticsDashboardData> getDashboardDataStream() {
    return Stream.periodic(const Duration(seconds: 10))
        .startWith(0)
        .asyncMap((_) => _fetchDashboardData());
  }

  Future<AnalyticsDashboardData> _fetchDashboardData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final records = _readEvents(prefs);

      // Get start of today (UTC)
      final now = DateTime.now().toUtc();
      final startOfDay =
          DateTime.utc(now.year, now.month, now.day).toIso8601String().replaceFirst('T', ' ');

      final uniqueUsers = <String>{};
      final uniqueSessions = <String>{};
      int channelStarts = 0;

      // 4-Hour buckets: 0, 1, 2, 3, 4, 5 (for 00-04, 04-08, ...)
      final fourHourBuckets = <int, Set<String>>{0: {}, 1: {}, 2: {}, 3: {}, 4: {}, 5: {}};
      final channelCounts = <String, int>{};

      for (final r in records) {
        final createdStr = (r['created'] ?? '') as String;
        if (createdStr.isEmpty) continue;

        final dtUtc = DateTime.tryParse(createdStr)?.toUtc();
        if (dtUtc == null) continue;

        // Today's tiles only count today's events.
        if (createdStr.compareTo(startOfDay) < 0) continue;

        final userId = (r['user_id'] ?? '') as String;
        final sessionId = (r['session_id'] ?? '') as String;
        final type = (r['event_type'] ?? '') as String;
        final chName = (r['channel_name'] ?? '') as String;

        final dt = dtUtc.toLocal();
        if (userId.isNotEmpty) {
          final bucket = dt.hour ~/ 4;
          if (bucket >= 0 && bucket <= 5) {
            fourHourBuckets[bucket]!.add(userId);
          }
        }

        if (userId.isNotEmpty) uniqueUsers.add(userId);
        if (sessionId.isNotEmpty) uniqueSessions.add(sessionId);

        if (type == 'channel_start') {
          channelStarts++;
          if (chName.isNotEmpty) {
            channelCounts[chName] = (channelCounts[chName] ?? 0) + 1;
          }
        }
      }

      final bucketCounts = <String, int>{
        '00-04': fourHourBuckets[0]!.length,
        '04-08': fourHourBuckets[1]!.length,
        '08-12': fourHourBuckets[2]!.length,
        '12-16': fourHourBuckets[3]!.length,
        '16-20': fourHourBuckets[4]!.length,
        '20-24': fourHourBuckets[5]!.length,
      };

      final topChannels = channelCounts.entries.map((e) => {
        'name': e.key,
        'total': e.value,
      }).toList();

      topChannels.sort((a, b) => (b['total'] as int).compareTo(a['total'] as int));

      // With no backend there is no all-time view, so the local window is the
      // only source: "all time" falls back to today's numbers.
      return AnalyticsDashboardData(
        uniqueUsers: uniqueUsers.length,
        totalSessions: uniqueSessions.length,
        channelViews: channelStarts,
        allTimeUniqueUsers: uniqueUsers.length,
        allTimeTotalSessions: uniqueSessions.length,
        allTimeChannelViews: channelStarts,
        usersBy4Hour: bucketCounts,
        topChannels: topChannels.take(5).toList(),
      );
    } catch (e) {
      debugPrint('Error fetching dashboard data: $e');
      return AnalyticsDashboardData.empty();
    }
  }
}

class AnalyticsDashboardData {
  final int uniqueUsers;
  final int totalSessions;
  final int channelViews;
  final int allTimeUniqueUsers;
  final int allTimeTotalSessions;
  final int allTimeChannelViews;
  final Map<String, int> usersBy4Hour;
  final List<Map<String, dynamic>> topChannels;

  AnalyticsDashboardData({
    required this.uniqueUsers,
    required this.totalSessions,
    required this.channelViews,
    required this.allTimeUniqueUsers,
    required this.allTimeTotalSessions,
    required this.allTimeChannelViews,
    required this.usersBy4Hour,
    required this.topChannels,
  });

  factory AnalyticsDashboardData.empty() => AnalyticsDashboardData(
    uniqueUsers: 0,
    totalSessions: 0,
    channelViews: 0,
    allTimeUniqueUsers: 0,
    allTimeTotalSessions: 0,
    allTimeChannelViews: 0,
    usersBy4Hour: {'00-04': 0, '04-08': 0, '08-12': 0, '12-16': 0, '16-20': 0, '20-24': 0},
    topChannels: [],
  );
}
