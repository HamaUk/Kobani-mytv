import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ─────────────────────────────────────────────────────────────────────────────
///  ADMIN AUTH
///
///  PocketBase is gone: the catalogue is bundled in the APK and there is no
///  backend account to authenticate against. The portal therefore keeps its
///  session locally, in SharedPreferences, against a built-in owner credential.
///
///  Sign in with the username and the password below — they are the SAME
///  string on purpose.
/// ─────────────────────────────────────────────────────────────────────────────
class AuthService {
  // ── Built-in owner credentials ─────────────────────────────────────────────
  static const String ownerUsername = 'Hamakurdi12@';

  /// Same value as [ownerUsername] on purpose: username == password.
  static const String ownerPassword = 'Hamakurdi12@';

  /// Prefs key holding the signed-in flag, so the session survives a restart.
  static const String signedInKey = 'admin_signed_in';

  /// Prefs key holding the signed-in username.
  static const String usernameKey = 'admin_username';

  /// Cache warmed by [warmCache] at startup, so the session can be read during
  /// the very first widget build without awaiting.
  static SharedPreferences? _prefs;

  /// Warms the cache from [main]. Must be awaited before [isAdminSync].
  static Future<void> warmCache() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  /// True when [username]/[password] are the built-in owner pair.
  ///
  /// Case-insensitive so a capitalised first letter cannot lock the owner out.
  static bool isOwnerCredentials(String username, String password) {
    final u = username.trim();
    final p = password.trim();
    if (u.isEmpty || p.isEmpty) return false;
    return u.toLowerCase() == ownerUsername.toLowerCase() &&
        p.toLowerCase() == ownerPassword.toLowerCase();
  }

  /// Signs in with username + password.
  ///
  /// Throws [AuthException] when the pair does not match, which is what the
  /// login shield shows as its error line.
  static Future<void> signIn(String username, String password) async {
    final user = username.trim();
    final pass = password.trim();

    if (user.isEmpty || pass.isEmpty) {
      throw const AuthException('Enter both username and password');
    }
    if (!isOwnerCredentials(user, pass)) {
      throw const AuthException('Wrong username or password');
    }

    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    await prefs.setBool(signedInKey, true);
    await prefs.setString(usernameKey, ownerUsername);
    debugPrint('Admin portal signed in as $ownerUsername');
  }

  /// Signs the owner out and clears the local session.
  static Future<void> signOut() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    await prefs.setBool(signedInKey, false);
    await prefs.remove(usernameKey);
  }

  /// Synchronous session check for widget builds.
  ///
  /// Returns false until [warmCache] has completed, so the shield is shown on a
  /// cold start and the owner is not signed in by accident.
  static bool isAdminSync() {
    final prefs = _prefs;
    if (prefs == null) return false;
    return prefs.getBool(signedInKey) ?? false;
  }

  /// The username of the signed-in owner, for the portal header.
  static String? get currentUsername => _prefs?.getString(usernameKey);
}

/// Error surfaced by [AuthService.signIn] so the shield can render it.
class AuthException implements Exception {
  const AuthException(this.message);
  final String message;

  @override
  String toString() => message;
}