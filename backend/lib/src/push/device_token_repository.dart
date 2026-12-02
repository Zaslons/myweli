/// Registry of FCM device tokens. A token belongs to one user (re-register
/// reassigns it — handles device hand-off). Design:
/// docs/design/push-notifications-fcm.md §4.
abstract interface class DeviceTokenRepository {
  /// Insert or reassign [token] to [userId] (with [role]/[platform]).
  Future<void> upsert({
    required String token,
    required String userId,
    required String role,
    required String platform,
  });

  /// The user's current device tokens.
  Future<List<String>> tokensForUser(String userId);

  /// The user's tokens with the platform each registered with — how the
  /// salon notifier tells the app from browsers
  /// (docs/design/web-pro-browser-push.md §4).
  Future<List<({String token, String platform})>> devicesForUser(String userId);

  /// Remove [token] only if it belongs to [userId] (logout / self-scoped).
  Future<void> removeForUser(String userId, String token);

  /// Remove a token outright (pruning a provider-reported invalid token).
  Future<void> remove(String token);
  // ---- Privacy (L1 erasure) ------------------------------------------------

  /// Every token this subject owns. Called on account erasure — until L1 the
  /// rows survived deletion, so a deleted user's phone kept receiving push —
  /// and on a ban since F3 (docs/design/backend-session-end.md §3.3). Answers
  /// how many went: the ban's audit row carries it.
  Future<int> deleteForUser(String userId);
}

class InMemoryDeviceTokenRepository implements DeviceTokenRepository {
  final Map<String, Map<String, String>> _byToken = {}; // token → {userId,...}

  @override
  Future<void> upsert({
    required String token,
    required String userId,
    required String role,
    required String platform,
  }) async {
    _byToken[token] = {'userId': userId, 'role': role, 'platform': platform};
  }

  @override
  Future<List<String>> tokensForUser(String userId) async => [
    for (final e in _byToken.entries)
      if (e.value['userId'] == userId) e.key,
  ];

  @override
  Future<List<({String token, String platform})>> devicesForUser(
    String userId,
  ) async => [
    for (final e in _byToken.entries)
      if (e.value['userId'] == userId)
        (token: e.key, platform: e.value['platform']!),
  ];

  @override
  Future<void> removeForUser(String userId, String token) async {
    if (_byToken[token]?['userId'] == userId) _byToken.remove(token);
  }

  @override
  Future<void> remove(String token) async => _byToken.remove(token);

  @override
  Future<int> deleteForUser(String userId) async {
    final before = _byToken.length;
    _byToken.removeWhere((_, v) => v['userId'] == userId);
    return before - _byToken.length;
  }
}
