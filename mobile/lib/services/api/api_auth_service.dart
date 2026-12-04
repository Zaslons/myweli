import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../core/config/app_config.dart';
import '../../core/constants/failure_messages.dart';
import '../../core/utils/logger.dart';
import '../../core/utils/salon_id.dart';
import '../../core/utils/team_error_messages.dart';
import '../../models/api_response.dart';
import '../../models/email_change_request.dart';
import '../../models/pro_membership.dart';
import '../../models/pro_sign_up_fields.dart';
import '../../models/provider_login_result.dart';
import '../../models/provider_session.dart';
import '../../models/provider_sign_up_result.dart';
import '../../models/provider_user.dart';
import '../../models/salon_facts.dart';
import '../../models/salon_market.dart';
import '../../models/session.dart';
import '../../models/team_invitation.dart';
import '../../models/user.dart';
import '../interfaces/auth_service_interface.dart';
import '../interfaces/session_store.dart';
import 'api_errors.dart';
import 'refreshing_http_client.dart';

/// Real HTTP implementation of [AuthServiceInterface] (backend B2 + B-prov).
///
/// Both consumer and provider auth go to the backend. Each session is persisted
/// via its own [SessionStore] (distinct secure keys) exactly like the mock, so
/// cold-start restore is unchanged and the two sessions never overwrite each
/// other. Wired in by DI only when `AppConfig.useApiBackend` is true. The
/// consumer session silently refreshes on a 401 via [RefreshingHttpClient];
/// the provider's calls live in the `ApiPro*` services, each with its own.
/// A sign-out of either ends the session on the server first
/// ([RefreshingHttpClient.signOut]).
/// Mints a Google ID token, or null if Google signed the user in without one.
///
/// A `typedef` rather than a direct SDK call so the three Google entry points
/// can be tested: cancel, other failures, no-token and the happy path. Throws
/// [GoogleSignInException] to signal cancellation, which is what v7's
/// `authenticate()` does.
typedef GoogleIdTokenProvider = Future<String?> Function();

/// Opens Apple's sheet for [hashedNonce] (the SHA-256 of the raw nonce the
/// backend later checks) and returns the credential. A `typedef` for the same
/// reason as [GoogleIdTokenProvider]: the three Apple entry points can then be
/// tested — what they send, the authorization code included (B6.7,
/// docs/design/backend-integrity-batch6.md §13). Throws
/// [SignInWithAppleAuthorizationException] on a cancel, like the SDK.
typedef AppleCredentialProvider =
    Future<AuthorizationCredentialAppleID> Function(String hashedNonce);

class ApiAuthService implements AuthServiceInterface {
  ApiAuthService({
    required this._client,
    String? baseUrl,
    SessionStore? sessionStore,
    SessionStore? providerSessionStore,
    GoogleIdTokenProvider? googleIdToken,
    AppleCredentialProvider? appleCredential,
  }) : _baseUrl = baseUrl ?? AppConfig.apiBaseUrl,
       _sessionStore = sessionStore ?? InMemorySessionStore(),
       _providerSessionStore = providerSessionStore ?? InMemorySessionStore(),
       _googleIdToken = googleIdToken ?? _nativeGoogleIdToken,
       _appleCredential = appleCredential ?? _nativeAppleCredential {
    // For the app's lifetime, like the service. Whichever service's client
    // heard the refusal, the account this service remembers goes with it.
    RefreshingHttpClient.sessionsEnded
        .where((session) => session == _sessionStore.identity)
        .listen((_) {
          _currentUser = null;
          _sessionEnded.add(null);
        });
    // And the provider session's, for the Pro app (pro-account-scope.md).
    RefreshingHttpClient.sessionsEnded
        .where((session) => session == _providerSessionStore.identity)
        .listen((_) {
          _currentProvider = null;
          _providerToken = null;
          _providerSessionEnded.add(null);
        });
  }

  final http.Client _client;
  final String _baseUrl;
  final SessionStore _sessionStore;
  final SessionStore _providerSessionStore;

  /// The Google ID-token seam. Injected so the three Google entry points are
  /// testable at all: before v7 this path constructed the SDK inline, and
  /// `api_auth_service_test.dart` contained not one occurrence of "google".
  /// Same shape as `ImageCompressor` in `ApiImageUploadService`.
  final GoogleIdTokenProvider _googleIdToken;

  /// The Apple credential seam — same shape, same reason.
  final AppleCredentialProvider _appleCredential;

  /// Native Sign in with Apple: the one sheet all three entry points open,
  /// asking for the e-mail and the name.
  static Future<AuthorizationCredentialAppleID> _nativeAppleCredential(
    String hashedNonce,
  ) => SignInWithApple.getAppleIDCredential(
    scopes: [
      AppleIDAuthorizationScopes.email,
      AppleIDAuthorizationScopes.fullName,
    ],
    nonce: hashedNonce,
  );

