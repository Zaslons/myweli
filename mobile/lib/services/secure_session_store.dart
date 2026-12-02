import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'interfaces/session_store.dart';

/// Persists the auth session in the platform secure store (Keychain on iOS,
/// EncryptedSharedPreferences/Keystore on Android) — never in
/// `shared_preferences` or logs.
///
/// **On the web — the admin console — it is the browser's `localStorage`**,
/// encrypted with a key that sits beside it: a script on that origin can read
/// the session, and every tab shares it. The admin's short limits bound that
/// (docs/design/backend-session-end.md §17).
class SecureSessionStore implements SessionStore {
  /// [inOrder]: run one operation at a time, in the order asked — on the web,
  /// unless a test says otherwise ([_run]).
  SecureSessionStore({
    FlutterSecureStorage? storage,
    String? key,
    this._inOrder = kIsWeb,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _key = key ?? 'myweli_session';

  final FlutterSecureStorage _storage;

  /// Storage key — distinct keys keep independent sessions side by side (e.g.
  /// the consumer session vs. the provider session on the same device).
  final String _key;
  final bool _inOrder;

  /// The last operation asked, per key: every service builds its own instance.
  static final Map<String, Future<void>> _last = {};

  /// The phones' plugins queue what they are asked. The web's does not: it
  /// encrypts before it writes, and erases at once — so a sign-out asked while
  /// a renewed session was being written was undone by the write, which landed
  /// after it.
  Future<T> _run<T>(Future<T> Function() operation) {
    if (!_inOrder) return operation();
    final done = (_last[_key] ?? Future<void>.value()).then((_) => operation());
    _last[_key] = done.then((_) {}, onError: (_) {});
    return done;
  }

  @override
  Future<void> save(String value) =>
      _run(() => _storage.write(key: _key, value: value));

  @override
  Future<String?> read() => _run(() => _storage.read(key: _key));

  @override
  Future<void> clear() => _run(() => _storage.delete(key: _key));

  /// The storage key IS the session: every service builds its own instance.
  @override
  Object get identity => 'secure:$_key';
}
