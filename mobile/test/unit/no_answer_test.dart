import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/net/network_limits.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/core/utils/team_error_messages.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/pro_sign_up_fields.dart';
import 'package:myweli/models/provider_login_result.dart';
import 'package:myweli/models/provider_sign_up_result.dart';
import 'package:myweli/models/provider_user.dart';
import 'package:myweli/providers/notifications_provider.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/api/api_appointment_service.dart';
import 'package:myweli/services/api/api_auth_service.dart';
import 'package:myweli/services/api/api_errors.dart';
import 'package:myweli/services/api/api_notification_service.dart';
import 'package:myweli/services/api/api_pro_artist_service.dart';
import 'package:myweli/services/api/api_pro_clients_service.dart';
import 'package:myweli/services/api/api_pro_service.dart';
import 'package:myweli/services/api/refreshing_http_client.dart';
import 'package:myweli/services/interfaces/session_store.dart';

/// A save whose answer never came may be there: the app says so, instead of
/// « Pas de connexion. Réessayez. » (docs/design/network-time-limits.md §4.2,
/// §5.2, decision 385).
///
/// **The code stays `network`.** Four places decide on it, and a new code would
/// have switched three of them off without a word: each is held below.
const _maybe =
    'Pas de réponse. C’est peut-être enregistré : vérifiez avant de '
    'réessayer.';

/// A phone the server never answers: every request is given up exactly as the
/// shared client gives up on it.
class _Silent {
  final asked = <http.Request>[];
  late final client = MockClient((req) async {
    asked.add(req);
    throw NoAnswerException(maySave: NetworkLimits.forRequest(req).maySave);
  });

  List<String> get calls => [
    for (final r in asked) '${r.method} ${r.url.path}',
  ];
}

Future<SessionStore> _session() async {
  final store = InMemorySessionStore();
  await store.save(jsonEncode({'token': 't', 'refreshToken': 'r'}));
  return store;
}

