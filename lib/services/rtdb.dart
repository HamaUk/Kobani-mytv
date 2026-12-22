import 'dart:async';

import 'package:firebase_database/firebase_database.dart' as fb;
import 'package:flutter/foundation.dart';
import 'package:rxdart/rxdart.dart';

/// ─────────────────────────────────────────────────────────────────────────────
///  RTDB  —  Firebase Realtime Database access layer
///
///  This replaces the old `LocalDatabase` shim (SharedPreferences JSON) with the
///  real Firebase Realtime Database of project `brusk-2a7de`:
///
///    https://brusk-2a7de-default-rtdb.asia-southeast1.firebasedatabase.app
///
///  The public surface is the small, typed one the admin panel and the
///  dashboard already use:
///
///    Rtdb.instance.ref('sync/global/managedPlaylist')
///      .onValue        → Stream<RtdbEvent>  (cached + replayed per path)
///      .get()          → Future<RtdbSnapshot>
///      .set(value) / .update(map) / .remove()
///      .child(key) / .push() / .key / .path
///
///  Three properties matter for the rest of the app:
///
///  1. **Cached value streams.**  `onValue` returns the same stream for the
///     same path, so nested `StreamBuilder`s in the admin tabs do not drop
///     back to `ConnectionState.waiting` on every rebuild. It is backed by a
///     `BehaviorSubject`, which also replays the latest value to a tab that is
///     opened later.
///  2. **Normalised values.**  Firebase hands back `Map<Object?, Object?>` and
///     `List<Object?>`. Every snapshot value is deep-normalised to
///     `Map<String, dynamic>` / `List<dynamic>` before it leaves this file, so
///     the existing `entry.value as Map`, `jsonEncode(...)` and `v['order']`
///     call sites keep working unchanged.
///  3. **Tolerant coercion.**  Values typed by hand in the Firebase console can
///     come back as strings where the code expects numbers or booleans. Use
///     [rtdbMap], [rtdbString], [rtdbInt], [rtdbBool] instead of `as` casts.
///
///  Firebase is initialised off the first-frame path in `main.dart`. Refs and
///  streams created before that finishes are queued and start as soon as
///  [Rtdb.initialize] runs; if Firebase could not start at all, reads return
///  empty values instead of hanging the UI.
/// ─────────────────────────────────────────────────────────────────────────────

/// One point-in-time value read from the database.
class RtdbSnapshot {
  const RtdbSnapshot(this.key, this.value);

  /// Last path segment of the location this snapshot was read from.
  final String? key;

  /// Deep-normalised value (`Map<String, dynamic>`, `List<dynamic>` or scalar),
  /// or `null` when nothing is stored there.
  final dynamic value;

  bool get exists => value != null;
}

/// A `value` event: the snapshot at the moment it changed.
class RtdbEvent {
  const RtdbEvent(this.snapshot);

  final RtdbSnapshot snapshot;
}

class Rtdb {
  Rtdb._();

  static final Rtdb instance = Rtdb._();

  // ── Paths the app uses ────────────────────────────────────────────────────
  static const String playlistPath = 'sync/global/managedPlaylist';
  static const String groupsPath = 'sync/global/channelGroups';
  static const String announcementPath = 'sync/global/announcement';
  static const String announcementRecordPath = 'sync/global/announcement/globalannounce1';
  static const String notifBroadcastPath = 'sync/global/notifications/broadcast';
  static const String notifHistoryPath = 'sync/global/notifications/history';
  static const String updateManagerPath = 'sync/global/updateManager';

  /// Legacy collection names that older FCM "refresh" pulses may still carry.
  static const Map<String, String> collectionPaths = {
    'managedPlaylist': playlistPath,
    'channelGroups': groupsPath,
    'announcement': announcementPath,
    'announcements': announcementPath,
    'updateManager': updateManagerPath,
    'notifications': 'sync/global/notifications',
    'broadcasts': notifBroadcastPath,
  };

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  static final Completer<void> _readyCompleter = Completer<void>();
  static bool _ready = false;
  static bool _persistenceRequested = false;
  static final List<void Function()> _pendingStarts = [];

