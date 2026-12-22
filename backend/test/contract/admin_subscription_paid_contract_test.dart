import 'package:dart_frog/dart_frog.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import '../validation/validation_routes_harness.dart';
import '../validation/validation_world.dart';
import 'openapi_shape.dart';

/// « Marquer payé » and the offer object against `docs/api/openapi.yaml`
/// (docs/design/admin-salon-page-offer-payment.md §3): what the document
/// says of the route, then every answer of the REAL handlers against the
/// schema documented for its status ([OpenApiShape], closed objects).
void main() {
  const path = '/admin/providers/{id}/subscription/paid';
  final shape = OpenApiShape();

  group('the document', () {
    final op = shape.operation(path, 'post');

    String described(String status) =>
        ((op['responses'] as YamlMap)[status] as YamlMap)['description']
            as String;

    test('each status names its codes; 404 is « no such salon » only', () {
      for (final (status, codes) in [
        ('400', ['invalid_body', 'invalid_input', 'note_too_long']),
        ('404', ['not_found']),
        ('409', ['no_offer', 'paid_until_changed']),
      ]) {
        for (final code in codes) {
          expect(described(status), contains(code), reason: status);
        }
      }
      expect(described('404'), isNot(contains('no_offer')));
    });

    test("the rule: from the latest of now, the paid-until date and the "
        "trial's end, in 30-day months", () {
      final description = op['description'] as String;
      expect(description, contains('the latest of now'));
      expect(description, contains('`trialEndsAt`'));
      expect(description, contains('30 days'));
      expect(description, isNot(contains('max(now, current)')));
    });

    test('the request: only `months` is required; `expectedPaidUntil` is a '
        'nullable date-time; the note holds 500', () {
      final schema =
          (((op['requestBody'] as YamlMap)['content']
                      as YamlMap)['application/json']
                  as YamlMap)['schema']
              as YamlMap;
      expect(schema['required'], ['months']);
      final props = schema['properties'] as YamlMap;
      final expected = props['expectedPaidUntil'] as YamlMap;
      expect(expected['type'], 'string');
      expect(expected['format'], 'date-time');
      expect(expected['nullable'], isTrue);
      expect((props['reason'] as YamlMap)['maxLength'], 500);
    });

    test('`nextPaymentFrom` is in SalonSubscription, and not required: an '
        'older server does not send it', () {
      final offer = shape.responseSchema(path, 'post', 200);
      expect(
        shape.check({'nextPaymentFrom': 5}, offer),
        contains(r'$.nextPaymentFrom = 5 (int) is not {string}'),
      );
      expect(
        shape.check(<String, dynamic>{}, offer),
        isNot(contains(contains('nextPaymentFrom'))),
      );
    });
  });

  group('the answers match the document', () {
    late ValidationWorld w;
    late ValidationRoutes routes;

    setUp(() {
      w = ValidationWorld();
      routes = ValidationRoutes(w);
    });

    Future<Map<String, dynamic>> conforms(
      Response res,
      int status, {
      String at = path,
      String method = 'post',
      String? error,
    }) async {
      expect(res.statusCode, status);
      final body = await bodyOf(res);
      expect(
        shape.checkResponse(at, method, status, body),
        isEmpty,
        reason: '$method $at $status: $body',
      );
      if (error != null) expect(body, {'error': error});
      return body;
    }

    Future<({String id, String ownerId})> withOffer() async {
      final s = await w.salon();
      final r = await w.subscriptions.chooseOffer(s.ownerId, s.id, 'pro');
      expect(r.ok, isTrue);
      return s;
    }

    test('200: the offer, with `nextPaymentFrom`', () async {
      final s = await withOffer();
      final body = await conforms(
        await routes.paid(
          s.id,
          json: {'months': 3, 'reason': 'Wave', 'expectedPaidUntil': null},
        ),
        200,
      );
      expect(body['status'], 'paid');
      expect(body['nextPaymentFrom'], body['paidUntil']);
    });

    test('the same object from the choice of an offer, its read, and the '
        "request's page", () async {
      final s = await w.salon();
      final owner = routes.token(s.ownerId, 'provider');
      const offer = '/providers/{id}/subscription';
      final chosen = await conforms(
        await routes.offer(s.id, bearer: owner, tier: 'pro'),
        200,
        at: offer,
        method: 'put',
      );
      final read = await conforms(
        await routes.offer(s.id, bearer: owner),
        200,
        at: offer,
        method: 'get',
      );
      final detail = await conforms(
        await routes.detail(s.id),
        200,
        at: '/admin/salons/{id}/validation',
        method: 'get',
      );
      for (final o in [chosen, read, detail['offer'] as Map]) {
        expect(o['nextPaymentFrom'], o['trialEndsAt']);
      }
    });

    test('400, one per code', () async {
      final s = await withOffer();
      for (final (json, error) in <(Object, String)>[
        ([1], 'invalid_body'),
        ({'months': 0}, 'invalid_input'),
        ({'months': 1, 'reason': 'é' * 501}, 'note_too_long'),
      ]) {
        await conforms(await routes.paid(s.id, json: json), 400, error: error);
      }
    });

    test('401, 403', () async {
      final s = await withOffer();
      await conforms(
        await routes.paid(s.id, json: {'months': 1}, anonymous: true),
        401,
      );
      await conforms(
        await routes.paid(
          s.id,
          json: {'months': 1},
          bearer: routes.token(s.ownerId, 'provider'),
        ),
        403,
      );
    });

    test('404 for no salon; 409 for a salon with no offer, and for a date '
        'that moved', () async {
      await conforms(
        await routes.paid('provider_nope', json: {'months': 1}),
        404,
        error: 'not_found',
      );
      final bare = await w.salon();
      await conforms(
        await routes.paid(bare.id, json: {'months': 1}),
        409,
        error: 'no_offer',
      );
      final s = await withOffer();
      await conforms(
        await routes.paid(
          s.id,
          json: {'months': 1, 'expectedPaidUntil': '2027-01-04T09:12:44.301Z'},
        ),
        409,
        error: 'paid_until_changed',
      );
    });
  });
}
