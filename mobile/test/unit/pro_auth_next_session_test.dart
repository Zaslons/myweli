import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/access/pro_access_guard.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/provider_login_result.dart';
import 'package:myweli/models/provider_session.dart';
import 'package:myweli/models/provider_user.dart';
import 'package:myweli/models/team_member.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/services/api/api_auth_service.dart';
import 'package:myweli/services/api/api_pro_service.dart';
import 'package:myweli/services/interfaces/session_store.dart';
import 'package:myweli/services/mock/mock_data.dart';

/// docs/design/pro-account-scope.md §12 on the services production uses: the
/// salon a signed-out person's answer brings never reaches the session the
/// phone keeps for the next one. What the provider itself does with a late
/// answer, call by call: `pro_auth_late_answers_test.dart`.

const _salonA = SalonId('salon-a');
const _salonB = SalonId('salon-b');

ProviderUser _person(String id) => ProviderUser(
  id: id,
  phoneNumber: '',
  businessName: '',
  businessType: BusinessType.other,
  createdAt: DateTime.utc(2026),
);

String _session(ProviderUser who) => jsonEncode(
  ProviderSession(
    token: 'access-${who.id}',
    refreshToken: 'refresh-${who.id}',
    provider: who,
  ).toJson(),
);

http.Response _in(SalonId id, TeamRole role) => http.Response(
  jsonEncode({
    'provider': MockData.providers.first
        .copyWith(id: id, name: 'Le salon $id')
        .toJson(),
    'membership': {'role': role.name, 'capabilities': <String>[]},
  }),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// The real service, signing in without Google's sheet.
class _Auth extends ApiAuthService {
  _Auth({required super.client, required this._store})
    : super(baseUrl: 'http://x', providerSessionStore: _store);

  final SessionStore _store;
  late ProviderUser next;

  @override
  Future<ProviderLoginResult> signInProviderWithGoogle() async {
    await _store.save(_session(next));
    return ProviderLoginResult.signedIn(next);
  }
}

class _Push extends Fake implements PushRegistration {
  @override
  Future<void> registerIfGranted() async {}
  @override
  Future<void> unregister() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => ProAccessGuard.onForbidden = null);

  test('Awa\'s cold start still reading her salon, she signs out and Binta '
      'signs in: Binta\'s session keeps Binta\'s salon', () async {
    final awa = _person('awa');
    final binta = _person('binta');
    final store = InMemorySessionStore();
    final asked = Completer<void>();
    final answer = Completer<http.Response>();
    final client = MockClient((req) async {
      if (req.url.path == '/me/salons') {
        return http.Response('{"items":[]}', 200);
      }
      // The sign-out, asked of the server.
      if (req.url.path != '/me/provider') return http.Response('', 204);
      final token = req.headers['authorization'];
      if (token == 'Bearer access-binta') {
        return _in(_salonB, TeamRole.reception);
      }
      expect(token, 'Bearer access-awa');
      asked.complete();
      return answer.future;
    });
    final auth = _Auth(client: client, store: store)..next = binta;
    serviceLocator
      ..authService = auth
      ..proService = ApiProService(
        client: client,
        baseUrl: 'http://x',
        providerSessionStore: store,
      )
      ..proPushRegistration = _Push();
    await store.save(_session(awa));
    final pro = ProAuthProvider(
      router: GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => const SizedBox())],
      ),
    );
    await asked.future;

    await pro.logout();
    final signedIn = pro.signInWithGoogle();
    // Long enough for Binta's own answer, had she asked for one.
    await pumpEventQueue();
    answer.complete(_in(_salonA, TeamRole.manager));
    expect(await signedIn, isTrue);
    await pro.ready;
    await pumpEventQueue();

    expect(pro.activeSalonId, _salonB);
    final kept = ProviderSession.fromJson(
      jsonDecode((await store.read())!) as Map<String, dynamic>,
    );
    expect(kept.provider.id, 'binta');
    expect(kept.membership?.salonId, _salonB);
    expect(kept.membership?.role, TeamRole.reception);
    expect(kept.salonMarket?.salonId, _salonB);
    expect(kept.salonFacts?.salonId, _salonB);
  });
}