  /// True once [initialize] succeeded and the database can be used.
  static bool get isReady => _ready;

  /// Completes when startup finished, successfully or not.
  static Future<void> get whenReady => _readyCompleter.future;

  /// Called from `main.dart` right after `Firebase.initializeApp(...)`.
  ///
  /// Enables the on-disk persistence cache (so the last known playlist,
  /// announcement and update record survive an offline cold start) and then
  /// starts any listener that was created before Firebase came up.
  static Future<void> initialize() async {
    if (_ready) return;

    try {
      final db = fb.FirebaseDatabase.instance;
      if (!_persistenceRequested) {
        _persistenceRequested = true;
        try {
          db.setPersistenceEnabled(true);
          db.setPersistenceCacheSizeBytes(10 * 1024 * 1024);
        } catch (e) {
          // Persistence must be enabled before any reference exists; if some
          // code path beat us to it we simply keep the in-memory cache.
          debugPrint('RTDB persistence not enabled: $e');
        }
      }
      _ready = true;
    } catch (e) {
      debugPrint('RTDB unavailable: $e');
      _ready = false;
    }

    if (!_readyCompleter.isCompleted) _readyCompleter.complete();

    final pending = List<void Function()>.from(_pendingStarts);
    _pendingStarts.clear();
    for (final start in pending) {
      try {
        start();
      } catch (e) {
        debugPrint('RTDB pending listener failed: $e');
      }
    }
  }

  /// Called when `Firebase.initializeApp` threw, so waiters stop blocking.
  static void markUnavailable() {
    _ready = false;
    if (!_readyCompleter.isCompleted) _readyCompleter.complete();
  }

  static fb.FirebaseDatabase? get _db {
    if (!_ready) return null;
    try {
      return fb.FirebaseDatabase.instance;
    } catch (_) {
      return null;
    }
  }

  // ── Refs ──────────────────────────────────────────────────────────────────

  RtdbRef ref(String path) => RtdbRef(_normalizePath(path));

  static String _normalizePath(String path) {
    var p = path.trim();
    while (p.startsWith('/')) {
      p = p.substring(1);
    }
    while (p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    return p;
  }

  // ── Cached value streams ──────────────────────────────────────────────────

  static final Map<String, BehaviorSubject<RtdbEvent>> _streams = {};
  static final Map<String, StreamSubscription<fb.DatabaseEvent>> _subs = {};

  static Stream<RtdbEvent> _streamFor(RtdbRef ref) {
    final path = ref.path;
    final cached = _streams[path];
    if (cached != null && !cached.isClosed) return cached.stream;

    final subject = BehaviorSubject<RtdbEvent>();
    _streams[path] = subject;

    void start() {
      final node = ref._node;
      if (node == null) {
        // No database: emit one empty value so the UI stops showing a spinner.
        if (!subject.isClosed) {
          subject.add(RtdbEvent(RtdbSnapshot(_keyOf(path), null)));
        }
        return;
      }
      try {
        // Keep the hot paths cached on disk for offline starts.
        node.keepSynced(true);
      } catch (_) {
        // keepSynced is best effort only.
      }
      _subs[path] = node.onValue.listen(
        (event) {
          if (subject.isClosed) return;
          subject.add(RtdbEvent(RtdbSnapshot(
            event.snapshot.key ?? _keyOf(path),
            rtdbNormalize(event.snapshot.value),
          )));
        },
        onError: (Object error, StackTrace stack) {
          // A denied read must not leave a spinner on screen forever.
          debugPrint('RTDB stream error on "$path": $error');
          if (!subject.isClosed) {
            subject.add(RtdbEvent(RtdbSnapshot(_keyOf(path), null)));
          }
        },
        cancelOnError: false,
      );
    }

    if (_ready) {
      start();
    } else {
      _pendingStarts.add(start);
    }

    subject.onCancel = () {
      final sub = _subs.remove(path);
      sub?.cancel();
      if (identical(_streams[path], subject)) _streams.remove(path);
      if (!subject.isClosed) subject.close();
    };

    return subject.stream;
  }

  static String? _keyOf(String path) {
    final i = path.lastIndexOf('/');
    if (i < 0) return path.isEmpty ? null : path;
    return path.substring(i + 1);
  }

  /// Re-emits the current value on every cached stream that is [target] or
  /// below/above it.
  ///
  /// The old SharedPreferences shim needed this because nothing else could tell
  /// it a write happened from a push notification. The Realtime Database
  /// streams are live on their own, so this is only kept as a fallback for
  /// legacy FCM `action: refresh` pulses — it is a cheap no-op when no listener
  /// is attached.
  Future<void> refresh(String target) async {
    final path = collectionPaths[target] ?? _normalizePath(target);
    if (path.isEmpty) return;

    final matches = _streams.keys
        .where((p) => p == path || p.startsWith('$path/') || path.startsWith('$p/'))
        .toList();

    for (final p in matches) {
      final subject = _streams[p];
      if (subject == null || subject.isClosed) continue;
      final snap = await ref(p).get();
      if (!subject.isClosed) subject.add(RtdbEvent(snap));
    }
  }
}

/// A reference to one location in the Realtime Database.
///
/// Mirrors the subset of the Firebase `DatabaseReference` API the app uses so
/// call sites read the same as before, with two differences: [get] and
/// [onValue] return the normalised [RtdbSnapshot] / [RtdbEvent] types, and
/// [onValue] is cached per path.
class RtdbRef {
  RtdbRef(this.path, [fb.DatabaseReference? concrete]) : _concrete = concrete;

