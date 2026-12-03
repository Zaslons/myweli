import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/pro_membership.dart';
import 'package:myweli/models/provider_login_result.dart';
import 'package:myweli/models/salon_market.dart';
import 'package:myweli/models/team_member.dart';
import 'package:myweli/services/api/api_auth_service.dart';
import 'package:myweli/services/interfaces/session_store.dart';

const _phone = '+2250707010101';

Map<String, dynamic> _providerJson() => {
  'id': 'provider_1',
  'phoneNumber': _phone,
  'name': null,
  'businessName': 'Élégance',
  'businessType': 'salon',
  'email': null,
  'address': null,
  'verificationStatus': 'pending',
  'rejectionReason': null,
  'kycDocs': const <Map<String, dynamic>>[],
  'createdAt': DateTime(2026).toIso8601String(),
  'providerId': 'provider1',
};

Map<String, dynamic> _userJson() => {
  'id': 'user_1',
  'phoneNumber': _phone,
  'name': null,
  'email': null,
  'avatarUrl': null,
  'createdAt': DateTime(2026).toIso8601String(),
};

http.Response _verifyOk() => http.Response(
  jsonEncode({
    'tokens': {
      'accessToken': 'access-123',
      'refreshToken': 'refresh-123',
      'expiresAt': DateTime(2026).toIso8601String(),
    },
    'user': _userJson(),
  }),
  200,
);

