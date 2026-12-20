import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:rxdart/rxdart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'notification_service.dart';

/// ─────────────────────────────────────────────────────────────────────────────
///  LOCAL DATA STORE
///
///  Local-only replacement for the old remote-backed data layer. Every
///  collection used to be a remote PocketBase table; the app is now local-only,
///  so the same read/write surface is backed by SharedPreferences as JSON.
///
///  The public shape is unchanged — `ref(path)`, `push()`, `child()`, `get()`,
///  `set()`, `update()`, `remove()` and the `onValue` stream — so the admin
///  tabs and the dashboard keep working without touching their call sites.
///
///  Paths are kept in the same "sync/global/<something>" form the admin tabs
///  already use, which also keeps the collection mapping readable:
///
///    sync/global/managedPlaylist/chan1  → collection `managedPlaylist`, id `chan1`
///    sync/global/channelGroups          → collection `channelGroups`, whole map
///    sync/global/announcements         → collection `announcements`, single record
///    sync/global/updateManager         → collection `updateManager`, single record
/// ─────────────────────────────────────────────────────────────────────────────
class LocalDatabase {
  static final LocalDatabase instance = LocalDatabase();

  LocalDatabase();

  DatabaseReference ref(String path) => DatabaseReference(path);

  /// Re-emits every listener on [targetPath] and on each of its ancestors.
  ///
  /// Ancestors matter: the tabs write through a child path
  /// (`sync/global/channelGroups/<id>`) but subscribe to the collection itself
  /// (`sync/global/channelGroups`). Notifying only the exact path would leave
  /// the list on screen stale after an add, delete or reorder.
  Future<void> notify(String targetPath) async {
    for (final p in _notifyTargets(targetPath)) {
      final controller = DatabaseReference._streamCache[p];
      if (controller == null || controller.isClosed) continue;
      final snap = await ref(p).get();
      if (!controller.isClosed) controller.add(DatabaseEvent(snap));
    }
  }

  /// `a/b/c` → `a/b/c`, `a/b`, `a`
  static List<String> _withAncestors(String path) {
    final out = <String>[path];
    var current = path;
    while (true) {
      final idx = current.lastIndexOf('/');
      if (idx <= 0) break;
      current = current.substring(0, idx);
      out.add(current);
    }
    return out;
  }

  /// Listener paths a write to [path] has to wake.
  ///
  /// Two shapes exist for the same record:
  ///   the admin panel writes  `sync/global/announcement`         (collection)
  ///   the dashboard listens to `sync/global/announcement/globalannounce1`
  /// The record id for that collection path is fixed, so the record-level path
  /// is added here; otherwise the announcement ticker would never refresh.
  static List<String> _notifyTargets(String path) {
    final targets = <String>{..._withAncestors(path)};
    for (final p in targets.toList()) {
      final id = DatabaseReference(p)._recordId;
      if (id != null && !p.endsWith('/$id')) targets.add('$p/$id');
    }
    return targets.toList();
  }

  // ── Storage ──────────────────────────────────────────────────────────────

  static const String _kPrefix = 'localdb_';

  /// Loads the JSON map for [collection] from prefs.
  static Future<Map<String, dynamic>> _readCollection(String collection) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_kPrefix$collection');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (e) {
      debugPrint('Local store unreadable for $collection, starting fresh: $e');
    }
    return {};
  }

  /// Persists [collection] back to prefs.
  static Future<void> _writeCollection(String collection, Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_kPrefix$collection', jsonEncode(data));
  }
}

class DataSnapshot {
  final String? key;
  final dynamic value;
  DataSnapshot(this.key, this.value);
  bool get exists => value != null;
}

class DatabaseEvent {
  final DataSnapshot snapshot;
  DatabaseEvent(this.snapshot);
}

class DatabaseReference {
  final String path;
  DatabaseReference(this.path);

  DatabaseReference child(String pathStr) {
    if (pathStr.startsWith('/')) pathStr = pathStr.substring(1);
    return DatabaseReference('$path/$pathStr');
  }