  final String path;
  final fb.DatabaseReference? _concrete;

  fb.DatabaseReference? get _node {
    if (_concrete != null) return _concrete;
    final db = Rtdb._db;
    if (db == null) return null;
    try {
      return db.ref(path);
    } catch (_) {
      return null;
    }
  }

  Future<fb.DatabaseReference?> _awaitNode() async {
    final existing = _node;
    if (existing != null) return existing;
    if (!Rtdb._ready) {
      await Rtdb.whenReady.timeout(const Duration(seconds: 6), onTimeout: () {});
    }
    return _node;
  }

  /// Last path segment, e.g. `sync/global/managedPlaylist` → `managedPlaylist`.
  String? get key => _concrete?.key ?? Rtdb._keyOf(path);

  RtdbRef child(String childPath) {
    var clean = childPath;
    while (clean.startsWith('/')) {
      clean = clean.substring(1);
    }
    final joined = path.isEmpty ? clean : '$path/$clean';
    final concrete = _concrete?.child(childPath);
    return RtdbRef(joined, concrete);
  }

  /// A new child location with a unique, time-ordered key.
  RtdbRef push() {
    final base = _node;
    if (base != null) {
      final pushed = base.push();
      return RtdbRef(pushed.path ?? '$path/${pushed.key}', pushed);
    }
    // Offline fallback: a key in the same shape Firebase would generate.
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    return RtdbRef('$path/$stamp${_suffix()}');
  }

