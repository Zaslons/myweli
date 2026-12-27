import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/services/admin/admin_response.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/interfaces/session_store.dart';

import '../support/admin_clients_fixtures.dart';

/// The client routes as the console calls them
/// (docs/design/admin-clients-page-erase.md §3, §5.2, §8.5 item 2): their
/// paths, their bodies, each refusal's sentence, and which failure is « no
/// answer ».
void main() {
  late InMemorySessionStore store;
  late List<http.Request> asked;
  late Future<http.Response> Function(http.Request) server;
  late AdminService service;

  final id = ClientId('a/b c%');
  const path = '/admin/users/a%2Fb%20c%25';

  http.Response json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );

  Future<AdminResponse<void>> erase({
    EraseReason reason = EraseReason.supportRequest,
    String? caseRef = 'SUP-12',
  }) => service.eraseClient(
    id,
    confirmEmail: ' $kClientEmail ',
    reason: reason,
    caseRef: caseRef,
    password: ' typed by a test ',
  );

  setUp(() async {
    store = InMemorySessionStore();
    await store.save(jsonEncode({'token': 't', 'refreshToken': 'r'}));
    asked = [];
    server = (_) async => json({});
    service = AdminService(
      client: MockClient((r) {
        asked.add(r);
        return server(r);
      }),
      baseUrl: 'http://x',
      store: store,
    );
  });

  String sent() => '${asked.single.method} ${asked.single.url.path}';
  Object? body() => jsonDecode(asked.single.body);

  group('what is sent', () {
    test('the list', () async {
      server = (_) async => json(clientsPage(total: 51));
      final res = await service.clients(status: 'banned', q: ' awa ', page: 2);
      expect(sent(), 'GET /admin/users');
      expect(asked.single.url.queryParameters, {
        'page': '2',
        'pageSize': '50',
        'status': 'banned',
        'q': 'awa',
      });
      expect(res.data!.total, 51);
    });

    test('the list of the shared numbers: `phone=shared`, sent only when '
        'asked, and the rows’ counts are read', () async {
      server = (_) async => json(clientsPage(alsoOn: {'user_1': 2}));
      final res = await service.clients(sharedPhone: true, q: 'awa');
      expect(asked.single.url.queryParameters, {
        'page': '1',
        'pageSize': '50',
        'phone': 'shared',
        'q': 'awa',
      });
      expect(res.data!.phoneAlsoOn, {'user_1': 2});

      asked.clear();
      await service.clients();
      await service.clients(status: 'active');
      for (final request in asked) {
        expect(
          request.url.queryParameters.containsKey('phone'),
          isFalse,
          reason: request.url.query,
        );
      }
      expect(asked, hasLength(2), reason: 'the two were asked');
    });

    test('a client’s page: its id is one segment', () async {
      server = (_) async => json(clientDetailJson());
      expect((await service.clientDetail(id)).success, isTrue);
      expect(sent(), 'GET $path');
    });

    test('the lookup: the address is in the body, never in the URL', () async {
      server = (_) async => json(clientLookupJson());
      expect((await service.findClient(' $kClientEmail ')).success, isTrue);
      expect(sent(), 'POST /admin/users/lookup');
      expect(asked.single.url.hasQuery, isFalse);
      expect(body(), {'email': kClientEmail});
    });

    test('a ban, with its reason or without', () async {
      server = (_) async => json(clientStatusJson());
      final res = await service.banClient(id, reason: ' spam ');
      expect(sent(), 'POST $path/ban');
      expect(body(), {'reason': 'spam'});
      expect(res.data!.client.isBanned, isTrue);

      asked.clear();
      await service.banClient(id, reason: '  ');
      expect(body(), <String, Object>{});
    });

    test('a reactivation', () async {
      server = (_) async => json(clientStatusJson(status: 'active'));
      expect((await service.unbanClient(id)).success, isTrue);
      expect(sent(), 'POST $path/unban');
    });

    test('an erase: a DELETE with its body; the password is not '
        'trimmed', () async {
      server = (_) async => http.Response('', 204);
      expect((await erase()).success, isTrue);
      expect(sent(), 'DELETE $path/erase');
      expect(asked.single.headers['Authorization'], 'Bearer t');
      expect(asked.single.headers['content-type'], contains('json'));
      expect(body(), {
        'confirmEmail': kClientEmail,
        'reason': 'support_request',
        'caseRef': 'SUP-12',
        'password': ' typed by a test ',
      });
    });

    test('a test account’s erase sends no reference, whatever the field '
        'holds', () async {
      server = (_) async => http.Response('', 204);
      await erase(reason: EraseReason.testAccount);
      expect((body()! as Map).containsKey('caseRef'), isFalse);
      expect((body()! as Map)['reason'], 'test_account');
    });

    test('a dispute', () async {
      server = (_) async => json({'id': 'd1', 'status': 'open'});
      final res = await service.openDispute('a1', ' Acompte ');
      expect(sent(), 'POST /admin/disputes');
      expect(body(), {'appointmentId': 'a1', 'reason': 'Acompte'});
      expect(res.data, 'd1');
    });
  });

  group('each code’s sentence', () {
    const sentences = {
      'note_too_long': 'Le motif dépasse 500 caractères.',
      'demo_account_locked':
          'Compte de revue des stores : il ne peut être ni banni ni effacé '
          'ici.',
      'confirmation_mismatch': 'Ce n’est pas l’adresse de ce compte.',
      'wrong_password':
          'Mot de passe incorrect. Après 5 erreurs, la connexion à la console '
          'est bloquée 15 minutes.',
      'locked_out': 'Trop de tentatives. Réessayez plus tard.',
      'throttle_unavailable':
          'Service momentanément indisponible. Réessayez dans un instant.',
      'email_unverified':
          'L’adresse de ce compte n’est pas vérifiée : elle ne prouve pas qui '
          'demande. Effacement refusé pour ce motif.',
      'dispute_already_open': 'Un litige est déjà ouvert pour ce rendez-vous.',
      'forbidden': 'Action non autorisée.',
      'invalid_body': 'Données invalides.',
      'invalid_input': 'Données invalides.',
      'network': kNoConnectionMessage,
      'session_unavailable': kGenericErrorMessage,
      'unauthorized': kGenericErrorMessage,
      'bad_response': kGenericErrorMessage,
      'anything_else': kGenericErrorMessage,
    };
    for (final MapEntry(key: code, value: sentence) in sentences.entries) {
      test(code, () {
        expect(AdminService.clientSentenceFor(code), sentence);
      });
    }
    test('« not_found » is the shared one; nothing is the generic one', () {
      expect(
        AdminService.clientSentenceFor('not_found'),
        AdminService.sentenceFor('not_found'),
      );
      expect(AdminService.clientSentenceFor(null), kGenericErrorMessage);
    });

    test('the reads use it, for a refusal and for an answer that is not '
        'one', () async {
      server = (_) async => refusal(400, 'note_too_long');
      expect(
        (await service.clients()).error,
        'Le motif dépasse 500 caractères.',
      );
      server = (_) async => http.Response('<html>', 200);
      final res = await service.clientDetail(id);
      expect((res.code, res.error), ('bad_response', kGenericErrorMessage));
      expect(res.isUnanswered, isFalse);
    });
  });

  group('what sits beside a refusal’s code', () {
    test('the bookings, the disputes, the dispute already open', () async {
      server = (_) async => refusal(409, 'future_bookings', {
        'bookings': [bookingJson()],
        'total': 21,
      });
      final bookings = await erase();
      expect(bookings.code, 'future_bookings');
      expect(bookings.details['total'], 21);
      expect(AdminBooking.listOf(bookings.details['bookings']).single.id, 'a1');

      server = (_) async => refusal(409, 'open_dispute', {
        'disputes': [openDisputeJson()],
      });
      final disputes = await erase();
      expect(
        AdminOpenDispute.listOf(disputes.details['disputes']).single.id,
        'd1',
      );

      server = (_) async =>
          refusal(409, 'dispute_already_open', {'disputeId': 'd7'});
      final open = await service.openDispute('a1', 'x');
      expect(open.code, 'dispute_already_open');
      expect(open.details['disputeId'], 'd7');
    });
  });

  // --- « no answer » -----------------------------------------------------------

  final writes = <String, Future<AdminResponse<Object?>> Function()>{
    'ban': () => service.banClient(id),
    'unban': () => service.unbanClient(id),
    'erase': erase,
    'dispute': () => service.openDispute('a1', 'x'),
  };

  Future<http.Response> drop() async =>
      throw http.ClientException('dropped (scripted)');
  bool renews(http.Request r) => r.url.path == '/admin/auth/refresh';
  final expired = refusal(401, 'unauthorized');
  final renewed = json({'accessToken': 't2', 'refreshToken': 'r2'});

  for (final MapEntry(key: name, value: write) in writes.entries) {
    group('$name — no answer', () {
      void unanswered(AdminResponse<Object?> res) {
        expect(res.success, isFalse);
        expect(res.isUnanswered, isTrue, reason: 'read ${res.code}');
        expect(res.error, kMaybeSavedMessage);
      }

      void refused(AdminResponse<Object?> res, String code, String sentence) {
        expect(res.success, isFalse);
        expect((res.code, res.error), (code, sentence));
        expect(res.isUnanswered, isFalse);
      }

      for (final (what, answer) in <(String, Future<http.Response> Function())>[
        ('the connection drops', drop),
        ('a 500', () async => refusal(500, 'internal_error')),
        ('a page of HTML, 502', () async => http.Response('<html>', 502)),
        ('given up on, 504', () async => refusal(504, 'no_answer')),
        ('a 200 nobody can read', () async => http.Response('<html>', 200)),
        ('a 200 of another shape', () async => json({'ok': true})),
        ('a code this write never answers', () async => refusal(409, 'x')),
      ]) {
        test('$what: it may be done', () async {
          server = (_) => answer();
          unanswered(await write());
          expect(asked, hasLength(1), reason: 'never sent again by itself');
        });
      }

      test('refused before the route, and no renewal answers: nothing was '
          'done', () async {
        server = (r) => renews(r) ? drop() : Future.value(expired);
        refused(await write(), 'network', kNoConnectionMessage);
      });

      test('refused before the route, and the renewal fails: nothing was '
          'done', () async {
        server = (r) async =>
            renews(r) ? refusal(500, 'internal_error') : expired;
        refused(await write(), 'session_unavailable', kGenericErrorMessage);
      });

      test('another tab renewed the session meanwhile: nothing was '
          'done', () async {
        server = (r) async {
          if (!renews(r)) return expired;
          await store.save(jsonEncode({'token': 't9', 'refreshToken': 'r9'}));
          return refusal(401, 'refresh_invalid');
        };
        refused(await write(), 'session_unavailable', kGenericErrorMessage);
      });

      test('sent again after a renewal, and dropped: it may be done', () async {
        var tries = 0;
        server = (r) {
          if (renews(r)) return Future.value(renewed);
          return tries++ == 0 ? Future.value(expired) : drop();
        };
        unanswered(await write());
        expect(tries, 2, reason: 'the scenario');
      });

      test('the session ends under a request that left: it may be '
          'done', () async {
        server = (_) async {
          await store.clear();
          return drop();
        };
        unanswered(await write());
      });

      test('nobody is signed in: nothing left', () async {
        await store.clear();
        final res = await write();
        expect(asked, isEmpty);
        refused(res, 'unauthorized', kGenericErrorMessage);
      });

      test('the stored session cannot be read: nothing left, and nothing '
          'thrown', () async {
        service = AdminService(
          client: MockClient((r) async {
            asked.add(r);
            return json({});
          }),
          baseUrl: 'http://x',
          store: _Unreadable(),
        );
        refused(await write(), 'session_unavailable', kGenericErrorMessage);
        expect(asked, isEmpty);
      });
    });
  }

  test('a wrong password is a 403; a 401 of that name is not one', () async {
    server = (_) async => refusal(403, 'wrong_password');
    expect((await erase()).code, 'wrong_password');
    server = (r) async => renews(r) ? renewed : refusal(401, 'wrong_password');
    expect((await erase()).isUnanswered, isTrue);
  });

  test('an erase is done by a 204 only', () async {
    server = (_) async => json(clientRow());
    expect((await erase()).isUnanswered, isTrue);
  });
}

class _Unreadable extends InMemorySessionStore {
  @override
  Future<String?> read() => throw StateError('locked (scripted)');
}