  /// A fresh 15-char record id, matching the ids the tabs already
  /// expect when they write new rows.
  DatabaseReference push() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rnd = DateTime.now().microsecondsSinceEpoch;
    final id = String.fromCharCodes(
      Iterable.generate(15, (i) => chars.codeUnitAt((rnd + i * 7) % chars.length)),
    );
    return DatabaseReference('$path/$id');
  }

  String get key => path.split('/').last;

  /// Maps the path onto the collection name the admin tabs use.
  String get _collectionName {
    if (path.contains('managedPlaylist')) return 'managedPlaylist';
    if (path.contains('channelGroups')) return 'channelGroups';
    if (path.contains('loginCodes')) return 'loginCodes';
    if (path.contains('announcement')) return 'announcements';
    if (path.contains('notifications/broadcast')) return 'broadcasts';
    if (path.contains('notifications/history')) return 'broadcasts';
    if (path.contains('updateManager')) return 'updateManager';
    if (path.contains('activeSessions')) return 'activeSessions';
    if (path.contains('liveViewers') || path.contains('live_viewers')) return 'liveViewers';
    if (path.contains('analytics/views/total')) return 'analytics_views_total';
    if (path.contains('analytics/views/daily')) return 'analytics_views_daily';
    if (path.contains('analytics/channel_views')) return 'analytics_channel_views';
    if (path.contains('watchParties')) return 'watchParties';
    if (path.contains('watchPartyMessages')) return 'watchPartyMessages';
    return 'unknown';
  }

  /// The record id embedded in the path, or null when the path addresses the
  /// whole collection (e.g. `sync/global/channelGroups`).
  String? get _recordId {
    if (path.contains('updateManager')) return 'globalupdate123';
    if (path.endsWith('notifications/broadcast')) return 'globalbroadcast';
    if (path.contains('announcement')) return 'globalannounce1';

    final parts = path.split('/');
    if (parts.length > 3) return parts.last;
    return null;
  }

  Future<DataSnapshot> get() async {
    final col = _collectionName;
    final id = _recordId;

    try {
      final all = await LocalDatabase._readCollection(col);
      if (id != null) {
        final record = all[id];
        return DataSnapshot(id, record);
      }
      return DataSnapshot(key, all.isEmpty ? null : all);
    } catch (_) {
      return DataSnapshot(key, null);
    }
  }

  // Cached by path so a rebuild does not create a new stream every time.
  //
  // A BehaviorSubject (not a plain StreamController) is required: several
  // widgets — the overview, channels, movies and publish tabs — subscribe to
  // the same path at once, and a single-subscription stream would throw on the
  // second listener. It also replays the latest value, so a tab that is opened
  // later renders immediately instead of waiting for the next write.
  static final Map<String, BehaviorSubject<DatabaseEvent>> _streamCache = {};

  Stream<DatabaseEvent> get onValue {
    if (_streamCache.containsKey(path)) {
      return _streamCache[path]!.stream;
    }

    final controller = BehaviorSubject<DatabaseEvent>();

    void fetchAndEmit() async {
      final snap = await get();
      if (!controller.isClosed) {
        controller.add(DatabaseEvent(snap));
      }
    }

    // Always emit the current value immediately so listeners render at once.
    fetchAndEmit();

    _streamCache[path] = controller;

    controller.onCancel = () {
      if (!controller.hasListener) {
        controller.close();
        _streamCache.remove(path);
      }
    };

    return controller.stream;
  }

  /// Writes [value] as the record (creating it when absent).
  Future<void> set(dynamic value) async {
    final col = _collectionName;
    final id = _recordId;

    final all = await LocalDatabase._readCollection(col);
    if (id != null) {
      if (value == null) {
        all.remove(id);
      } else {
        all[id] = _merge(all[id], value);
      }
    } else if (value is Map) {
      value.forEach((k, v) {
        if (v == null) {
          all.remove(k.toString());
        } else {
          all[k.toString()] = _merge(all[k.toString()], v);
        }
      });
    }

    await LocalDatabase._writeCollection(col, all);
    await LocalDatabase.instance.notify(path);
    NotificationService().sendSilentRefreshPulse(col);
  }

  /// Applies [value] onto the existing record, keeping untouched fields.
  Future<void> update(Map<String, dynamic> value) async {
    final col = _collectionName;
    final id = _recordId;

    final all = await LocalDatabase._readCollection(col);
    if (id != null) {
      all[id] = _merge(all[id], value);
    } else {
      final grouped = <String, Map<String, dynamic>>{};
      final direct = <String, dynamic>{};

      for (final entry in value.entries) {
        if (entry.key.contains('/')) {
          final slashIdx = entry.key.indexOf('/');
          final recId = entry.key.substring(0, slashIdx);
          final field = entry.key.substring(slashIdx + 1);
          grouped.putIfAbsent(recId, () => <String, dynamic>{});
          grouped[recId]![field] = entry.value;
        } else {
          direct[entry.key] = entry.value;
        }
      }

      grouped.forEach((recId, fields) {
        all[recId] = _merge(all[recId], fields);
      });

      direct.forEach((field, v) {
        final map = _asMap(all[key]);
        if (v == null) {
          map.remove(field);
        } else {
          map[field] = v;
        }
        all[key] = map;
      });
    }

    await LocalDatabase._writeCollection(col, all);
    await LocalDatabase.instance.notify(path);
    NotificationService().sendSilentRefreshPulse(col);
  }

  Future<void> remove() async {
    final col = _collectionName;
    final id = _recordId;

    final all = await LocalDatabase._readCollection(col);
    if (id != null) {
      all.remove(id);
    } else {
      all.remove(key);
    }

    await LocalDatabase._writeCollection(col, all);
    await LocalDatabase.instance.notify(path);
    NotificationService().sendSilentRefreshPulse(col);
  }

  // ── Helpers ──────────────────────────────────────────────────────────────

  /// Merges [patch] over the stored record, dropping null fields.
  static Map<String, dynamic> _merge(dynamic existing, dynamic patch) {
    final base = _asMap(existing);
    if (patch is! Map) return Map<String, dynamic>.from(base);
    patch.forEach((k, v) {
      final key = k.toString();
      if (v == null) {
        base.remove(key);
      } else {
        base[key] = v;
      }
    });
    return base;
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }
}