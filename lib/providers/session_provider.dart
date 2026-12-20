import 'package:flutter_riverpod/flutter_riverpod.dart';

class SessionState {
  final bool loggedIn;
  final String? activeCode;
  final String? error;
  SessionState({required this.loggedIn, this.activeCode, this.error});
}

class SessionNotifier extends Notifier<SessionState> {
  @override
  SessionState build() {
    // ── Access-code gate removed ──────────────────────────────────────────────
    // There is no login screen and no PocketBase activation code any more, so a
    // session is always valid. Kept as a Notifier (rather than deleting the
    // provider) because settings/analytics still read the session state.
    return SessionState(loggedIn: true);
  }

  /// Called after build to initialize specific session tracking.
  /// With the gate gone this only records the (optional) legacy code.
  void initialize(bool initialLoggedIn, String? code) {
    state = SessionState(loggedIn: true, activeCode: code);
  }

  /// Retained for API compatibility — code validation no longer exists.
  Future<bool> loginWithCode(String code) async {
    state = SessionState(loggedIn: true, activeCode: code);
    return true;
  }

  Future<void> logout() async {
    // No-op: with a bundled, unauthenticated catalogue there is no account to
    // sign out of, and dropping back to a login screen is no longer possible.
    state = SessionState(loggedIn: true);
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(SessionNotifier.new);
