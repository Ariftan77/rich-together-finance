import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Serializes all native [GoogleSignIn] calls across the app and keeps the
/// native plugin's requested OAuth scopes synchronized.
///
/// Why this exists:
/// On Android (`google_sign_in_android`) and iOS (`google_sign_in_ios`), every
/// Dart [GoogleSignIn] instance talks to a single native plugin singleton that:
/// 1. Rejects overlapping operations on Android with
///    `IllegalStateException: Concurrent operations detected`.
/// 2. Stores a single global `requestedScopes` list from whichever
///    [GoogleSignIn] instance ran native `init()` most recently.
///
/// Because `PremiumAuthService` uses empty scopes (`[]`) while `BackupService`
/// requires `driveAppdataScope`, running all operations through [runExclusive]
/// prevents concurrent native calls and recreates the active [GoogleSignIn]
/// client whenever the scope set changes so native `init()` re-applies the
/// required scopes before executing the operation.
class GoogleSignInCoordinator {
  static final GoogleSignInCoordinator instance = GoogleSignInCoordinator._();

  GoogleSignInCoordinator._({
    GoogleSignIn Function(List<String> scopes)? clientFactory,
  }) : _clientFactory =
           clientFactory ?? ((scopes) => GoogleSignIn(scopes: scopes));

  @visibleForTesting
  factory GoogleSignInCoordinator.forTesting({
    GoogleSignIn Function(List<String> scopes)? clientFactory,
  }) {
    return GoogleSignInCoordinator._(clientFactory: clientFactory);
  }

  GoogleSignIn Function(List<String> scopes) _clientFactory;
  Future<void>? _tail;
  List<String>? _activeScopes;
  GoogleSignIn? _activeClient;

  /// Runs [action] exclusively with a [GoogleSignIn] client configured for
  /// [scopes]. Queued calls execute in strict FIFO order.
  Future<T> runExclusive<T>(
    List<String> scopes,
    Future<T> Function(GoogleSignIn client) action,
  ) async {
    final normalizedScopes = List<String>.unmodifiable(scopes);
    final previous = _tail;
    final completer = Completer<void>();
    _tail = completer.future;

    try {
      if (previous != null) {
        await previous;
      }
      final client = _prepareClientForScopes(normalizedScopes);
      return await action(client);
    } finally {
      if (identical(_tail, completer.future)) {
        _tail = null;
      }
      completer.complete();
    }
  }

  GoogleSignIn _prepareClientForScopes(List<String> scopes) {
    if (_activeClient == null || !listEquals(_activeScopes, scopes)) {
      _activeScopes = scopes;
      _activeClient = _clientFactory(scopes);
    }
    return _activeClient!;
  }

  @visibleForTesting
  void resetForTesting({
    GoogleSignIn Function(List<String> scopes)? clientFactory,
  }) {
    _clientFactory =
        clientFactory ?? ((scopes) => GoogleSignIn(scopes: scopes));
    _tail = null;
    _activeScopes = null;
    _activeClient = null;
  }
}