void main() {
  test('sendOtp returns the dev code on 202', () async {
    final client = MockClient((req) async {
      expect(req.url.path, '/auth/otp/request');
      return http.Response(
        jsonEncode({'expiresInSeconds': 300, 'devCode': '123456'}),
        202,
      );
    });
    final service = ApiAuthService(client: client, baseUrl: 'http://x');

    final res = await service.sendOtp(_phone);

    expect(res.success, isTrue);
    expect(res.data, '123456');
  });

  test('verifyOtp stores the session and exposes the user', () async {
    final client = MockClient((req) async => _verifyOk());
    final service = ApiAuthService(
      client: client,
      baseUrl: 'http://x',
      sessionStore: InMemorySessionStore(),
    );

    final res = await service.verifyOtp(_phone, '123456');

    expect(res.success, isTrue);
    expect(res.data!.id, 'user_1');
    expect((await service.getCurrentUser())!.id, 'user_1');
  });

  test('verifyOtp surfaces the backend error code unchanged', () async {
    final client = MockClient(
      (req) async => http.Response(jsonEncode({'error': 'otp_invalid'}), 400),
    );
    final service = ApiAuthService(client: client, baseUrl: 'http://x');

    final res = await service.verifyOtp(_phone, '000000');

    expect(res.success, isFalse);
    expect(res.code, 'otp_invalid');
  });

  test('updateUser PATCHes /me with the bearer token', () async {
    String? authHeader;
    final client = MockClient((req) async {
      if (req.url.path == '/auth/otp/verify') return _verifyOk();
      // /me PATCH
      authHeader = req.headers['Authorization'] ?? req.headers['authorization'];
      final updated = _userJson()..['name'] = 'Awa';
      return http.Response(jsonEncode(updated), 200);
    });
    final service = ApiAuthService(client: client, baseUrl: 'http://x');
    await service.verifyOtp(_phone, '123456');

    final res = await service.updateUser(name: 'Awa');

    expect(res.success, isTrue);
    expect(res.data!.name, 'Awa');
    expect(authHeader, 'Bearer access-123');
  });

  test(
    'verifyOtp persists the refresh token for later silent refresh',
    () async {
      final store = InMemorySessionStore();
      final client = MockClient((req) async => _verifyOk());
      final service = ApiAuthService(
        client: client,
        baseUrl: 'http://x',
        sessionStore: store,
      );

      await service.verifyOtp(_phone, '123456');

      final stored = jsonDecode((await store.read())!) as Map<String, dynamic>;
      expect(stored['token'], 'access-123');
      expect(stored['refreshToken'], 'refresh-123');
    },
  );

  test(
    'updateUser silently refreshes on a 401, then retries and rotates',
    () async {
      final store = InMemorySessionStore();
      var refreshed = false;
      final client = MockClient((req) async {
        if (req.url.path == '/auth/otp/verify') return _verifyOk();
        if (req.url.path == '/auth/refresh') {
          refreshed = true;
          return http.Response(
            jsonEncode({
              'accessToken': 'access-456',
              'refreshToken': 'refresh-456',
              'expiresAt': DateTime(2030).toIso8601String(),
            }),
            200,
          );
        }
        // /me PATCH: reject the stale token once, accept the refreshed one.
        final auth =
            req.headers['Authorization'] ?? req.headers['authorization'];
        if (auth == 'Bearer access-456') {
          return http.Response(jsonEncode(_userJson()..['name'] = 'Awa'), 200);
        }
        return http.Response(jsonEncode({'error': 'unauthorized'}), 401);
      });
      final service = ApiAuthService(
        client: client,
        baseUrl: 'http://x',
        sessionStore: store,
      );
      await service.verifyOtp(_phone, '123456');

      final res = await service.updateUser(name: 'Awa');

      expect(res.success, isTrue);
      expect(res.data!.name, 'Awa');
      expect(refreshed, isTrue);
      final stored = jsonDecode((await store.read())!) as Map<String, dynamic>;
      expect(stored['token'], 'access-456'); // rotated
      expect(stored['refreshToken'], 'refresh-456');
      expect((stored['user'] as Map)['name'], 'Awa'); // profile update kept
    },
  );

  // « Confirmer » shows the account's number back: what the website changed is
  // on the server only (docs/design/client-phone-for-salon.md §17.2).
  group('refreshCurrentUser', () {
    const other = '+2250700000202';

    /// Signs in with [_phone], then answers `GET /me` with [read].
    Future<(ApiAuthService, InMemorySessionStore, List<String>)> signedIn(
      Future<http.Response> Function() read,
    ) async {
      final store = InMemorySessionStore();
      final asked = <String>[];
      final service = ApiAuthService(
        client: MockClient((req) async {
          if (req.url.path == '/auth/otp/verify') return _verifyOk();
          if (req.url.path != '/me') return http.Response('{}', 200);
          asked.add('${req.method} ${req.headers['Authorization']}');
          return req.method == 'GET'
              ? read()
              : http.Response(
                  jsonEncode(
                    _userJson()
                      ..['phoneNumber'] =
                          (jsonDecode(req.body) as Map)['phone'],
                  ),
                  200,
                );
        }),
        baseUrl: 'http://x',
        sessionStore: store,
      );
      await service.verifyOtp(_phone, '123456');
      return (service, store, asked);
    }

    http.Response me(String? phone) =>
        http.Response(jsonEncode(_userJson()..['phoneNumber'] = phone), 200);

    Future<Object?> storedPhone(InMemorySessionStore store) async =>
        ((jsonDecode((await store.read())!) as Map)['user']
            as Map)['phoneNumber'];

    test('reads /me, and keeps the answer: changed or removed', () async {
      for (final phone in [other, null]) {
        final (service, store, asked) = await signedIn(() async => me(phone));
        final res = await service.refreshCurrentUser();
        expect(asked, ['GET Bearer access-123']);
        expect(res.data!.phoneNumber, phone);
        expect((await service.getCurrentUser())!.phoneNumber, phone);
        expect(await storedPhone(store), phone);
        final stored = jsonDecode((await store.read())!) as Map;
        expect(stored['token'], 'access-123', reason: 'still signed in');
      }
    });

    test('a failure changes nothing', () async {
      for (final failure in <Future<http.Response> Function()>[
        () async => throw Exception('down'),
        () async => http.Response('{"error":"internal"}', 500),
        () async => http.Response('<html>', 200),
      ]) {
        final (service, store, _) = await signedIn(failure);
        expect((await service.refreshCurrentUser()).success, isFalse);
        expect((await service.getCurrentUser())!.phoneNumber, _phone);
        expect(await storedPhone(store), _phone);
      }
    });

    test('signed out: the server is not asked', () async {
      var asked = 0;
      final service = ApiAuthService(
        client: MockClient((_) async {
          asked++;
          return me(other);
        }),
        baseUrl: 'http://x',
        sessionStore: InMemorySessionStore(),
      );
      expect((await service.refreshCurrentUser()).success, isFalse);
      expect(asked, 0);
    });

    test(
      'an edit made here while it was out wins: the read may be older',
      () async {
        final held = Completer<http.Response>();
        final (service, store, asked) = await signedIn(() => held.future);
        final reading = service.refreshCurrentUser();
        await pumpEventQueue();
        expect(asked, hasLength(1), reason: 'the scenario: it is out');
        await service.updateUser(phone: other);
        held.complete(me(_phone));
        expect((await reading).data!.phoneNumber, other);
        expect((await service.getCurrentUser())!.phoneNumber, other);
        expect(await storedPhone(store), other);
      },
    );

    // « Confirmer » opened, then pressed: two reads, on a bad network.
    test(
      'two reads out: the one asked last wins, whichever answers last',
      () async {
        for (final firstAnswersFirst in [true, false]) {
          final held = [Completer<http.Response>(), Completer<http.Response>()];
          var n = 0;
          final (service, store, asked) = await signedIn(
            () => held[n++].future,
          );
          final first = service.refreshCurrentUser();
          await pumpEventQueue();
          final second = service.refreshCurrentUser();
          await pumpEventQueue();
          expect(asked, hasLength(2), reason: 'the scenario: both are out');
          void answerFirst() => held[0].complete(me(null));
          if (firstAnswersFirst) answerFirst();
          await pumpEventQueue();
          held[1].complete(me(other));
          expect((await second).data!.phoneNumber, other);
          if (!firstAnswersFirst) answerFirst();
          await first;
          expect((await service.getCurrentUser())!.phoneNumber, other);
          expect(await storedPhone(store), other);
        }
      },
    );

    test('signed out while it was out: it signs nobody back in', () async {
      final held = Completer<http.Response>();
      final (service, store, asked) = await signedIn(() => held.future);
      final reading = service.refreshCurrentUser();
      await pumpEventQueue();
      expect(asked, hasLength(1), reason: 'the scenario: it is out');
      await service.logout();
      held.complete(me(other));
      await reading;
      expect(await service.getCurrentUser(), isNull);
      expect(await store.read(), isNull);
    });
  });

  test('a transport failure becomes a friendly error', () async {
    final client = MockClient((req) async => throw Exception('down'));
    final service = ApiAuthService(client: client, baseUrl: 'http://x');

    final res = await service.sendOtp(_phone);

    expect(res.success, isFalse);
    expect(res.error, isNotNull);
  });

  // The session tests sign in by e-mail: the Pro phone sign-in they used to
  // go through is gone (B8.5, docs/design/product-questions-batch8.md §2.5).
  test(
    'verifyProviderEmailOtp persists the provider session and restores it',
    () async {
      final store = InMemorySessionStore();
      final client = MockClient((req) async {
        expect(req.url.path, '/auth/provider/email/otp/verify');
        return http.Response(
          jsonEncode({
            'provider': _providerJson(),
            'accessToken': 'prov-123',
            'refreshToken': 'prov-refresh-123',
            'expiresAt': DateTime(2030).toIso8601String(),
          }),
          200,
        );
      });
      final service = ApiAuthService(
        client: client,
        baseUrl: 'http://x',
        providerSessionStore: store,
      );

      final res = await service.verifyProviderEmailOtp('salon@x.com', '123456');

      expect(res.signedIn, isTrue);
      expect(res.provider!.id, 'provider_1');
      // Persisted under the provider store (incl. the refresh token for silent
      // refresh), and restorable after a cold start.
      final stored = jsonDecode((await store.read())!) as Map<String, dynamic>;
      expect(stored['token'], 'prov-123');
      expect(stored['refreshToken'], 'prov-refresh-123');
      final restored = await ApiAuthService(
        // Restoring reads the store only; any request here is a defect.
        client: MockClient((req) async => fail('unexpected request: $req')),
        baseUrl: 'http://x',
        providerSessionStore: store,
      ).getCurrentProvider();
      expect(restored!.id, 'provider_1');
    },
  );

  test('verifyProviderEmailOtp surfaces provider_not_found', () async {
    final client = MockClient(
      (req) async =>
          http.Response(jsonEncode({'error': 'provider_not_found'}), 404),
    );
    final service = ApiAuthService(client: client, baseUrl: 'http://x');

    final res = await service.verifyProviderEmailOtp('salon@x.com', '000000');

    expect(res.signedIn, isFalse);
    expect(res.code, 'provider_not_found');
  });

  test('logoutProvider clears the persisted provider session', () async {
    final store = InMemorySessionStore();
    final client = MockClient(
      (req) async => http.Response(
        jsonEncode({'provider': _providerJson(), 'accessToken': 'prov-123'}),
        200,
      ),
    );
    final service = ApiAuthService(
      client: client,
      baseUrl: 'http://x',
      providerSessionStore: store,
    );
    await service.verifyProviderEmailOtp('salon@x.com', '123456');

    await service.logoutProvider();

    expect(await store.read(), isNull);
    expect(await service.getCurrentProvider(), isNull);
  });

  // docs/design/pro-rejoin-gate.md §2.2: the rejoin gate drops the lost
  // salon's cached shape. `null` used to be read as « keep what is there »,
  // so the stored session went on shaping the next cold start as a member of
  // a salon the account had lost — while the mock, which tests run on,
  // cleared it.
  test('cacheProviderMembership(null) CLEARS the cached membership — the '
      'salon selection kept', () async {
    final store = InMemorySessionStore();
    final client = MockClient(
      (req) async => http.Response(
        jsonEncode({'provider': _providerJson(), 'accessToken': 'prov-123'}),
        200,
      ),
    );
    final service = ApiAuthService(
      client: client,
      baseUrl: 'http://x',
      providerSessionStore: store,
    );
    await service.verifyProviderEmailOtp('salon@x.com', '123456');
    await service.cacheProviderMembership(
      const ProMembership(
        role: TeamRole.reception,
        capabilities: {},
        salonId: SalonId('salon_1'),
        salonName: 'Salon Excellence',
      ),
    );
    await service.setSelectedProviderSalon(SalonId('salon_1'));
    expect((await service.getCachedProviderMembership())?.salonId, 'salon_1');

    await service.cacheProviderMembership(null);

    expect(await service.getCachedProviderMembership(), isNull);
    expect(await service.getSelectedProviderSalon(), 'salon_1');
    expect(await service.getCurrentProvider(), isNotNull);
  });

  // docs/design/pro-app-salon-not-loaded.md §3.1: the salon's market facts
  // ride the session next to the membership, so a cold start whose
  // GET /me/provider fails still knows the salon's clock.
  group('the salon market facts', () {
    const lbv = SalonMarket(
      salonId: SalonId('salon_1'),
      timezone: 'Africa/Libreville',
      currency: 'XAF',
      countryCode: 'GA',
      areaId: 'ga-libreville',
    );

    ApiAuthService serviceOn(SessionStore store) => ApiAuthService(
      client: MockClient(
        (req) async => http.Response(
          jsonEncode({'provider': _providerJson(), 'accessToken': 'prov-123'}),
          200,
        ),
      ),
      baseUrl: 'http://x',
      providerSessionStore: store,
    );

    test('survive a restart, and the membership written after them', () async {
      final store = InMemorySessionStore();
      final service = serviceOn(store);
      await service.verifyProviderEmailOtp('salon@x.com', '123456');
      await service.cacheProviderSalonMarket(lbv);
      await service.cacheProviderMembership(
        const ProMembership(
          role: TeamRole.owner,
          capabilities: {},
          salonId: SalonId('salon_1'),
          salonName: 'Salon Excellence',
        ),
      );

      // A new service on the same store = the app starting again.
      final restarted = serviceOn(store);
      expect(await restarted.getCachedProviderSalonMarket(), lbv);
      expect(
        (await restarted.getCachedProviderMembership())?.salonId,
        'salon_1',
      );
    });

    test('null CLEARS them — the membership kept', () async {
      final store = InMemorySessionStore();
      final service = serviceOn(store);
      await service.verifyProviderEmailOtp('salon@x.com', '123456');
      await service.cacheProviderMembership(
        const ProMembership(
          role: TeamRole.owner,
          capabilities: {},
          salonId: SalonId('salon_1'),
          salonName: 'Salon Excellence',
        ),
      );
      await service.cacheProviderSalonMarket(lbv);

      await service.cacheProviderSalonMarket(null);

      expect(await service.getCachedProviderSalonMarket(), isNull);
      expect(await service.getCachedProviderMembership(), isNotNull);
    });

    test('signed out: nothing to cache into, nothing to read', () async {
      final store = InMemorySessionStore();
      final service = serviceOn(store);
      await service.cacheProviderSalonMarket(lbv);
      expect(await store.read(), isNull);
      expect(await service.getCachedProviderSalonMarket(), isNull);
    });

    test('a session stored before they existed reads with none', () async {
      final store = InMemorySessionStore();
      await store.save(
        jsonEncode({
          'token': 'prov-123',
          'refreshToken': 'r',
          'provider': _providerJson(),
          'membership': {
            'role': 'owner',
            'capabilities': <String>[],
            'salonId': 'salon_1',
            'salonName': 'Salon Excellence',
          },
        }),
      );
      final service = serviceOn(store);

      expect(await service.getCachedProviderSalonMarket(), isNull);
      expect((await service.getCachedProviderMembership())?.salonId, 'salon_1');
    });
  });

  _googleTests();
}