  /// Apple's one-time code, sent with the identity token so the server can
  /// keep the refresh token it revokes when the account is deleted (B6.7 —
  /// App Store 5.1.1(v)). Absent when Apple gave none.
  static Map<String, String> _appleCode(
    AuthorizationCredentialAppleID credential,
  ) => credential.authorizationCode.isEmpty
      ? const {}
      : {'authorizationCode': credential.authorizationCode};

  /// **`initialize()` must run exactly once, and finish, before anything else.**
  /// v7 replaced per-call construction with a process-wide singleton
  /// (`GoogleSignIn.instance`), so the memo has to be process-wide too.
  /// Cleared on failure, so a transient failure is retryable rather than
  /// permanently poisoning sign-in for the run.
  static Future<void>? _googleInit;

  static Future<void> _ensureGoogleInitialized() async {
    final pending = _googleInit ??= GoogleSignIn.instance.initialize(
      // **The single most important argument in this file.** It makes the ID
      // token's `aud` the WEB client, which is what the backend allowlists
      // (GOOGLE_CLIENT_IDS). Lose it and Android signs a token for a different
      // audience: a 401 `token_rejected` the app shows as the generic
      // « Connexion impossible. Réessayez. », indistinguishable from a forged
      // token and with no server-side signal saying which it was.
      serverClientId: AppConfig.googleServerClientId,
    );
    try {
      await pending;
    } catch (_) {
      if (identical(_googleInit, pending)) _googleInit = null;
      rethrow;
    }
  }

  /// Native Google sign-in → the ID token (aud = the web client, allowlisted).
  ///
  /// Deliberately NOT hoisted to app bootstrap: `google_sign_in_web` throws a
  /// hard `StateError` on a second `init` and asserts `serverClientId == null`.
  /// CI builds the Flutter package for web (`--target lib/main_admin.dart`),
  /// and that target never constructs this service — which keeps the web build
  /// safe only for as long as the initializer stays in here.
  static Future<String?> _nativeGoogleIdToken() async {
    await _ensureGoogleInitialized();
    // `scopeHint` reproduces v6's `scopes: ['email']` exactly: Android ignores
    // it, iOS forwards it as `additionalScopes`. Dropping it would be a
    // gratuitous change to what the consent sheet asks for.
    final account = await GoogleSignIn.instance.authenticate(
      scopeHint: const ['email'],
    );
    // v7: a synchronous getter, and `idToken` is the ONLY field it carries —
    // the access token moved to the authorization client, which this app has
    // never used.
    return account.authentication.idToken;
  }

  /// Authenticated `/me` calls go through this so an expired access token is
  /// silently refreshed (and the session rotated) instead of logging the user
  /// out mid-action.
  late final RefreshingHttpClient _authed = RefreshingHttpClient(
    client: _client,
    baseUrl: _baseUrl,
    store: _sessionStore,
  );

  /// The provider session's: only its sign-out goes through this service.
  late final RefreshingHttpClient _providerAuthed = RefreshingHttpClient(
    client: _client,
    baseUrl: _baseUrl,
    store: _providerSessionStore,
    refreshPath: '/auth/provider/refresh',
  );

  User? _currentUser;
  ProviderUser? _currentProvider;
  String? _providerToken;

  // ---- Consumer auth (real backend) ----------------------------------------

  @override
  Future<ApiResponse<String>> sendOtp(String phoneNumber) async {
    final res = await _post('/auth/otp/request', {'phoneNumber': phoneNumber});
    if (res == null) return networkError();
    if (res.statusCode == 202) {
      final body = _decode(res.body);
      return ApiResponse.success(
        body['devCode'] as String? ?? '',
        message: 'Code OTP envoyé',
      );
    }
    return _refused(res);
  }

  @override
  Future<ApiResponse<User>> verifyOtp(String phoneNumber, String otp) async {
    final res = await _post('/auth/otp/verify', {
      'phoneNumber': phoneNumber,
      'code': otp,
    });
    return _loginFrom(res);
  }

  /// Shared AuthSession handling for every login endpoint: parse the NESTED
  /// `{tokens: {...}, user}` shape, persist, and set the current user.
  Future<ApiResponse<User>> _loginFrom(http.Response? res) async {
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);