void main() {
  const salon = SalonId('p1');
  late _Silent net;
  setUp(() => net = _Silent());

  void expectMaybeSaved(ApiResponse<Object?> res) {
    expect(res.success, isFalse);
    expect(res.error, _maybe);
    expect(res.code, 'network');
  }

  test('the approved words', () => expect(kMaybeSavedMessage, _maybe));

  group('« may be saved » or « no connection »', () {
    test('a save the app gave up on is told apart; a read is not', () async {
      final save = await answerOf(
        () async => throw NoAnswerException(maySave: true),
      );
      expect(save!.statusCode, 504);
      expect(jsonDecode(save.body), {'error': kNoAnswerCode});

      expect(
        await answerOf(() async => throw NoAnswerException(maySave: false)),
        isNull,
      );
      expect(
        await answerOf(() async => throw http.ClientException('reset')),
        isNull,
        reason: 'the phone could not connect: « Pas de connexion », as before',
      );
    });

    test('it is said before a service\'s own words', () {
      expectMaybeSaved(
        errorFromResponse<int>(
          http.Response(jsonEncode({'error': kNoAnswerCode}), 504),
          messageFor: (_) => 'Échec de l’envoi. Réessayez.',
        ),
      );
    });

    test('a gateway\'s own 504 is still the generic sentence', () {
      final res = errorFromResponse<int>(http.Response('<html>', 504));
      expect(res.error, kGenericErrorMessage);
    });
  });

  group('a salon\'s saves', () {
    test('a booking accepted, a note deleted', () async {
      final pro = ApiProService(
        client: net.client,
        baseUrl: 'http://x',
        providerSessionStore: await _session(),
      );
      expectMaybeSaved(await pro.acceptAppointment('a1'));
      expectMaybeSaved(await pro.markNoShow('a1'));
      expectMaybeSaved(
        await ApiProClientsService(
          client: net.client,
          baseUrl: 'http://x',
          providerSessionStore: await _session(),
        ).deleteNote(salon, 'c1', 'n1'),
      );
      expect(net.calls, [
        'POST /appointments/a1/accept',
        'POST /appointments/a1/no-show',
        'DELETE /providers/p1/clients/c1/notes/n1',
      ], reason: 'asked once each: nothing is sent twice by itself');
    });

    test('a service and a team profile added under a key: asked again, and '
        'never « peut-être » (decision 386)', () async {
      final session = await _session();
      final service = await ApiProService(
        client: net.client,
        baseUrl: 'http://x',
        providerSessionStore: session,
      ).createService(salon, {'name': 'Tresses'}, idempotencyKey: 's-000001');
      final artist = await ApiProArtistService(
        client: net.client,
        baseUrl: 'http://x',
        providerSessionStore: session,
      ).createArtist(salon, {'name': 'Fatou'}, idempotencyKey: 'f-000001');
      for (final r in [service, artist]) {
        expect(r.success, isFalse);
        expect(r.error, kNoConnectionMessage);
        expect(r.code, 'network');
      }
      expect(net.calls, [
        'POST /providers/p1/services',
        'POST /providers/p1/services',
        'POST /providers/p1/artists',
        'POST /providers/p1/artists',
      ]);
    });

    test('its reads keep « Pas de connexion »', () async {
      final res = await ApiProService(
        client: net.client,
        baseUrl: 'http://x',
        providerSessionStore: await _session(),
      ).getAppointment('a1');
      expect(res.error, kNoConnectionMessage);
      expect(res.code, 'network');
    });
  });

  group('a client\'s', () {
    test('a cancellation may be done; a booking under a key is asked again '
        'and never says so', () async {
      final svc = ApiAppointmentService(
        client: net.client,
        baseUrl: 'http://x',
        sessionStore: await _session(),
      );
      expectMaybeSaved(await svc.cancelAppointment('a1'));
      net.asked.clear();

      final booked = await svc.bookAppointment(
        providerId: salon,
        serviceIds: const ['s1'],
        appointmentDateTime: DateTime.utc(2027),
        idempotencyKey: 'k1',
      );
      expect(booked.error, kNoConnectionMessage);
      expect(net.calls, ['POST /appointments', 'POST /appointments']);
      expect(net.asked.map((r) => r.headers[kIdempotencyKeyHeader]), [
        'k1',
        'k1',
      ]);
    });

    test('a code asked for, and a sign-in, have nothing to check', () async {
      final svc = ApiAuthService(client: net.client, baseUrl: 'http://x');
      expect((await svc.requestEmailOtp('a@b.ci')).error, kNoConnectionMessage);
      expect(
        (await svc.verifyEmailOtp('a@b.ci', '123456')).error,
        kNoConnectionMessage,
      );
    });
  });

  group('the four places that decide on `network` (§5.2)', () {
    Future<AdminService> console() async => AdminService(
      client: net.client,
      baseUrl: 'http://x',
      store: await _session(),
    );

    test('1. « Paiement reçu » keeps its own sentence', () async {
      final res = await (await console()).markSubscriptionPaid(
        salon,
        months: 1,
        expectedPaidUntil: null,
      );
      expect(res.code, 'network');
      expect(res.error, kPaymentUnansweredMessage);
    });

    test('   the console\'s other saves say the new one, in both shapes; '
        'its reads do not', () async {
      final svc = await console();
      expectMaybeSaved(await svc.rejectKyc('acc1', 'flou'));
      final typed = await svc.refuseSalonValidation(salon, code: 'other');
      expect(typed.error, _maybe);
      expect(typed.code, 'network');
      expect((await svc.overview()).error, kNoConnectionMessage);
      final found = await svc.findProviderAccount('a@b.ci');
      expect(found.error, kNoConnectionMessage);
    });

    test('2. the Pro sign-up still knows the account may exist', () async {
      final res = await ApiAuthService(client: net.client, baseUrl: 'http://x')
          .registerProvider(
            const EmailOtpInvitationProof('a@b.ci', '123456'),
            const ProSignUpFields(
              businessName: 'Salon Awa',
              businessType: BusinessType.nailSalon,
              phoneNumber: '+2250707010101',
              address: 'Rue des Jardins, Cocody',
            ),
          );
      res as ProviderSignUpFailure;
      expect(res.code, 'network');
      expect(res.message, _maybe);
      expect(res.stage, ProSignUpStage.register);
    });

    test('3. a notification marked as read is still asked twice', () async {
      final res = await ApiNotificationService(
        client: net.client,
        baseUrl: 'http://x',
        sessionStore: await _session(),
      ).markRead('n1');
      // `NotificationsProvider._persist` asks again on this code alone; its own
      // tests (notifications_provider_test.dart) hold the second call.
      expectMaybeSaved(res);
      expect(NotificationsProvider.writeFailedMessage, isNot(_maybe));
    });

    test('4. a change of salon is offline, not refused', () async {
      final res = await ApiProService(
        client: net.client,
        baseUrl: 'http://x',
        providerSessionStore: await _session(),
      ).getMyProvider(salonId: salon);
      // `ProAuthProvider.switchSalonOutcome` reads this code.
      expect(res.code, 'network');
      expect(res.error, kNoConnectionMessage);
    });
  });

  test('an invitation accepted or declined says whichever was sent', () {
    for (final sent in [_maybe, kNoConnectionMessage]) {
      expect(
        invitationActionError(code: 'network', message: sent, failed: 'x'),
        sent,
      );
    }
    expect(
      invitationActionError(code: 'network', message: null, failed: 'x'),
      kNoConnectionMessage,
    );
  });
}
