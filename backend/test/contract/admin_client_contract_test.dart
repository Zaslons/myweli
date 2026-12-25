import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/privacy/anonymized_identity.dart';
import 'package:myweli_backend/src/responses.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import '../admin/admin_clients_routes.dart';
import '../admin/admin_clients_world.dart';
import 'openapi_shape.dart';

/// The Clients half of the admin contract
/// (docs/design/admin-clients-page-erase.md §3.11, §8.3): the document says
/// what the routes answer.
///
/// As `admin_provider_account_contract_test.dart`: first the document, held
/// against the service's own closed set, pattern and codes; then the REAL
/// handlers, each answer checked against the closed schema of its path, verb
/// and status ([OpenApiShape]).
void main() {
  const listPath = '/admin/users';
  const lookupPath = '/admin/users/lookup';
  const pagePath = '/admin/users/{id}';
  const banPath = '/admin/users/{id}/ban';
  const unbanPath = '/admin/users/{id}/unban';
  const erasePath = '/admin/users/{id}/erase';
  const salonPath = '/admin/providers/{id}';
  const disputesPath = '/admin/disputes';

  final shape = OpenApiShape();
  final doc =
      loadYaml(File('../docs/api/openapi.yaml').readAsStringSync()) as YamlMap;
  final components = doc['components'] as YamlMap;
  final schemas = components['schemas'] as YamlMap;

  YamlMap schema(String name) {
    expect(schemas[name], isA<YamlMap>(), reason: name);
    return schemas[name] as YamlMap;
  }

  Set<String> statuses(String path, String method) => {
    ...((shape.operation(path, method)['responses'] as YamlMap).keys).cast(),
  };

  /// What the document says of [status]: its description, and the codes the
  /// body's schema lists, when it lists any.
  String described(String path, String method, int status) {
    final r =
        (shape.operation(path, method)['responses'] as YamlMap)['$status']
            as YamlMap;
    final body = shape.responseSchema(path, method, status);
    final name = (body[r'$ref'] as String).split('/').last;
    final error = (schema(name)['properties'] as YamlMap)['error'] as YamlMap;
    return '${r['description']} ${error['enum']}';
  }

  group('the document', () {
    test('every status each route answers, and no other', () {
      const read = {'200', '401', '403'};
      expect(statuses(listPath, 'get'), {...read, '400'});
      expect(statuses(pagePath, 'get'), {...read, '404'});
      expect(statuses(salonPath, 'get'), {...read, '404'});
      expect(statuses(lookupPath, 'post'), {...read, '400', '404'});
      expect(statuses(banPath, 'post'), {...read, '400', '404'});
      expect(statuses(unbanPath, 'post'), {...read, '404'});
      expect(statuses(disputesPath, 'post'), {...read, '400', '404', '409'});
      expect(statuses(erasePath, 'delete'), {
        '204',
        '400',
        '401',
        '403',
        '404',
        '409',
        '429',
        '503',
      });
    });

    test('an admin\'s routes, each on one verb: the lookup has no GET', () {
      for (final (path, method) in [
        (listPath, 'get'),
        (lookupPath, 'post'),
        (pagePath, 'get'),
        (banPath, 'post'),
        (unbanPath, 'post'),
        (erasePath, 'delete'),
      ]) {
        final o = shape.operation(path, method);
        expect(o['tags'], ['admin'], reason: path);
        expect('${o['security']}', contains('bearerAuth'), reason: path);
        expect(((doc['paths'] as YamlMap)[path] as YamlMap).keys, [
          method,
        ], reason: path);
      }
    });

    test('the erase\'s body: the service\'s reasons, case number and password '
        'limit; the ban\'s reason: the service\'s limit', () {
      final body = shape.operation(erasePath, 'delete')['requestBody'] as Map;
      expect(body['required'], isTrue);
      final s = schema('AdminClientEraseRequest');
      expect((s['required'] as YamlList).toSet(), {
        'confirmEmail',
        'reason',
        'password',
      });
      final props = s['properties'] as YamlMap;
      expect(props.keys.toSet(), {
        'confirmEmail',
        'reason',
        'caseRef',
        'password',
      });
      expect(
        ((props['reason'] as Map)['enum'] as List).toSet(),
        AdminUserService.eraseReasons,
      );
      expect(
        (props['caseRef'] as Map)['pattern'],
        AdminUserService.caseRefPattern.pattern,
      );
      // Null counts as absent: `test_account` with a null one is a 204.
      expect((props['caseRef'] as Map)['nullable'], isTrue);
      expect(
        (props['password'] as Map)['maxLength'],
        AdminUserService.maxPasswordBytes,
      );

      final ban = shape.operation(banPath, 'post')['requestBody'] as Map;
      expect(ban['required'], isFalse);
      final reason =
          ((((ban['content'] as Map)['application/json'] as Map)['schema']
                      as Map)['properties']
                  as Map)['reason']
              as Map;
      expect(reason['maxLength'], AdminUserService.maxReasonCodePoints);
      expect(reason['nullable'], isTrue);
    });

    test('a page shows as many bookings as the service asks for', () {
      final items =
          (schema('AdminBookingSection')['properties'] as Map)['items'] as Map;
      expect(items['maxItems'], kAdminBookingsShown);
    });

    test('the legacy list is marked deprecated on both pages', () {
      final detail = (schema('AdminClientDetail')['allOf'] as List).last as Map;
      final salon = shape.responseSchema(salonPath, 'get', 200);
      for (final s in [detail, salon]) {
        final legacy = (s['properties'] as Map)['recentAppointments'] as Map;
        expect(legacy['deprecated'], isTrue);
      }
    });

    test('the erase\'s 503 says when to come back', () {
      final r =
          (shape.operation(erasePath, 'delete')['responses'] as Map)['503']
              as Map;
      expect((r['headers'] as Map).keys, ['Retry-After']);
    });

    test('the closed schemas are closed: none lets any key through', () {
      for (final name in [
        'AdminClientRow',
        'AdminClientListRow',
        'AdminClientDetail',
        'AdminClientStatus',
        'AdminClientLookupRequest',
        'AdminClientLookup',
        'AdminClientEraseRequest',
        'AdminClientEraseConflict',
        'AdminBooking',
        'AdminBookingSection',
        'AdminBookingSalon',
        'AdminBookingClient',
        'AdminBookingDispute',
        'AdminClientBookings',
        'AdminSalonBookings',
        'AdminSuspension',
        'AdminOpenDispute',
        'AdminRecentAppointment',
        'AdminDisputeConflict',
      ]) {
        expect(
          jsonEncode(schema(name)),
          isNot(contains('additionalProperties')),
          reason: name,
        );
      }
    });
  });

  // docs/design/admin-clients-shared-number-in-list.md §4 (B22.5).
  group('the list\'s rows and its `phone`', () {
    test('the document\'s values for `phone` are the service\'s, and its 400 '
        'names the code', () {
      final phone = (shape.operation(listPath, 'get')['parameters'] as YamlList)
          .cast<YamlMap>()
          .singleWhere((p) => p['name'] == 'phone');
      expect(phone['in'], 'query');
      expect(phone['required'], isNot(true));
      expect((phone['schema'] as YamlMap)['enum'], [
        AdminUserService.sharedPhone,
      ]);
      expect(described(listPath, 'get', 400), contains('invalid_input'));
    });

    test('the count is described once: the list\'s row is the account\'s row '
        'and `phoneAlsoOn`; the page is built on it; a ban\'s answer is '
        'not', () {
      List<Object?> parts(String name) => [
        for (final p in schema(name)['allOf'] as YamlList) (p as YamlMap),
      ];
      String? ref(Object? part) => (part! as YamlMap)[r'$ref'] as String?;
      Set<Object?> ownKeys(String name) => {
        ...((parts(name).last! as YamlMap)['properties'] as YamlMap).keys,
      };

      expect(
        ref(parts('AdminClientListRow').first),
        endsWith('/AdminClientRow'),
      );
      expect(ownKeys('AdminClientListRow'), {'phoneAlsoOn'});
      expect((parts('AdminClientListRow').last! as YamlMap)['required'], [
        'phoneAlsoOn',
      ]);
      expect(
        ref(parts('AdminClientDetail').first),
        endsWith('/AdminClientListRow'),
      );
      expect(ownKeys('AdminClientDetail'), isNot(contains('phoneAlsoOn')));
      expect(
        ref(parts('AdminClientStatus').first),
        endsWith('/AdminClientRow'),
      );
      expect(
        (schema('AdminClientRow')['properties'] as YamlMap).keys,
        isNot(contains('phoneAlsoOn')),
      );
      final items =
          ((shape.responseSchema(listPath, 'get', 200)['properties']
                      as YamlMap)['items']
                  as YamlMap)['items']
              as YamlMap;
      expect(items[r'$ref'], endsWith('/AdminClientListRow'));
    });
  });

  /// The body of [member] in [file], up to its closing brace.
  String memberOf(String file, String member) {
    final source = File(file).readAsStringSync();
    final at = source.indexOf(RegExp('  Future<[^;]*> $member\\('));
    expect(at, isNot(-1), reason: '$member in $file');
    return source.substring(at, source.indexOf('\n  }\n', at));
  }

  Set<String> codes(String source) => {
    // Both written forms: `_refused('x')` and `error: 'x'`.
    for (final m in RegExp(
      r"(?:_refused\(|error:)\s*'(\w+)'",
    ).allMatches(source))
      m.group(1)!,
  };

  test('every code the service can answer has its status, in the mapper and '
      'in the document', () async {
    const lib = 'lib/src';
    final service = codes(
      File('$lib/admin/admin_user_service.dart').readAsStringSync(),
    );
    final password = {
      ...codes(
        memberOf('$lib/admin/admin_auth_repository.dart', 'verifyPassword'),
      ),
      ...codes(
        memberOf(
          '$lib/db/postgres_admin_auth_repository.dart',
          'verifyPassword',
        ),
      ),
    };
    final cascade = codes(
      memberOf('$lib/privacy/user_erasure_service.dart', 'eraseUser'),
    );
    // The scan is not blind: each source gives what it is known to give.
    expect(password, {'wrong_password', 'locked_out', 'throttle_unavailable'});
    expect(cascade, {'not_found', 'future_bookings'});

    const ban = {'note_too_long': 400, 'invalid_input': 400};
    const erase = {
      'invalid_input': 400,
      'not_found': 404,
      'demo_account_locked': 403,
      'wrong_password': 403,
      'confirmation_mismatch': 409,
      'email_unverified': 409,
      'future_bookings': 409,
      'open_dispute': 409,
      'locked_out': 429,
      'throttle_unavailable': 503,
    };
    expect({...service, ...password, ...cascade}, {...ban.keys, ...erase.keys});
    for (final (codes, path, method) in [
      (ban, banPath, 'post'),
      (erase, erasePath, 'delete'),
    ]) {
      for (final MapEntry(key: code, value: status) in codes.entries) {
        final res = adminClientResponse((
          ok: false,
          error: code,
          data: <String, dynamic>{},
        ));
        expect(res.statusCode, status, reason: code);
        expect((await res.json() as Map)['error'], code);
        expect(described(path, method, status), contains(code), reason: code);
      }
    }
    expect(described(banPath, 'post', 403), contains('demo_account_locked'));
    for (final path in [banPath, erasePath]) {
      final method = path == banPath ? 'post' : 'delete';
      expect(described(path, method, 400), contains('invalid_body'));
      expect(described(path, method, 403), contains('`forbidden`'));
    }
    expect(
      described(lookupPath, 'post', 400),
      allOf(contains('invalid_body'), contains('invalid_input')),
    );
    expect(
      described(disputesPath, 'post', 409),
      contains('dispute_already_open'),
    );
  });

  group('the routes answer what the document says', () {
    late ClientsWorld w;
    late ClientsRoutes r;

    setUp(() async {
      w = ClientsWorld();
      r = ClientsRoutes(w);
      await w.admin();
    });

    DateTime inDays(int n) => DateTime.now().toUtc().add(Duration(days: n));

    /// [answer] has [status], and a body its schema has nothing against.
    Future<Map<String, dynamic>> conforms(
      Future<Response> answer,
      String path,
      String method,
      int status,
    ) async {
      final res = await answer;
      expect(res.statusCode, status, reason: '$method $path');
      final body = await res.json() as Map<String, dynamic>;
      expect(
        shape.checkResponse(path, method, status, body),
        isEmpty,
        reason: '$method $path $status',
      );
      return body;
    }

    List<Map<String, dynamic>> items(Map<String, dynamic> page, String part) =>
        (((page['bookings'] as Map)[part] as Map)['items'] as List).cast();

    Map<String, Object?> sent([Map<String, Object?> changes = const {}]) => {
      'confirmEmail': 'client@example.test',
      'reason': 'support_request',
      'caseRef': 'MWC-A1B2C3',
      'password': ClientsWorld.password,
      ...changes,
    };

    test('the list, the lookup, the ban and its lifting: every kind of '
        'account', () async {
      final id = await w.google();
      await w.byEmail('code@example.test');
      await w.google(email: null, name: null);
      await w.review();
      final list = await conforms(r.list(), listPath, 'get', 200);
      expect(list['total'], 4);
      // The list narrowed to the shared numbers, and its refusal (B22.5).
      const x = '+2250700000042';
      final same = await w.google(email: 'meme@example.test');
      await w.auth.updateUser(id, phone: x);
      await w.auth.updateUser(same, phone: x);
      final shared = await conforms(
        r.list(query: 'phone=shared'),
        listPath,
        'get',
        200,
      );
      expect(shared['total'], 2);
      expect(
        [for (final i in shared['items'] as List) (i as Map)['phoneAlsoOn']],
        [1, 1],
      );
      await conforms(r.list(query: 'phone=all'), listPath, 'get', 400);
      await conforms(
        r.lookup({'email': 'client@example.test'}),
        lookupPath,
        'post',
        200,
      );
      await conforms(r.ban(id, body: {'reason': 'abus'}), banPath, 'post', 200);
      await conforms(r.page(id), pagePath, 'get', 200);
      await conforms(r.unban(id), unbanPath, 'post', 200);
      // Never banned: no suspension, on both.
      final other = await w.google(email: 'autre@example.test');
      await conforms(r.unban(other), unbanPath, 'post', 200);
    });

    test('a client\'s page, empty and full: every booking has its `salon` and '
        'no `client`', () async {
      final id = await w.google();
      await conforms(r.page(id), pagePath, 'get', 200);
      await w.book(id, inDays(1), id: 'up');
      await w.book(id, inDays(2), id: 'nowhere', salon: 'salon_gone');
      for (final (i, s) in ['completed', 'cancelled', 'noShow'].indexed) {
        await w.book(id, inDays(-1 - i), id: s, status: s);
      }
      w.disputes
        ..plantForTest(id: 'open', appointmentId: 'nowhere')
        ..plantForTest(id: 'done', appointmentId: 'noShow', status: 'resolved');
      final page = await conforms(r.page(id), pagePath, 'get', 200);
      expect(page['openDisputes'], hasLength(1));
      expect(page['recentAppointments'], hasLength(5));
      final shown = [...items(page, 'upcoming'), ...items(page, 'past')];
      expect(shown, hasLength(5));
      for (final b in shown) {
        expect(b.containsKey('salon'), isTrue);
        expect(b.containsKey('client'), isFalse);
      }
      expect(shown.where((b) => b['salon'] == null), hasLength(1));
    });

    test('a salon\'s page: every booking has its `client` and no '
        '`salon`', () async {
      final id = await w.google();
      await w.book(id, inDays(1));
      await w.book('manual', inDays(2), clientName: 'Koffi');
      await w.book('manual', inDays(-2));
      await w.book(deletedUserId, inDays(-1));
      final page = await conforms(r.salon('salon_1'), salonPath, 'get', 200);
      final shown = [...items(page, 'upcoming'), ...items(page, 'past')];
      expect(
        [for (final b in shown) (b['client'] as Map)['kind']],
        ['account', 'manual', 'gone', 'manual'],
      );
      expect(shown.where((b) => b.containsKey('salon')), isEmpty);
    });

    test(
      'the erase: every refusal under its status, 204 with no body',
      () async {
        final id = await w.google();
        Future<Map<String, dynamic>> refused(
          int status,
          String code, [
          Map<String, Object?> changes = const {},
          String? target,
        ]) async {
          final body = await conforms(
            r.erase(target ?? id, sent(changes)),
            erasePath,
            'delete',
            status,
          );
          expect(body['error'], code);
          return body;
        }

        await refused(400, 'invalid_body', {'reason': 5});
        await refused(400, 'invalid_input', {'reason': 'spam'});
        await refused(404, 'not_found', const {}, 'nope');
        await refused(409, 'confirmation_mismatch', {
          'confirmEmail': 'a@b.test',
        });
        final account = (await w.auth.userById(id))!..emailVerified = false;
        await refused(409, 'email_unverified');
        account.emailVerified = true;

        final booking = await w.book(id, inDays(1), id: 'b');
        w.disputes.plantForTest(id: 'd', appointmentId: booking);
        final future = await refused(409, 'future_bookings');
        expect(future.keys.toSet(), {'error', 'bookings', 'total'});
        final b = (future['bookings'] as List).single as Map;
        expect(b['salon'], isNotNull);
        expect(b.containsKey('client'), isFalse);
        await w.appointments.update(booking, {'status': 'cancelled'});
        final disputed = await refused(409, 'open_dispute');
        expect(disputed.keys.toSet(), {'error', 'disputes'});
        await w.disputes.resolve('d', resolution: 'ok', resolvedBy: 'admin_0');

        w.throttle.readFails = true;
        await refused(503, 'throttle_unavailable');
        w.throttle.readFails = false;
        for (var i = 0; i < 5; i++) {
          await refused(403, 'wrong_password', {'password': 'wrong'});
        }
        await refused(429, 'locked_out');
        await w.throttle.reset(w.throttle.counted.first);

        expect(await answered(r.erase(id, sent())), answers(204));
        final documented =
            (shape.operation(erasePath, 'delete')['responses'] as Map)['204']
                as Map;
        expect(documented['content'], isNull);
      },
    );

    test('the other refusals: a ban, the lookup, a second dispute', () async {
      final id = await w.google();
      await conforms(r.ban(id, raw: '{'), banPath, 'post', 400);
      await conforms(r.ban('nope'), banPath, 'post', 404);
      await conforms(r.unban('nope'), unbanPath, 'post', 404);
      await conforms(r.page('nope'), pagePath, 'get', 404);
      await conforms(r.lookup({}), lookupPath, 'post', 400);
      await conforms(r.lookup({'email': 'a@b'}), lookupPath, 'post', 404);
      final review = await w.review();
      await conforms(r.salon('nope'), salonPath, 'get', 404);
      final open = ClientsRoutes(w, users: w.service(reviewSignInOpen: true));
      await conforms(open.ban(review), banPath, 'post', 403);
      final sent = {
        'appointmentId': await w.book(id, inDays(-1)),
        'reason': 'retard',
      };
      await r.openDispute(sent);
      final again = await conforms(
        r.openDispute(sent),
        disputesPath,
        'post',
        409,
      );
      expect(again['disputeId'], isNotNull);
    });

    test('… and on the lookup and the two 409: no key can go', () async {
      final id = await w.google();
      await w.book(id, inDays(1));
      final sentDispute = {
        'appointmentId': await w.book(id, inDays(-1)),
        'reason': 'retard',
      };
      await r.openDispute(sentDispute);
      for (final (path, method, status, answer) in [
        (lookupPath, 'post', 200, r.lookup({'email': 'client@example.test'})),
        (disputesPath, 'post', 409, r.openDispute(sentDispute)),
        (erasePath, 'delete', 409, r.erase(id, sent())),
      ]) {
        final body = await conforms(answer, path, method, status);
        for (final key in body.keys.toList()) {
          // Sent with one of the four codes only: optional, and pinned above.
          if (key == 'bookings' || key == 'total') continue;
          final held = body.remove(key);
          expect(
            shape.checkResponse(path, method, status, body),
            isNotEmpty,
            reason: '$path without $key',
          );
          body[key] = held;
        }
        expect(
          shape.checkResponse(path, method, status, {...body, 'notes': 'x'}),
          hasLength(1),
          reason: path,
        );
      }
    });

    test('the check is not blind: a key more, or one less, is refused at every '
        'depth of both pages', () async {
      final id = await w.google();
      final booking = await w.book(id, inDays(1));
      w.disputes.plantForTest(id: 'd', appointmentId: booking);
      await r.ban(id, body: {'reason': 'abus'});

      /// Every object of [value], outermost first, but the salon's own
      /// document, which is open.
      Iterable<Map<String, dynamic>> objects(Object? value) sync* {
        if (value is List) {
          for (final v in value) {
            yield* objects(v);
          }
        } else if (value is Map<String, dynamic>) {
          yield value;
          for (final v in value.values) {
            yield* objects(v);
          }
        }
      }

      for (final (path, answer) in [
        (pagePath, r.page(id)),
        (salonPath, r.salon('salon_1')),
      ]) {
        final body = await (await answer).json() as Map<String, dynamic>;
        List<String> problems() => shape.checkResponse(path, 'get', 200, body);
        expect(problems(), isEmpty);
        final closed = path == pagePath
            ? objects(body)
            : [
                ...objects(body['bookings']),
                ...objects(body['recentAppointments']),
              ];
        expect(closed.length, greaterThan(6));
        for (final o in closed.toList()) {
          o['notes'] = 'x';
          expect(problems(), hasLength(1), reason: '$path ${o.keys}');
          o.remove('notes');
          for (final key in o.keys.toList()) {
            // Named by the page, not by the shared booking: pinned above.
            if (key == 'salon' && o.containsKey('totalPrice')) continue;
            if (key == 'client') continue;
            final held = o.remove(key);
            expect(problems(), isNotEmpty, reason: '$path without $key');
            o[key] = held;
          }
        }
        expect(problems(), isEmpty);
      }
    });
  });
}