    final body = _decode(res.body);
    final tokens = body['tokens'] as Map<String, dynamic>;
    final user = User.fromJson(body['user'] as Map<String, dynamic>);
    _currentUser = user;
    await _persistSession(
      user,
      tokens['accessToken'] as String,
      tokens['refreshToken'] as String?,
    );
    return ApiResponse.success(user, message: 'Connexion réussie');
  }

  // ---- Auth overhaul (docs/design/app-auth-social.md) ----------------------

  /// Reports WHICH social sign-in failure happened, and nothing about who.
  ///
  /// **Six call sites had none of this**, across the consumer login, the pro
  /// login and the pro email-OTP registration the app had then — so a
  /// misconfigured signing SHA-1, a network blip and an unsupported device were
  /// indistinguishable in telemetry. The user always saw the right error; we
  /// learned nothing from it and would have heard about a systemic failure from
  /// a salon owner rather than a dashboard.
  ///
  /// **A cancel is never reported.** Under `google_sign_in` 7.x `canceled` has
  /// exactly one source, `GetCredentialCancellationException` — a real user
  /// dismissal — so reporting it would be pure noise. It is emphatically NOT
  /// what an unregistered SHA-1 produces: that arrives as `NoCredentialException`
  /// and, because `authenticate()` passes `throwForNoAuth: true`, surfaces as
  /// `unknownError`, which lands on the reported path above.
  ///
  /// **The code, and deliberately nothing else.** `description` and `details`
  /// stay out: `_scrub` nulls breadcrumbs and `extra` precisely because
  /// free-form strings cannot be guaranteed PII-free as screens are added. An
  /// enum name is a closed, known-safe set, and it is the part that
  /// discriminates. A breadcrumb would not have worked here at all — `_scrub`
  /// deletes those outright, so this goes through `AppLogger.error`, the one
  /// integration point, keeping this file ignorant of Sentry.
  void _reportSignInFailure(String provider, String code) =>
      AppLogger.error('social_sign_in_failed provider=$provider code=$code');

  /// What a failed Apple sheet says, for both Apple doors. Only error 1000
  /// (`unknown`) has a fix the person can make, so only it names one
  /// (docs/design/apple-signin-error-1000.md, B0.14); `canceled` never gets
  /// here.
  static String _appleFailure(AuthorizationErrorCode code) =>
      code == AuthorizationErrorCode.unknown
      ? kAppleAccountCheckMessage
      : 'Connexion Apple impossible.';

  @override
  Future<ApiResponse<User>> signInWithGoogle() async {
    try {
      final idToken = await _googleIdToken();
      if (idToken == null) {
        return ApiResponse.error(
          'Connexion Google impossible.',
          code: 'no_id_token',
        );
      }
      final res = await _post('/auth/google', {'idToken': idToken});
      return await _loginFrom(res);
    } on GoogleSignInException catch (e) {
      // **v7 turned the cancel into a throw.** `signIn()` used to return null
      // when the user closed the sheet; `authenticate()` returns a non-nullable
      // account and throws instead. Without this arm the throw lands in the
      // bare `catch` below as `google_failed`, and the providers only suppress
      // the banner for exactly `cancelled` — so every dismissal of the Google
      // sheet would paint a red « Connexion Google impossible. » on the single
      // most common non-happy path in the login flow.
      //
      // Same shape as the Apple block below, which has always done this.
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return ApiResponse.error('', code: 'cancelled');
      }
      _reportSignInFailure('google', e.code.name);
      return ApiResponse.error(
        'Connexion Google impossible.',
        code: 'google_failed',
      );
    } catch (_) {
      _reportSignInFailure('google', 'non_plugin_error');
      return ApiResponse.error(
        'Connexion Google impossible.',
        code: 'google_failed',
      );
    }
  }

  @override
  Future<ApiResponse<User>> signInWithApple() async {
    try {
      // iOS convention: Apple receives sha256(rawNonce); the backend gets the
      // raw nonce and checks the token's claim (replay defence — T31).
      final rawNonce = _randomNonce();
      final credential = await _appleCredential(
        sha256.convert(utf8.encode(rawNonce)).toString(),
      );
      final identityToken = credential.identityToken;
      if (identityToken == null) {
        return ApiResponse.error(
          'Connexion Apple impossible.',
          code: 'no_id_token',
        );
      }
      final fullName = [
        credential.givenName,
        credential.familyName,
      ].whereType<String>().join(' ').trim();
      final res = await _post('/auth/apple', {
        'identityToken': identityToken,
        'nonce': rawNonce,
        if (fullName.isNotEmpty) 'fullName': fullName,
        ..._appleCode(credential),
      });
      return await _loginFrom(res);
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        return ApiResponse.error('', code: 'cancelled');
      }
      _reportSignInFailure('apple', e.code.name);
      return ApiResponse.error(_appleFailure(e.code), code: 'apple_failed');
    } catch (_) {
      _reportSignInFailure('apple', 'non_plugin_error');
      return ApiResponse.error(
        'Connexion Apple impossible.',
        code: 'apple_failed',
      );
    }
  }

  @override
  Future<ApiResponse<String>> requestEmailOtp(String email) async {
    final res = await _post('/auth/email/otp/request', {'email': email});
    if (res == null) return networkError();
    if (res.statusCode == 202) {
      final body = _decode(res.body);
      return ApiResponse.success(
        body['devCode'] as String? ?? '',
        message: 'Code envoyé par e-mail',
      );
    }
    return _refused(res);
  }

  @override
  Future<ApiResponse<User>> verifyEmailOtp(String email, String code) async {
    final res = await _post('/auth/email/otp/verify', {
      'email': email,
      'code': code,
    });
    return _loginFrom(res);
  }

  String _randomNonce() {
    final random = Random.secure();
    return base64Url
        .encode(List<int>.generate(24, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  @override
  Future<void> logout() async {
    await _authed.signOut('/auth/logout');
    // Last: `getCurrentUser` reads it back from what is still stored.
    _currentUser = null;
  }

  final _sessionEnded = StreamController<void>.broadcast();
  final _providerSessionEnded = StreamController<void>.broadcast();

  @override
  Stream<void> get providerSessionEnded => _providerSessionEnded.stream;

  @override
  Stream<void> get sessionEnded => _sessionEnded.stream;

  @override
  Future<User?> getCurrentUser() async {
    if (_currentUser != null) return _currentUser;
    final raw = await _sessionStore.read();
    if (raw == null) return null;
    try {
      final session = Session.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      if (session.isExpired(DateTime.now())) {
        await _sessionStore.clear();
        return null;
      }
      _currentUser = session.user;
      return _currentUser;
    } catch (_) {
      await _sessionStore.clear();
      return null;
    }
  }

  @override
  Future<ApiResponse<User>> updateUser({
    String? name,
    String? avatarUrl,
    String? phone,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Utilisateur non connecté');
    }
    final since = _authed.serial;
    final res = await _authed.send(
      (token) => _client.patch(
        _uri('/me'),
        headers: _bearer(token),
        body: jsonEncode({
          'name': ?name,
          'avatarUrl': ?avatarUrl,
          'phone': ?phone,
        }),
      ),
    );
    return _adoptUser(res, since);
  }

  @override
  Future<ApiResponse<User>> refreshCurrentUser() async {
    final since = _authed.serial;
    final readAt = ++_accountClock;
    final res = await _authed.send(
      (token) => _client.get(_uri('/me'), headers: _bearer(token)),
    );
    return _adoptUser(res, since, readAt: readAt);
  }

  /// Which answer of `/me` is the newest. A read counts from when it was ASKED,
  /// an edit from when it was ANSWERED: an edit answered while a read was out,
  /// or a read asked after it, is newer than what that read may bring back.
  int _accountClock = 0;
  int _accountAsOf = 0;

  /// A `User` answered by `/me` becomes the current one, and the
  /// stored session's — without disturbing a token the silent refresh may
  /// have just rotated during the call. Unless the session it was asked under
  /// ([since]) has ended: the change was made, on an account no longer signed
  /// in here, and is written over nobody's.
  Future<ApiResponse<User>> _adoptUser(
    http.Response? res,
    int since, {
    int? readAt,
  }) async {
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    final read = readOrUnreadable(
      res,
      (json) => User.fromJson(json! as Map<String, dynamic>),
    );
    final user = read.data;
    if (!read.success || user == null) return read;
    if (_authed.serial != since) return ApiResponse.success(user);
    final at = readAt ?? ++_accountClock;
    final current = _currentUser;
    if (at < _accountAsOf && current != null) {
      return ApiResponse.success(current);
    }
    _accountAsOf = at;
    _currentUser = user;
    await _authed.mergeIntoSession({'user': user.toJson()}, since: since);
    return ApiResponse.success(user);
  }

  // ---- The address change (B16.3 — docs/design/account-email-change.md) ----

  @override
  Future<ApiResponse<EmailChangeRequest>> requestEmailChange(
    String email,
  ) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Utilisateur non connecté');
    }
    final res = await _authed.send(
      (token) => _client.post(
        _uri('/me/email/otp/request'),
        headers: _bearer(token),
        body: jsonEncode({'email': email}),
      ),
    );
    if (res == null) return networkError();
    if (res.statusCode != 202) return _refused(res);
    return readOrUnreadable(
      res,
      (json) => EmailChangeRequest.fromJson(json! as Map<String, dynamic>),
    );
  }

  @override
  Future<ApiResponse<User>> confirmEmailChange(
    String email,
    String code, {
    String? currentCode,
  }) async {
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Utilisateur non connecté');
    }
    final since = _authed.serial;
    final res = await _authed.send(
      (token) => _client.post(
        _uri('/me/email/otp/verify'),
        headers: _bearer(token),
        body: jsonEncode({
          'email': email,
          'code': code,
          'currentCode': ?currentCode,
        }),
      ),
    );
    return _adoptUser(res, since);
  }

  @override
  Future<ApiResponse<void>> deleteAccount() async {
    final since = _authed.serial;
    if (await _authed.accessToken() == null) {
      return ApiResponse.error('Utilisateur non connecté');
    }
    final res = await _authed.send(
      (token) => _client.delete(_uri('/me'), headers: _bearer(token)),
    );
    if (res == null) return networkError();
    if (res.statusCode != 204) return _refused(res);
    // Its sessions went with the account: nothing left to end there. Signed
    // out meanwhile, what is stored and remembered now is the next person's.
    if (await _authed.forget(since: since)) _currentUser = null;
    return ApiResponse.success(null, message: 'Compte supprimé');
  }

  // ---- Pro auth overhaul (docs/design/pro-auth-social.md) -------------------

  /// Adopt + persist a FLAT ProviderSession body ({provider, accessToken,
  /// refreshToken}) — shared by logins and invitation accepts.
  Future<ProviderUser> _adoptProviderSession(Map<String, dynamic> body) async {
    final provider = ProviderUser.fromJson(
      body['provider'] as Map<String, dynamic>,
    );
    _currentProvider = provider;
    _providerToken = body['accessToken'] as String;
    await _persistProviderSession(
      provider,
      _providerToken!,
      body['refreshToken'] as String?,
    );
    return provider;
  }

  /// Three-way login outcome (team access R3): 200 → signed in ·
  /// 202 → pending invitations (the R2b bridge; [proof] re-proves the
  /// identity on the accept/decline calls) · else → failure with the
  /// machine code. [linkTaken] is the sentence for `social_link_taken` on
  /// THIS call's route — the Google or the Apple one (B16.4, §5.6): the code
  /// is the same on both, the sentence names the button.
  Future<ProviderLoginResult> _providerLoginResultFrom(
    http.Response? res, {
    InvitationProof? proof,
    String? linkTaken,
  }) async {
    if (res == null) {
      return const ProviderLoginResult.failure(
        kNoConnectionMessage,
        code: 'network',
      );
    }
    if (res.statusCode == 200) {
      final provider = await _adoptProviderSession(_decode(res.body));
      return ProviderLoginResult.signedIn(provider);
    }
    if (res.statusCode == 202 && proof != null) {
      final body = _decode(res.body);
      final invitations = (body['invitations'] as List? ?? const [])
          .cast<Map<String, dynamic>>()
          .map(TeamInvitation.fromJson)
          .toList();
      if (invitations.isNotEmpty) {
        return ProviderLoginResult.invited(invitations, proof);
      }
    }
    String? code;
    try {
      code = _decode(res.body)['error'] as String?;
    } catch (_) {
      code = null;
    }
    final linked = code == 'social_link_taken' ? linkTaken : null;
    return ProviderLoginResult.failure(
      linked ?? _messageFor(code) ?? kGenericErrorMessage,
      code: code,
    );
  }

  @override
  Future<ProviderLoginResult> signInProviderWithGoogle() async {
    try {
      final idToken = await _googleIdToken();
      if (idToken == null) {
        // **Behaviour change, on purpose.** This used to answer `cancelled`,
        // because the old helper's `String?` conflated "user closed the sheet"
        // with "signed in but no token" — so a genuine token failure showed the
        // user nothing at all. v7 splits them for free: cancel throws, no-token
        // still returns null. This now matches the consumer path.
        return const ProviderLoginResult.failure(
          'Connexion Google impossible.',
          code: 'no_id_token',
        );
      }
      final res = await _post('/auth/provider/google', {'idToken': idToken});
      // The very idToken just verified re-proves the identity on accept.
      return await _providerLoginResultFrom(
        res,
        proof: GoogleInvitationProof(idToken),
        linkTaken: kGoogleLinkTakenMessage,
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return const ProviderLoginResult.failure('', code: 'cancelled');
      }
      _reportSignInFailure('google', e.code.name);
      return const ProviderLoginResult.failure(
        'Connexion Google impossible.',
        code: 'google_failed',
      );
    } catch (_) {
      _reportSignInFailure('google', 'non_plugin_error');
      return const ProviderLoginResult.failure(
        'Connexion Google impossible.',
        code: 'google_failed',
      );
    }
  }

  @override
  Future<ProviderLoginResult> signInProviderWithApple() async {
    try {
      final rawNonce = _randomNonce();
      final credential = await _appleCredential(
        sha256.convert(utf8.encode(rawNonce)).toString(),
      );
      final identityToken = credential.identityToken;
      if (identityToken == null) {
        return const ProviderLoginResult.failure(
          'Connexion Apple impossible.',
          code: 'no_id_token',
        );
      }
      final res = await _post('/auth/provider/apple', {
        'identityToken': identityToken,
        'nonce': rawNonce,
        ..._appleCode(credential),
      });
      // No 202 bridge on the Apple route (contract) — never `.invited`.
      return await _providerLoginResultFrom(
        res,
        linkTaken: kAppleLinkTakenMessage,
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        return const ProviderLoginResult.failure('', code: 'cancelled');
      }
      _reportSignInFailure('apple', e.code.name);
      return ProviderLoginResult.failure(
        _appleFailure(e.code),
        code: 'apple_failed',
      );
    } catch (_) {
      _reportSignInFailure('apple', 'non_plugin_error');
      return const ProviderLoginResult.failure(
        'Connexion Apple impossible.',
        code: 'apple_failed',
      );
    }
  }

  @override
  Future<ApiResponse<String>> requestProviderEmailOtp(String email) async {
    final res = await _post('/auth/provider/email/otp/request', {
      'email': email,
    });
    if (res == null) return networkError();
    if (res.statusCode == 202) {
      final body = _decode(res.body);
      return ApiResponse.success(
        body['devCode'] as String? ?? '',
        message: 'Code envoyé par e-mail',
      );
    }
    return _refused(res);
  }

  @override
  Future<ProviderLoginResult> verifyProviderEmailOtp(
    String email,
    String code,
  ) async {
    final res = await _post('/auth/provider/email/otp/verify', {
      'email': email,
      'code': code,
    });
    // A 202 leaves the code UNCONSUMED server-side — the accept reuses it.
    return _providerLoginResultFrom(
      res,
      proof: EmailOtpInvitationProof(email, code),
    );
  }

  @override
  Future<ApiResponse<ProviderUser>> acceptProviderInvitation(
    String invitationId,
    InvitationProof proof,
  ) async {
    final res = await _post('/auth/provider/invitations/accept', {
      'invitationId': invitationId,
      ..._proofBody(proof),
    });
    if (res == null) return networkError();
    // 200 = accepted under an existing account · 201 = bare member account
    // created — BOTH carry a live flat ProviderSession.
    if (res.statusCode != 200 && res.statusCode != 201) {
      return _refused(res);
    }
    final provider = await _adoptProviderSession(_decode(res.body));
    return ApiResponse.success(provider, message: 'Invitation acceptée');
  }

  @override
  Future<ApiResponse<bool>> declineProviderInvitation(
    String invitationId,
    InvitationProof proof,
  ) async {
    final res = await _post('/auth/provider/invitations/decline', {
      'invitationId': invitationId,
      ..._proofBody(proof),
    });
    if (res == null) return networkError();
    if (res.statusCode != 200) return _refused(res);
    return ApiResponse.success(true);
  }

  Map<String, String> _proofBody(InvitationProof proof) => switch (proof) {
    GoogleInvitationProof(:final idToken) => {'idToken': idToken},
    EmailOtpInvitationProof(:final email, :final code) => {
      'email': email,
      'code': code,
    },
  };

  // ---- Android sign-up (docs/design/pro-android-signup.md §2.1, §5.2) -------
  //
  // Called only from the fenced Android code: the iOS program never reaches
  // these, so its compiler drops them (§5.2, measured by the iOS read, §8.3).
  // `_messageFor` is not changed: a refusal keeps the sign-in's sentence, and
  // the sign-up screen words the codes that are its own.

  @override
  Future<ProviderSignUpResult> signUpProviderWithGoogle(
    ProSignUpFields fields,
  ) async {
    try {
      final idToken = await _googleIdToken();
      if (idToken == null) {
        return const ProviderSignUpFailure(
          'Connexion Google impossible.',
          code: 'no_id_token',
          stage: ProSignUpStage.check,
        );
      }
      // One token, both calls: an ID token has no replay cache (§2.1).
      return await _signUpWith(
        GoogleInvitationProof(idToken),
        fields,
        () => _post('/auth/provider/google', {'idToken': idToken}),
        linkTaken: kGoogleLinkTakenMessage,
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return const ProviderSignUpFailure(
          '',
          code: 'cancelled',
          stage: ProSignUpStage.check,
        );
      }
      _reportSignInFailure('google', e.code.name);
      return const ProviderSignUpFailure(
        'Connexion Google impossible.',
        code: 'google_failed',
        stage: ProSignUpStage.check,
      );
    } catch (_) {
      _reportSignInFailure('google', 'non_plugin_error');
      return const ProviderSignUpFailure(
        'Connexion Google impossible.',
        code: 'google_failed',
        stage: ProSignUpStage.check,
      );
    }
  }

  @override
  Future<ProviderSignUpResult> signUpProviderWithEmail(
    String email,
    String code,
    ProSignUpFields fields,
  ) => _signUpWith(
    EmailOtpInvitationProof(email, code),
    fields,
    // A verify with a correct code and no account answers 404 and leaves the
    // code usable; register consumes it only when it inserts the account.
    () => _post('/auth/provider/email/otp/verify', {
      'email': email,
      'code': code,
    }),
  );

  /// The sign-in check with [proof], then — on `provider_not_found` only —
  /// register with the same [proof].
  Future<ProviderSignUpResult> _signUpWith(
    InvitationProof proof,
    ProSignUpFields fields,
    Future<http.Response?> Function() check, {
    String? linkTaken,
  }) async {
    final login = await _providerLoginResultFrom(
      await check(),
      proof: proof,
      linkTaken: linkTaken,
    );
    final provider = login.provider;
    if (provider != null) return ProviderSignUpSignedIn(provider);
    final held = login.proof;
    if (login.hasInvitations && held != null) {
      return ProviderSignUpInvited(login.invitations, held);
    }
    if (login.code != 'provider_not_found') {
      return ProviderSignUpFailure(
        login.error ?? kGenericErrorMessage,
        code: login.code,
        stage: ProSignUpStage.check,
      );
    }
    return registerProvider(proof, fields);
  }

  @override
  Future<ProviderSignUpResult> registerProvider(
    InvitationProof proof,
    ProSignUpFields fields,
  ) async {
    final res = await _post('/auth/provider/register', {
      ...fields.toJson(),
      ..._proofBody(proof),
    });
    if (res == null) {
      return const ProviderSignUpFailure(
        kNoConnectionMessage,
        code: 'network',
        stage: ProSignUpStage.register,
      );
    }
    if (res.statusCode == 201) {
      final provider = await _adoptProviderSession(_decode(res.body));
      return ProviderSignUpCreated(provider);
    }
    final refused = _refused<void>(res);
    return ProviderSignUpFailure(
      refused.error ?? kGenericErrorMessage,
      code: refused.code,
      stage: ProSignUpStage.register,
    );
  }

  @override
  Future<ProviderUser?> getCurrentProvider() async {
    if (_currentProvider != null) return _currentProvider;
    final raw = await _providerSessionStore.read();
    if (raw == null) return null;
    try {
      final session = ProviderSession.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      _currentProvider = session.provider;
      _providerToken = session.token;
      return _currentProvider;
    } catch (_) {
      await _providerSessionStore.clear();
      return null;
    }
  }

  @override
  Future<void> logoutProvider() async {
    await _providerAuthed.signOut('/auth/provider/logout');
    _currentProvider = null;
    _providerToken = null;
  }

  /// Changes what the stored provider session keeps beside its tokens —
  /// nothing when signed out, or signed out meanwhile.
  Future<void> _rewriteProviderSession(
    ProviderSession Function(ProviderSession session) change,
  ) async {
    try {
      await _providerAuthed.rewriteSession(
        (json) => change(ProviderSession.fromJson(json)).toJson(),
      );
    } catch (_) {
      /* a broken blob is repaired on the next login */
    }
  }

  // copyWith keeps the R6 salon selection alongside the membership. `null`
  // CLEARS it — the rejoin gate dropping a lost salon's shape
  // (docs/design/pro-rejoin-gate.md §2.2); read as « keep », the next cold
  // start opened as a member of that salon. The mock always did.
  @override
  Future<void> cacheProviderMembership(ProMembership? membership) =>
      _rewriteProviderSession(
        (session) => session.copyWith(
          membership: membership,
          clearMembership: membership == null,
        ),
      );

  @override
  Future<void> setSelectedProviderSalon(SalonId? salonId) =>
      _rewriteProviderSession(
        (session) => session.copyWith(
          selectedSalonId: salonId,
          clearSelectedSalon: salonId == null,
        ),
      );

  @override
  Future<SalonId?> getSelectedProviderSalon() async {
    final raw = await _providerSessionStore.read();
    if (raw == null) return null;
    try {
      return ProviderSession.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      ).selectedSalonId;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ProMembership?> getCachedProviderMembership() async {
    final raw = await _providerSessionStore.read();
    if (raw == null) return null;
    try {
      return ProviderSession.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      ).membership;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> cacheProviderSalonMarket(SalonMarket? market) =>
      _rewriteProviderSession(
        (session) => session.copyWith(
          salonMarket: market,
          clearSalonMarket: market == null,
        ),
      );

  @override
  Future<void> cacheProviderSalonFacts(SalonFacts? facts) =>
      _rewriteProviderSession(
        (session) =>
            session.copyWith(salonFacts: facts, clearSalonFacts: facts == null),
      );

  @override
  Future<SalonFacts?> getCachedProviderSalonFacts() async {
    final raw = await _providerSessionStore.read();
    if (raw == null) return null;
    try {
      return ProviderSession.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      ).salonFacts;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<SalonMarket?> getCachedProviderSalonMarket() async {
    final raw = await _providerSessionStore.read();
    if (raw == null) return null;
    try {
      return ProviderSession.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      ).salonMarket;
    } catch (_) {
      return null;
    }
  }

  // ---- helpers --------------------------------------------------------------

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  Map<String, String> _bearer(String token) => {
    'content-type': 'application/json',
    'Authorization': 'Bearer $token',
  };

  Future<http.Response?> _post(String path, Map<String, dynamic> body) => _send(
    () => _client.post(
      _uri(path),
      headers: const {'content-type': 'application/json'},
      body: jsonEncode(body),
    ),
  );

  Future<http.Response?> _send(Future<http.Response> Function() run) async {
    try {
      return await run();
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _decode(String body) =>
      jsonDecode(body) as Map<String, dynamic>;

  Future<void> _persistSession(
    User user,
    String accessToken,
    String? refreshToken,
  ) async {
    // No client-side expiry: stay logged in until logout. The short-lived
    // access token is renewed on demand by [RefreshingHttpClient] using the
    // refresh token (rotated server-side).
    final session = Session(
      token: accessToken,
      refreshToken: refreshToken,
      user: user,
    );
    await _sessionStore.save(jsonEncode(session.toJson()));
  }

  Future<void> _persistProviderSession(
    ProviderUser provider,
    String accessToken,
    String? refreshToken,
  ) async {
    final session = ProviderSession(
      token: accessToken,
      refreshToken: refreshToken,
      provider: provider,
    );
    await _providerSessionStore.save(jsonEncode(session.toJson()));
  }

  /// Maps the backend error envelope to an [ApiResponse] error, preserving the
  /// machine `code` so callers branch exactly as they do with the mock.

  /// A refusal, worded: this service's codes keep their sentences, anything
  /// else is the generic one (docs/design/app-failure-messages.md §2.1).
  ApiResponse<T> _refused<T>(http.Response res) =>
      errorFromResponse(res, messageFor: _messageFor);

  /// The codes with words of their own; anything else is the generic sentence
  /// (`errorFromResponse`).
  String? _messageFor(String? code) {
    switch (code) {
      // L2: the one error on this surface the user can actually resolve — so it
      // says WHAT to do. A bare « échec » leaves them with an account they
      // cannot close and no idea why.
      case 'future_bookings':
        return 'Annulez vos rendez-vous à venir avant de supprimer votre '
            'compte.';
      case 'otp_none':
        return 'Aucun code actif. Demandez un nouveau code.';
      case 'otp_expired':
        return 'Code expiré. Demandez un nouveau code.';
      case 'otp_locked':
        return 'Trop de tentatives. Demandez un nouveau code.';
      case 'otp_invalid':
        return 'Code incorrect.';
      case 'otp_resend_limit':
        return 'Trop de demandes de code. Réessayez plus tard.';
      case 'invalid_phone':
      case 'invalid_input':
        return 'Numéro ou code invalide.';
      case 'provider_not_found':
        return kNoProAccountMessage;
      case 'provider_exists':
        return 'Un compte existe déjà pour ce numéro. Connectez-vous.';
      case 'invalid_email':
        return 'E-mail invalide.';
      case 'invalid_token':
      case 'token_rejected':
        return 'Connexion impossible. Réessayez.';
      case 'account_suspended':
        return 'Compte suspendu.';
      case 'auth_method_disabled':
        return 'Méthode de connexion indisponible.';
      case 'invitation_expired':
        return 'Cette invitation a expiré. Demandez au salon de la renvoyer.';
      // B16.3 — the address change (account-email-change.md §3.1, §5.4).
      case 'email_taken':
        return kEmailTakenMessage;
      case 'email_unchanged':
        return 'C’est déjà votre adresse.';
      // Only an older build, or a client that edits the address in « Modifier
      // le profil »: this one cannot (`updateUser` has no `email`).
      case 'email_change_requires_code':
        return 'Changez votre adresse e-mail avec « Modifier » : un code vous '
            'sera envoyé.';
      case 'current_otp_none':
        return 'Aucun code actif pour votre adresse actuelle. Demandez un '
            'nouveau code.';
      case 'current_otp_expired':
        return 'Le code de votre adresse actuelle a expiré. Demandez un '
            'nouveau code.';
      case 'current_otp_locked':
        return 'Trop de tentatives pour le code de votre adresse actuelle. '
            'Demandez un nouveau code.';
      case 'current_otp_invalid':
        return 'Code de votre adresse actuelle incorrect.';
      case 'rate_limited':
        return 'Trop de tentatives. Réessayez plus tard.';
      // The stores' review account keeps its address, which is in their notes
      // (docs/design/client-review-account.md §5.4).
      case 'demo_account_locked':
        return demoAccountLockedMessage;
      default:
        return null;
    }
  }
}
