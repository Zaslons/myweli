import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/interfaces/session_store.dart';

import '../support/admin_console.dart' show signedInStore;
import '../support/admin_salon_validation_fixtures.dart';

/// `AdminService.markSubscriptionPaid`
/// (docs/design/admin-salon-page-offer-payment.md §3.1, §5.2): what is sent,
/// and which failures prove that nothing was recorded.
void main() {
  late http.Request sent;

  Future<AdminService> answering(
    Future<http.Response> Function(http.Request r) answer,
  ) async => AdminService(
    client: MockClient((r) {
      sent = r;
      return answer(r);
    }),
    baseUrl: 'http://x',
    store: await signedInStore(),
  );

  Future<http.Response> ok(http.Request _) async =>
      http.Response(jsonEncode(paidOfferJson()), 200);

  test(
    'the body: months, the trimmed note, the date as it was shown',
    () async {
      final service = await answering(ok);
      final res = await service.markSubscriptionPaid(
        SalonId('provider_1'),
        months: 3,
        note: '  Wave, reçu 4821 ',
        expectedPaidUntil: kMicrosecondDate,
      );
      expect(sent.method, 'POST');
      expect(sent.url.path, '/admin/providers/provider_1/subscription/paid');
      expect(jsonDecode(sent.body), {
        'months': 3,
        'reason': 'Wave, reçu 4821',
        'expectedPaidUntil': kMicrosecondDate,
      });
      expect(res.data!.paidUntilRaw, '2027-06-30T00:00:00.000Z');
    },
  );

  test('« no payment yet » is sent as null, never left out; a blank note is '
      'left out', () async {
    final service = await answering(ok);
    await service.markSubscriptionPaid(
      SalonId('provider_1'),
      months: 1,
      note: '  ',
      expectedPaidUntil: null,
    );
    expect(jsonDecode(sent.body), {'months': 1, 'expectedPaidUntil': null});
  });

  test('the id is one path segment', () async {
    final service = await answering(ok);
    await service.markSubscriptionPaid(
      SalonId('../../kyc/acc1'),
      months: 1,
      expectedPaidUntil: null,
    );
    expect(sent.url.pathSegments, [
      'admin',
      'providers',
      '../../kyc/acc1',
      'subscription',
      'paid',
    ]);
  });

  const refusals = {
    'paid_until_changed': (
      409,
      'La date de paiement de ce salon a changé depuis l’ouverture de cette '
          'fenêtre. Rien n’a été enregistré. Vérifiez les dates ci-dessus '
          'avant de confirmer.',
    ),
    'no_offer': (409, 'Ce salon n’a pas encore d’offre : rien à marquer payé.'),
    'not_found': (404, 'Introuvable.'),
    'invalid_body': (400, 'Données invalides.'),
    'invalid_input': (400, 'Données invalides.'),
    'note_too_long': (400, 'La note dépasse 500 caractères.'),
    'forbidden': (403, 'Action non autorisée.'),
    'unauthorized': (401, 'Veuillez vous reconnecter.'),
  };
  for (final MapEntry(key: code, value: (status, sentence))
      in refusals.entries) {
    test('$status $code: a refusal, in its own words', () async {
      final service = await answering(
        (r) async => r.url.path == '/admin/auth/refresh'
            // Renewed, so the 401 is the payment's own.
            ? http.Response(
                jsonEncode({'accessToken': 'a2', 'refreshToken': 'r2'}),
                200,
              )
            : http.Response(jsonEncode({'error': code}), status),
      );
      final res = await service.markSubscriptionPaid(
        SalonId('provider_1'),
        months: 1,
        expectedPaidUntil: null,
      );
      expect(res.success, isFalse);
      expect((res.code, res.error), (code, sentence));
      expect(paymentInDoubt(res.code), isFalse);
    });
  }

  final lost = <String, Future<http.Response> Function(http.Request)>{
    'a dropped connection': (_) async => throw http.ClientException('gone'),
    'a 500 internal_error': (_) async =>
        http.Response(jsonEncode({'error': 'internal_error'}), 500),
    'a 502 in HTML': (_) async => http.Response('<html>Bad gateway', 502),
    'a 404 that is not the server’s': (_) async =>
        http.Response('Route not found', 404),
    'a 200 that is not JSON': (_) async => http.Response('<html>', 200),
    'an empty 200': (_) async => http.Response('', 200),
    'a 200 with no paid-until date': (_) async =>
        http.Response(jsonEncode(trialOfferJson()), 200),
    'a 200 whose bytes are not text': (_) async => http.Response.bytes(
      const [0x7b, 0xff, 0x7d],
      200,
      headers: {'content-type': 'application/json'},
    ),
    'a 502 whose bytes are not text': (_) async => http.Response.bytes(
      const [0x3c, 0xff],
      502,
      headers: {'content-type': 'text/html; charset=utf-8'},
    ),
  };
  for (final MapEntry(key: what, value: answer) in lost.entries) {
    test('$what: it may have been recorded', () async {
      final service = await answering(answer);
      final res = await service.markSubscriptionPaid(
        SalonId('provider_1'),
        months: 1,
        expectedPaidUntil: null,
      );
      expect(res.success, isFalse);
      expect(paymentInDoubt(res.code), isTrue, reason: '${res.code}');
      expect(res.error, kPaymentUnansweredMessage);
      expect(res.routeMissing, isFalse);
    });
  }

  test('the session cannot be read once the connection dropped: no answer, '
      'never a throw', () async {
    final store = _BreakingStore();
    await store.save(jsonEncode({'token': 'tok', 'refreshToken': 'r'}));
    final service = AdminService(
      client: MockClient((_) async {
        store.broken = true;
        throw http.ClientException('gone');
      }),
      baseUrl: 'http://x',
      store: store,
    );
    final res = await service.markSubscriptionPaid(
      SalonId('provider_1'),
      months: 1,
      expectedPaidUntil: null,
    );
    expect(paymentInDoubt(res.code), isTrue);
    expect(res.error, kPaymentUnansweredMessage);
  });

  test('a connection that drops while the session is ended elsewhere is no '
      'refusal, although every other call reads it as a 401', () async {
    final store = await signedInStore();
    final service = AdminService(
      client: MockClient((_) async {
        await store.clear();
        throw http.ClientException('gone');
      }),
      baseUrl: 'http://x',
      store: store,
    );
    final res = await service.markSubscriptionPaid(
      SalonId('provider_1'),
      months: 1,
      expectedPaidUntil: null,
    );
    expect(res.code, 'network');
    expect(paymentInDoubt(res.code), isTrue);
  });
}

/// A phone's storage that stops answering.
class _BreakingStore extends InMemorySessionStore {
  bool broken = false;

  @override
  Future<String?> read() =>
      broken ? Future.error(StateError('unreadable')) : super.read();
}
