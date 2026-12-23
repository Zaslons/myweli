import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/providers/admin/admin_client_outcome.dart';
import 'package:myweli/providers/admin/admin_disputes_provider.dart';
import 'package:myweli/providers/admin/admin_provider_detail_provider.dart';
import 'package:myweli/providers/admin/admin_user_detail_provider.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/interfaces/session_store.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_salons_fixtures.dart';

/// « Ouvrir un litige » (docs/design/admin-clients-page-erase.md §2.12, §3.9,
/// §8.5 item 5): one awaited call, and what each page can tell after « no
/// answer ». A client's page knows of every open dispute; a salon's shows 20
/// bookings of each kind and says nothing of the others.
http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  final client = ClientId('user_1');
  final salon = SalonId('provider_9');

  late InMemorySessionStore store;
  late AdminService service;
  late List<http.Request> asked;
  late Future<http.Response> Function(http.Request) opening;
  late Future<http.Response> Function() renewal;
  late Map<String, dynamic> clientPage;
  late Map<String, dynamic> salonPage;
  late AdminDisputesProvider disputes;
  late AdminUserDetailProvider clients;
  late AdminProviderDetailProvider salons;
  late bool here;

  Future<http.Response> drop() async =>
      throw http.ClientException('dropped (scripted)');
  int reads() => asked.where((r) => r.method == 'GET').length;
  int sent() => asked.where((r) => r.method == 'POST').length;

  Map<String, dynamic> salonWith(Map<String, dynamic>? bookings) => {
    ...salonRow(id: 'provider_9', owner: kNoOwnerKey),
    'recentAppointments': <Object>[],
    'bookings': ?bookings,
  };

  Future<DisputeOpenOutcome> open({
    String booking = 'a1',
    required Future<DisputeLook> Function() look,
  }) => disputes.open(booking, 'Acompte', isHere: () => here, look: look);
  Future<DisputeOpenOutcome> onClient([String booking = 'a1']) => open(
    booking: booking,
    look: () => clients.lookForDispute(booking, isHere: () => here),
  );
  Future<DisputeOpenOutcome> onSalon([String booking = 'a1']) => open(
    booking: booking,
    look: () => salons.lookForDispute(booking, isHere: () => here),
  );

  setUp(() async {
    store = InMemorySessionStore();
    await store.save(jsonEncode({'token': 't', 'refreshToken': 'r'}));
    asked = [];
    here = true;
    opening = (_) async => _json({'id': 'd1', 'status': 'open'});
    renewal = () async => refusal(500, 'internal_error');
    clientPage = clientDetailJson();
    salonPage = salonWith(salonBookingsJson());
    service = AdminService(
      client: MockClient((r) async {
        asked.add(r);
        return switch (r.url.path) {
          '/admin/disputes' => opening(r),
          '/admin/auth/refresh' => renewal(),
          '/admin/users/user_1' => _json(clientPage),
          '/admin/providers/provider_9' => _json(salonPage),
          _ => refusal(500, 'internal_error'),
        };
      }),
      baseUrl: 'http://x',
      store: store,
    );
    disputes = AdminDisputesProvider(service: service);
    clients = AdminUserDetailProvider(service: service);
    salons = AdminProviderDetailProvider(service: service);
    addTearDown(disputes.dispose);
    addTearDown(clients.dispose);
    addTearDown(salons.dispose);
    await clients.load(client);
    await salons.load(salon);
    asked.clear();
  });

  test('opened: its id, and nothing read', () async {
    final outcome = await onClient();
    expect(outcome, isA<DisputeOpened>().having((o) => o.id, 'id', 'd1'));
    expect(outcome.closesDialog, isTrue);
    expect((sent(), reads(), disputes.acting), (1, 0, false));
  });

  test('one is already open: its id; the dialog stays', () async {
    opening = (_) async =>
        refusal(409, 'dispute_already_open', {'disputeId': 'd7'});
    final outcome = await onClient();
    expect(outcome, isA<DisputeAlreadyOpen>().having((o) => o.id, 'id', 'd7'));
    expect(outcome.closesDialog, isFalse);
    expect(outcome.whenLeft, AdminActionResult.refused);
    expect(reads(), 0);
  });

  test('refused: the sentence; the dialog stays', () async {
    opening = (_) async => refusal(403, 'forbidden');
    final outcome = await onClient();
    expect(
      outcome,
      isA<DisputeRefused>().having(
        (o) => o.message,
        'message',
        'Action non autorisée.',
      ),
    );
    expect(outcome.closesDialog, isFalse);
    // An older server's « already open », without the dispute's id.
    opening = (_) async => refusal(409, 'dispute_already_open');
    expect(
      await onClient(),
      isA<DisputeRefused>().having(
        (o) => o.message,
        'message',
        'Un litige est déjà ouvert pour ce rendez-vous.',
      ),
    );
  });

  group('no answer, from a client’s page', () {
    setUp(() => opening = (_) => drop());

    test('the page shows the dispute', () async {
      clientPage = clientDetailJson(openDisputes: [openDisputeJson(id: 'd3')]);
      final outcome = await onClient();
      expect(outcome, isA<DisputeFoundOpen>().having((o) => o.id, 'id', 'd3'));
      expect(outcome.closesDialog, isTrue);
      expect((sent(), reads()), (1, 1));
    });

    test('a booking outside the 20 shown is settled all the same: the open '
        'disputes cover them all', () async {
      expect(await onClient('a99'), isA<DisputeNotSeen>());
      clientPage = clientDetailJson(
        openDisputes: [openDisputeJson(id: 'd3', appointmentId: 'a99')],
      );
      expect(await onClient('a99'), isA<DisputeFoundOpen>());
    });

    test('the page is not read, or says nothing of disputes: not '
        'known', () async {
      clientPage = {'error': 'x'};
      expect(await onClient(), isA<DisputeUnanswered>());
      clientPage = clientDetailJson(old: true);
      expect(await onClient(), isA<DisputeUnanswered>());
    });
  });

  group('no answer, from a salon’s page', () {
    setUp(() => opening = (_) => drop());

    test('the booking’s row shows the dispute', () async {
      salonPage = salonWith(
        salonBookingsJson(
          upcoming: [
            bookingJson(
              client: bookingClientJson(),
              dispute: bookingDisputeJson(id: 'd4'),
            ),
          ],
        ),
      );
      expect(
        await onSalon(),
        isA<DisputeFoundOpen>().having((o) => o.id, 'id', 'd4'),
      );
      expect((sent(), reads()), (1, 1));
    });

    test('its row has none, or a resolved one: not seen', () async {
      expect(await onSalon(), isA<DisputeNotSeen>());
      salonPage = salonWith(
        salonBookingsJson(
          upcoming: [
            bookingJson(
              client: bookingClientJson(),
              dispute: bookingDisputeJson(status: 'resolved'),
            ),
          ],
        ),
      );
      expect(await onSalon(), isA<DisputeNotSeen>());
    });

    test('a booking that is not among those shown says nothing: never '
        '« none »', () async {
      expect(await onSalon('a99'), isA<DisputeUnanswered>());
      expect(reads(), 1);
    });

    test('a server that sends no `bookings` says nothing either', () async {
      salonPage = salonWith(null);
      expect(await onSalon(), isA<DisputeUnanswered>());
      expect(salons.bookings, isNull);
    });
  });

  test('no answer, and the page was left: no read', () async {
    opening = (_) => drop();
    here = false;
    for (final act in [onClient, onSalon]) {
      final outcome = await act();
      expect(outcome, isA<DisputeUnanswered>());
      expect(outcome.whenLeft, AdminActionResult.unanswered);
    }
    expect((sent(), reads()), (2, 0));
    await open(look: () => fail('the page was left: it is not read'));
    expect(
      await clients.lookForDispute('a1', isHere: () => false),
      isA<DisputeLookUnknown>(),
    );
    expect(
      await salons.lookForDispute('a1', isHere: () => false),
      isA<DisputeLookUnknown>(),
    );
    expect(reads(), 0);
  });

  test('the look says « checking », and a second press sends '
      'nothing', () async {
    opening = (_) => drop();
    final look = Completer<DisputeLook>();
    final first = open(look: () => look.future);
    await pumpEventQueue();
    expect((disputes.checking, disputes.acting), (true, true));
    expect(await onClient(), isA<DisputeUnanswered>());
    expect(sent(), 1);
    look.complete(const DisputeLookNone());
    expect(await first, isA<DisputeNotSeen>());
    expect((disputes.checking, disputes.acting), (false, false));
  });

  test('the session ended meanwhile', () async {
    opening = (_) async {
      await store.clear();
      return drop();
    };
    final outcome = await onClient();
    expect(outcome, isA<DisputeSessionEnded>());
    expect((outcome.closesDialog, outcome.whenLeft), (true, null));
    expect(reads(), 0);
  });

  test('the session ends while the page is read again', () async {
    opening = (_) => drop();
    final outcome = await open(
      look: () async {
        expect(disputes.checking, isTrue, reason: 'the scenario');
        await service.logout();
        return const DisputeLookNone();
      },
    );
    expect(outcome, isA<DisputeSessionEnded>());
    expect(disputes.checking, isFalse);
  });

  test('no route handled it, and nothing answered the renewal: no '
      'connection, and the page is not read', () async {
    opening = (_) async => refusal(401, 'unauthorized');
    renewal = drop;
    expect(
      await open(look: () => fail('nothing was done: nothing to look for')),
      isA<DisputeRefused>().having(
        (o) => o.message,
        'message',
        kNoConnectionMessage,
      ),
    );
    expect(asked.where((r) => r.url.path == '/admin/disputes'), hasLength(1));
    expect(reads(), 0);
  });

  test('a 401 while the session lasts is a refusal, in the generic '
      'words', () async {
    opening = (_) async => refusal(401, 'unauthorized');
    // The renewal answers 500 here: nothing was handled, the session stays.
    expect(
      await onClient(),
      isA<DisputeRefused>().having(
        (o) => o.message,
        'message',
        kGenericErrorMessage,
      ),
    );
  });

  group('a salon’s bookings', () {
    test('are read with their clients, and are not left in the '
        'salon', () async {
      expect(salons.bookings!.upcoming.items.single.client!.id, 'user_1');
      expect(salons.bookings!.past.total, 1);
      expect(salons.provider!.containsKey('bookings'), isFalse);
    });

    test('are read again alone; leave with another salon', () async {
      salonPage = salonWith(salonBookingsJson(upcoming: []));
      await salons.refresh();
      expect(salons.bookings!.upcoming.total, 0);
      expect(asked.map((r) => r.url.path), ['/admin/providers/provider_9']);
      unawaited(salons.load(SalonId('provider_1')));
      expect(salons.bookings, isNull);
    });
  });
}