// ---------------------------------------------------------------------------
// The Google paths — testable for the first time.
//
// Before the v7 migration this service constructed `GoogleSignIn` inline, so no
// test in this repo executed a single line of these three methods. That is
// precisely why the cancel contract could have been broken silently: v7 turned
// the user closing the sheet from a null return into a THROW, and the bare
// `catch (_)` would have reported it as `google_failed` — a red banner on the
// most common non-happy path in the whole login flow.
//
// The contract, from docs/design/app-auth-social.md: **Google-cancel is
// SILENT.** The providers suppress the banner only for code `cancelled` with an
// empty message; every other code paints red.
// ---------------------------------------------------------------------------

/// Cancellation as v7 signals it.
Future<String?> _cancelled() async =>
    throw const GoogleSignInException(code: GoogleSignInExceptionCode.canceled);

/// Any other SDK failure — a misconfiguration, no network, Play Services.
Future<String?> _sdkFailure() async => throw const GoogleSignInException(
  code: GoogleSignInExceptionCode.unknownError,
);

/// Signed in, but Google returned no ID token — distinct from a cancel, and
/// the distinction the pro paths used to lose.
Future<String?> _noToken() async => null;

Future<String?> _token() async => 'google-id-token-abc';

/// Asserts by existing: any HTTP on a refusal path is the bug.
http.Client _neverCalled() => MockClient(
  (req) async => throw StateError('unexpected HTTP call to ${req.url}'),
);