  static String _suffix() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    var seed = DateTime.now().microsecondsSinceEpoch;
    final out = StringBuffer();
    for (var i = 0; i < 6; i++) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      out.write(chars[seed % chars.length]);
    }
    return out.toString();
  }

  /// Reads the current value once.
  Future<RtdbSnapshot> get() async {
    final node = await _awaitNode();
    if (node == null) return RtdbSnapshot(key, null);
    try {
      final snap = await node.get();
      return RtdbSnapshot(snap.key ?? key, rtdbNormalize(snap.value));
    } catch (e) {
      debugPrint('RTDB read failed on "$path": $e');
      return RtdbSnapshot(key, null);
    }
  }

  /// Cached, replayed live stream for this location.
  Stream<RtdbEvent> get onValue => Rtdb._streamFor(this);

  /// Overwrites the location. `null` deletes it.
  Future<void> set(Object? value) async {
    final node = await _awaitNode();
    if (node == null) {
      throw StateError('Realtime Database is unavailable');
    }
    final payload = _sanitizeForWrite(value);

    // Firebase has no empty-object node: writing `{}` is the same as having no
    // data, and passing it through would leave a dangling write.
    if (payload is Map && payload.isEmpty) {
      await node.remove();
      return;
    }
    await node.set(payload);
  }

  /// Multi-path update. Keys may be plain field names or relative paths such
  /// as `pushKey/order`; a `null` value deletes that location.
  Future<void> update(Map<String, dynamic> value) async {
    final node = await _awaitNode();
    if (node == null) {
      throw StateError('Realtime Database is unavailable');
    }
    final payload = <String, Object?>{};
    value.forEach((k, v) {
      final clean = k.trim();
      if (clean.isEmpty) return;
      final sanitized = _sanitizeForWrite(v);
      // Firebase rejects an empty map inside a multi-path update.
      if (sanitized is Map && sanitized.isEmpty) return;
      payload[clean] = sanitized;
    });
    if (payload.isEmpty) return;
    await node.update(payload);
  }

  Future<void> remove() async {
    final node = await _awaitNode();
    if (node == null) {
      throw StateError('Realtime Database is unavailable');
    }
    await node.remove();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Value normalisation + tolerant coercion
// ─────────────────────────────────────────────────────────────────────────────

/// Deep-converts Firebase values into plain JSON-shaped Dart values.
///
/// `Map<Object?, Object?>` becomes `Map<String, dynamic>` (recursively) so it
/// can be passed to `jsonEncode`, `Map<String, dynamic>.from` and the existing
/// `as Map` casts without surprises.
dynamic rtdbNormalize(dynamic value) {
  if (value == null) return null;
  if (value is Map) {
    final out = <String, dynamic>{};
    value.forEach((k, v) => out['$k'] = rtdbNormalize(v));
    return out;
  }
  if (value is List) return value.map(rtdbNormalize).toList();
  if (value is String || value is num || value is bool) return value;
  return value.toString();
}

/// A `Map<String, dynamic>` view of an object node; empty for anything else.
Map<String, dynamic> rtdbMap(dynamic value) {
  if (value is Map) {
    final out = <String, dynamic>{};
    value.forEach((k, v) => out['$k'] = rtdbNormalize(v));
    return out;
  }
  return <String, dynamic>{};
}

/// A list of object nodes, whether the location is stored as an array or as an
/// object keyed by push ids. Non-map entries are skipped.
List<Map<String, dynamic>> rtdbList(dynamic value) {
  if (value is Map) {
    return value.values.whereType<Map>().map(rtdbMap).toList();
  }
  if (value is List) {
    return value.whereType<Map>().map(rtdbMap).toList();
  }
  return const [];
}

String rtdbString(dynamic value, [String fallback = '']) {
  if (value == null) return fallback;
  if (value is String) return value;
  return value.toString();
}

int rtdbInt(dynamic value, [int fallback = 0]) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is bool) return value ? 1 : 0;
  if (value is String) {
    final s = value.trim();
    if (s.isEmpty) return fallback;
    return int.tryParse(s) ?? double.tryParse(s)?.round() ?? fallback;
  }
  return fallback;
}

bool rtdbBool(dynamic value, [bool fallback = false]) {
  if (value == null) return fallback;
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final s = value.trim().toLowerCase();
    if (s == 'true' || s == '1' || s == 'yes' || s == 'on') return true;
    if (s == 'false' || s == '0' || s == 'no' || s == 'off' || s.isEmpty) return false;
  }
  return fallback;
}

/// Prepares a value for a write: Firebase has no concept of JSON `null`
/// (setting it deletes), and rejects anything that is not String/num/bool/
/// Map/List, so nulls are dropped and other objects are stringified.
Object? _sanitizeForWrite(Object? value) {
  if (value == null) return null;
  if (value is Map) {
    final out = <String, Object?>{};
    value.forEach((k, v) {
      if (v == null) return; // same effect as writing null: removes the field
      out['$k'] = _sanitizeForWrite(v);
    });
    return out;
  }
  if (value is List) {
    return value.map((v) => _sanitizeForWrite(v) ?? '').toList();
  }
  if (value is String || value is num || value is bool) return value;
  return value.toString();
}
