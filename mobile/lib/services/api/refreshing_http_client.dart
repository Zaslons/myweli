import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/net/network_limits.dart';
import '../interfaces/session_store.dart';

/// How long a sign-out waits for the server to end the session
/// (docs/design/backend-session-end.md §3.7). The website's `LOGOUT_TIMEOUT_MS`.
const kLogoutTimeout = Duration(seconds: 5);

/// The code of the answer made up for a save that got none in time: the
/// server may have done it (docs/design/network-time-limits.md §5.2).
const kNoAnswerCode = 'no_answer';

/// Wraps authenticated HTTP calls with transparent **silent refresh**, so a
/// short-lived access token expiring mid-session is invisible to the user.
///
/// [send] reads the access token from the persisted session, runs the request,
/// and on a **401** exchanges the stored refresh token at [refreshPath] for a
/// fresh pair, rotates the stored session, and retries the request **once**.
///
/// **Only the server's 401 to a refresh ends the session** (F3,
/// docs/design/backend-session-end.md §3.7, §16) — expired, revoked, reused,
/// the account banned. Then the original 401 is the answer, the session is
/// cleared, and the app falls back to sign-in. Anything else says nothing
/// about the session, which stays:
/// - a 429, a 5xx, an answer without the new pair → `500 session_unavailable`,
///   « Une erreur est survenue. Réessayez. ». Never the original 401, which
///   asked a person whose session is alive to sign in again; never a 502 or
///   503, which a creating write reads as a lost answer and asks again;
/// - no answer at all, twice ([RefreshingHttpClient._askForPair]) → `null`,
///   « Pas de connexion. Réessayez. », like any other call nothing answered.
///
/// [signOut] ends the session on the server before this phone forgets it.
///
/// It is store-shape-agnostic: it only touches the top-level `token` and
/// `refreshToken` keys of the persisted JSON, so the same client works for the
/// consumer [Session] and the provider session.
///
/// **One refresh at a time per session.** Refresh tokens are single-use and
/// the server revokes the whole family when it sees one twice
/// (`refresh_reused`). Every service builds its own client over the same
/// stored session, and a cold start fires several requests at once — so two
/// 401s racing into two refreshes with the same token would sign the user out.
/// Concurrent refreshes of one session therefore share a single exchange, and
/// a 401 that arrives after another request already rotated the session just
/// retries with the stored token. Seen in production on 2026-10-11 (two
/// `/auth/refresh` calls within 12 ms; docs/design/session-refresh.md).
///
/// **A session it ends is announced** ([sessionsEnded]): the store being
/// cleared was, until B9.13, all that happened — the app went on showing the
/// person signed in, and every read of the account failed until a restart
/// (docs/design/consumer-account-scope.md §2.4).
class RefreshingHttpClient {
  RefreshingHttpClient({
    required this._client,
    required this._baseUrl,
    required this._store,
    this.refreshPath = '/auth/refresh',
  });

  final http.Client _client;
  final String _baseUrl;
  final SessionStore _store;
  final String refreshPath;

  /// The current access token, or null when there is no stored session.
  Future<String?> accessToken() => _field('token');

  /// Runs [run] (which builds a request given a bearer token). On 401 it
  /// refreshes once and retries. Returns null on a transport failure (the
  /// refresh's included) or when not signed in; any non-401 response is
  /// returned as-is. A SAVE the app gave up waiting for is neither: it comes
  /// back as `504 no_answer`, because the server may have done it.
  Future<http.Response?> send(
    Future<http.Response> Function(String token) run,
  ) async {
    final since = serial;
    final token = await accessToken();
    if (token == null) return null;
    final first = await answerOf(() => run(token));
    if (first == null || first.statusCode != 401) return first;

    // Another request already rotated the session while this one was in
    // flight: its token is the fresh one — no second exchange.
    final stored = await accessToken();
    // The session ended meanwhile, and the token stored now may be the next
    // person's: never this request under their name.
    if (stored == null || serial != since) return first;
    if (stored != token) return answerOf(() => run(stored));

    return switch (await _refresh()) {
      _Renewed(:final token) => answerOf(() => run(token)),
      _Ended() => first,
      _Unavailable() => http.Response(
        jsonEncode(const {'error': 'session_unavailable'}),
        500,
        headers: const {'content-type': 'application/json'},
      ),
      _NoAnswer() => null,
    };
  }