void _googleTests() {
  group('signInWithGoogle', () {
    test('a cancel is SILENT — empty message, and no request', () async {
      final service = ApiAuthService(
        client: _neverCalled(),
        baseUrl: 'http://x',
        googleIdToken: _cancelled,
      );
      final res = await service.signInWithGoogle();
      expect(res.success, isFalse);
      expect(res.code, 'cancelled');
      expect(
        res.error,
        isEmpty,
        reason: 'a non-empty message is what paints the red banner',
      );
    });

    test('any OTHER SDK failure is not silent', () async {
      final service = ApiAuthService(
        client: _neverCalled(),
        baseUrl: 'http://x',
        googleIdToken: _sdkFailure,
      );
      final res = await service.signInWithGoogle();
      expect(res.code, 'google_failed');
      expect(res.error, isNotEmpty);
    });

    test('signed in without a token is its own code', () async {
      final service = ApiAuthService(
        client: _neverCalled(),
        baseUrl: 'http://x',
        googleIdToken: _noToken,
      );
      final res = await service.signInWithGoogle();
      expect(res.code, 'no_id_token');
      expect(res.error, isNotEmpty);
    });

    test('the happy path posts the token and parses the session', () async {
      Map<String, dynamic>? sent;
      final client = MockClient((req) async {
        expect(req.url.path, '/auth/google');
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return _verifyOk();
      });
      final service = ApiAuthService(
        client: client,
        baseUrl: 'http://x',
        googleIdToken: _token,
      );
      final res = await service.signInWithGoogle();
      expect(res.success, isTrue, reason: res.error);
      expect(sent, {
        'idToken': 'google-id-token-abc',
      }, reason: 'the wire shape the backend verifies — unchanged by v7');
    });
  });

  group('signInProviderWithGoogle', () {
    test('a cancel is SILENT', () async {
      final service = ApiAuthService(
        client: _neverCalled(),
        baseUrl: 'http://x',
        googleIdToken: _cancelled,
      );
      final res = await service.signInProviderWithGoogle();
      expect(res.code, 'cancelled');
      expect(res.error, isEmpty);
    });

    test('no token is NO LONGER disguised as a cancel', () async {
      // The deliberate behaviour change. The old helper returned `String?` for
      // both outcomes and the caller reported `cancelled`, so a genuine token
      // failure showed the user nothing at all.
      final service = ApiAuthService(
        client: _neverCalled(),
        baseUrl: 'http://x',
        googleIdToken: _noToken,
      );
      final res = await service.signInProviderWithGoogle();
      expect(res.code, 'no_id_token');
      expect(
        res.error,
        isNotEmpty,
        reason: 'silence on a real failure was the bug',
      );
    });

    test('the 202 bridge carries the very token just verified', () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/auth/provider/google');
        return http.Response(
          jsonEncode({
            'invitations': [
              {
                'id': 'inv1',
                'providerId': 'provider1',
                'salonName': 'Élégance',
                'role': 'manager',
                'invitedBy': 'Awa',
                'createdAt': DateTime(2026).toIso8601String(),
              },
            ],
          }),
          202,
        );
      });
      final service = ApiAuthService(
        client: client,
        baseUrl: 'http://x',
        googleIdToken: _token,
      );
      final res = await service.signInProviderWithGoogle();
      expect(res.hasInvitations, isTrue, reason: res.error);
      expect(
        (res.proof! as GoogleInvitationProof).idToken,
        'google-id-token-abc',
        reason: 'accept re-proves identity with this exact token',
      );
    });
  });
}