  /// « Déconnexion »: the server ends the session at [logoutPath] — its whole
  /// family, so a copy of the token dies too — while this phone still holds
  /// the token that names it; then the phone forgets it ([forget]).
  ///
  /// Best effort, [kLogoutTimeout] at most: offline, a refusal or a storage
  /// that cannot be read never holds a sign-out back. A token the server was
  /// not told about ends by its own expiry.
  Future<void> signOut(String logoutPath) async {
    String? refreshToken;
    try {
      refreshToken = await _field('refreshToken');
    } catch (_) {
      /* unreadable: nothing to tell the server, still something to clear */
    }
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await answerOf(
        () => _client
            .post(
              Uri.parse('$_baseUrl$logoutPath'),
              headers: const {'content-type': 'application/json'},
              body: jsonEncode({'refreshToken': refreshToken}),
            )
            .timeout(kLogoutTimeout),
      );
    }
    await forget();
  }

  /// This phone forgets the session, on purpose: a sign-out's last step, and
  /// all there is to do after a deletion (the server ended it with the
  /// account). Announced to nobody ([sessionsEnded] is for a session the
  /// person did NOT leave). A refresh still in flight then saves nothing back
  /// and ends nothing.
  ///
  /// [since], read before a deletion was asked: the session it was asked under
  /// may have ended by the time the server answers, and the one stored now is
  /// then the next person's. Nothing is forgotten, and the answer is false.
  Future<bool> forget({int? since}) async {
    if (since != null && serial != since) return false;
    _countEnd();
    await _store.clear();
    return true;
  }

  /// Rewrites the stored session JSON with [change], without disturbing the
  /// (possibly just-rotated) tokens. Nothing when nobody is signed in — nor
  /// when the session ended since [since] (by default, since this call): the
  /// storage answers what it held when it was asked, and saving that back
  /// would undo the sign-out, or write into the next person's session.
  Future<void> rewriteSession(
    Map<String, dynamic> Function(Map<String, dynamic> session) change, {
    int? since,
  }) async {
    final asked = since ?? serial;
    final map = await _readMap();
    if (map == null || serial != asked) return;
    await _store.save(jsonEncode(change(map)));
  }

  /// [rewriteSession] with [changes] laid over it — used to persist profile
  /// edits.
  Future<void> mergeIntoSession(Map<String, dynamic> changes, {int? since}) =>
      rewriteSession((session) => {...session, ...changes}, since: since);

  Future<String?> _field(String key) async {
    final map = await _readMap();
    final value = map?[key];
    return value is String ? value : null;
  }

  Future<Map<String, dynamic>?> _readMap() async {
    final raw = await _store.read();
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static final StreamController<Object> _ended =
      StreamController<Object>.broadcast();

  /// The identity ([SessionStore.identity]) of each session this client
  /// ENDED — the server refused to renew it, or what is stored cannot be
  /// renewed. Never for a transport failure (the session is kept), nor for a
  /// sign-out ([forget]). Shared by every instance, like
  /// the single flight: each service builds its own client over the same
  /// session, and whichever one hears the refusal speaks for all of them.
  static Stream<Object> get sessionsEnded => _ended.stream;

  /// Clear the stored session and say so.
  Future<void> _end() async {
    _countEnd();
    await _store.clear();
    _ended.add(_store.identity);
  }

  /// How many sessions have ended in this store — signed out, deleted or
  /// refused — by store identity. What tells an answer that comes back too
  /// late from one that comes back in time: read it before asking, compare it
  /// before writing. It moves BEFORE the store is cleared, so a write that
  /// compared in time is the one the clearing then erases (on a phone, whose
  /// storage works in the order it is asked).
  int get serial => _ends[_store.identity] ?? 0;
  static final Map<Object, int> _ends = {};
  void _countEnd() => _ends[_store.identity] = serial + 1;

  /// The refresh in flight per session (store identity + its [serial] +
  /// endpoint), shared by every client instance — see the class comment.
  static final Map<(Object, int, String), Future<_Renewal>> _inflight = {};

  /// Joins the session's in-flight refresh, or starts one.
  Future<_Renewal> _refresh() {
    final key = (_store.identity, serial, '$_baseUrl$refreshPath');
    // A block body on purpose: `=> _inflight.remove(key)` would return this
    // very future to whenComplete, which would then wait on itself forever.
    return _inflight[key] ??= _exchange().whenComplete(() {
      _inflight.remove(key);
    });
  }

  /// Exchange the stored refresh token for a new pair and rotate the session.
  Future<_Renewal> _exchange() async {
    final since = serial;
    final map = await _readMap();
    if (map == null) {
      // Nothing (readable) is stored, so nothing to announce: a sign-out got
      // here first, or another exchange already ended it — `send` reads the
      // token before it ever asks for an exchange.
      await _store.clear();
      return const _Ended();
    }
    final refreshToken = map['refreshToken'];
    if (refreshToken is! String || refreshToken.isEmpty) {
      await _end(); // nothing to renew it with
      return const _Ended();
    }
    final res = await _askForPair(refreshToken, since);
    // Read again: the answer is about the session that was asked for. One
    // signed out meanwhile, or the next person's, is neither rotated nor
    // ended by it — and what was saved meanwhile (a profile edit, the chosen
    // salon) is kept.
    final current = await _readMap();
    if (serial != since || current == null) return const _Ended();
    if (current['refreshToken'] != refreshToken) {
      // Renewed by someone else meanwhile: another tab of the admin console,
      // whose storage they share. Asked again, the request uses that pair.
      return const _Unavailable();
    }
    if (res == null) return const _NoAnswer();
    if (res.statusCode == 401) {
      await _end();
      return const _Ended();
    }
    final pair = res.statusCode == 200 ? _pairIn(res.body) : null;
    if (pair == null) return const _Unavailable();
    current['token'] = pair.access;
    current['refreshToken'] = pair.refresh;
    await _store.save(jsonEncode(current));
    return _Renewed(pair.access);
  }

  /// Asks for the new pair, and asks once more, at once, when nothing answers.
  ///
  /// The server may have renewed the session and lost only its answer. It
  /// takes the same token again for 30 s (`kRefreshReuseGrace`); after that it
  /// reads a second use as theft and ends the whole session. Waiting for the
  /// person to press « Réessayer » could miss that window, and used to: the
  /// phone alone could wait 75 s. Two tries of [kRefreshLimit] end well inside
  /// it (docs/design/network-time-limits.md §5.3).
  Future<http.Response?> _askForPair(String refreshToken, int since) async {
    Future<http.Response?> ask() async {
      try {
        return await _client
            .post(
              Uri.parse('$_baseUrl$refreshPath'),
              headers: const {'content-type': 'application/json'},
              body: jsonEncode({'refreshToken': refreshToken}),
            )
            // Around the whole call: the body counts too.
            .timeout(kRefreshLimit);
      } catch (_) {
        return null;
      }
    }

    final first = await ask();
    if (first != null || serial != since) return first;
    return ask();
  }

  /// The new pair in a refresh's 200, or null: a page, a body cut off, or JSON
  /// without both.
  static ({String access, String refresh})? _pairIn(String body) {
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      return (
        access: json['accessToken'] as String,
        refresh: json['refreshToken'] as String,
      );
    } catch (_) {
      return null;
    }
  }
}

/// [run]'s answer, or `null` when nothing answered — except a save the app
/// gave up waiting for: `504 no_answer`, because the server may have done it.
Future<http.Response?> answerOf(Future<http.Response> Function() run) async {
  try {
    return await run();
  } on NoAnswerException catch (e) {
    if (!e.maySave) return null;
    return http.Response(
      jsonEncode(const {'error': kNoAnswerCode}),
      504,
      headers: const {'content-type': 'application/json'},
    );
  } catch (_) {
    return null;
  }
}

/// What a refresh came to.
sealed class _Renewal {
  const _Renewal();
}

/// The new pair is stored; [token] is its access token.
class _Renewed extends _Renewal {
  const _Renewed(this.token);
  final String token;
}

/// There is no session to renew any more: the server refused it, or it was
/// left while the refresh was out.
class _Ended extends _Renewal {
  const _Ended();
}

/// The server could not renew it and refused nothing. The session stays.
class _Unavailable extends _Renewal {
  const _Unavailable();
}

/// Nothing answered. The session stays.
class _NoAnswer extends _Renewal {
  const _NoAnswer();
}
