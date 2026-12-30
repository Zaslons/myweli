import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/analytics/revenue_analytics_service.dart';
import 'package:myweli_backend/src/analytics/revenue_period.dart';
import 'package:myweli_backend/src/appointments/appointment_lifecycle_service.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/appointments/booking_service.dart';
import 'package:myweli_backend/src/appointments/journal_service.dart';
import 'package:myweli_backend/src/appointments/pro_appointment_service.dart';
import 'package:myweli_backend/src/appointments/slot_service.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/clients/clients_repository.dart';
import 'package:myweli_backend/src/clients/clients_service.dart';
import 'package:myweli_backend/src/clients/provider_audit_log.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:test/test.dart';

import '../../routes/appointments/[id]/index.dart' as detail;
import '../../routes/appointments/index.dart' as list;
import '../contract/openapi_shape.dart';
import 'client_contact_contract.dart';

class _MockRequestContext extends Mock implements RequestContext {}

/// The trail is down: every write to it fails.
class _BrokenAudit extends InMemoryProviderAuditLogRepository {
  @override
  Future<void> log({
    required String providerId,
    required String actorAccountId,
    required String action,
    String? targetId,
    Map<String, dynamic> meta = const {},
  }) async => throw StateError('audit down');
}

/// Dart source without its comments: a rule must be read in the code, not in
/// the sentence about it.
String _code(File f) => f
    .readAsLinesSync()
    .map((l) {
      final i = l.indexOf('//');
      return i < 0 ? l : l.substring(0, i);
    })
    .join('\n');

/// Decision 297 — docs/design/client-phone-for-salon.md §10: the rules on
/// the in-memory twin, the route, and the answers that must NOT carry it.
void main() {
  final tokens = TokenService(secret: 'test-secret');

  ContactWorld world({ProviderAuditLogRepository? audit}) {
    final appts = InMemoryAppointmentRepository();
    // A copy: the tests below write to it, and the default shares the global
    // seed.
    final providers = InMemoryProvidersRepository(
      (jsonDecode(jsonEncode(seedProviders)) as List)
          .cast<Map<String, dynamic>>(),
    );
    return ContactWorld(
      users: InMemoryAuthRepository(tokens: tokens, echoDevCode: true),
      providerAuth: InMemoryProviderAuthRepository(
        tokens: tokens,
        echoDevCode: true,
      ),
      memberships: InMemoryMembershipRepository(),
      providers: providers,
      appts: appts,
      cards: InMemoryClientsRepository(appointments: appts),
      audit: audit ?? InMemoryProviderAuditLogRepository(),
      // `byId` hands out the stored map itself.
      setTimezone: (id, tzName) async =>
          (await providers.byId(id))!['timezone'] = tzName,
    );
  }

  group('the rules, in memory', () {
    clientContactContract(() async => world());
  });

  test('a read that cannot be recorded is not given', () async {
    final w = world(audit: _BrokenAudit());
    final owner = await w.owner('provider1');
    final c = await w.client(phone: '+2250700000101');
    await w.booking('b', userId: c.id);
    await expectLater(w.journal.booking(owner, 'b'), throwsStateError);
  });

  group('GET /appointments/{id}', () {
    late ContactWorld w;
    late String owner;
    late AuthUser awa;
    const number = '+2250799887766';

    RequestContext ctx(Request request) {
      final context = _MockRequestContext();
      when(() => context.request).thenReturn(request);
      when(() => context.read<TokenService>()).thenReturn(tokens);
      when(() => context.read<AppointmentRepository>()).thenReturn(w.appts);
      when(() => context.read<ProvidersRepository>()).thenReturn(w.providers);
      when(() => context.read<MembershipService>()).thenReturn(w.members);
      when(() => context.read<AuthRepository>()).thenReturn(w.users);
      when(() => context.read<ClientsService>()).thenReturn(w.clients);
      when(() => context.read<JournalService>()).thenReturn(w.journal);
      return context;
    }

    Request request(
      String id, {
      String? sub,
      String? role,
      String? method,
      String query = '',
    }) {
      final headers = {
        if (sub != null)
          'Authorization':
              'Bearer ${tokens.issueAccessToken(subject: sub, role: role!).token}',
      };
      final uri = Uri.parse('http://localhost/appointments/$id$query');
      return Request(method ?? 'GET', uri, headers: headers);
    }

    Future<Response> get(String id, {String? sub, String? role}) =>
        detail.onRequest(ctx(request(id, sub: sub, role: role)), id);

    Future<Map<String, dynamic>> body(Response r) async =>
        jsonDecode(await r.body()) as Map<String, dynamic>;

    setUp(() async {
      w = world();
      owner = await w.owner('provider1');
      awa = await w.client(phone: number);
      await w.booking('b', userId: awa.id, notes: 'Cheveux fragiles');
    });

    test('its salon: the list’s row, plus the contact, never cached, and as '
        'the contract says', () async {
      final res = await get('b', sub: owner, role: 'provider');
      expect(res.statusCode, HttpStatus.ok);
      expect(res.headers['Cache-Control'], 'private, no-store');
      final one = await body(res);
      expect(one['clientContact'], {'phone': number, 'verified': false});
      expect(
        OpenApiShape().checkResponse('/appointments/{id}', 'get', 200, one),
        isEmpty,
      );

      final all = await body(
        await list.onRequest(
          ctx(
            Request.get(
              Uri.parse('http://localhost/appointments'),
              headers: {
                'Authorization':
                    'Bearer ${tokens.issueAccessToken(subject: owner, role: 'provider').token}',
              },
            ),
          ),
        ),
      );
      final row = (all['items'] as List).single as Map<String, dynamic>;
      // The note is on both: the list's row opens the page at once
      // (docs/design/salon-sees-booking-note.md §3.2).
      expect(row['notes'], 'Cheveux fragiles');
      expect(one..remove('clientContact'), row);
    });

    test('the client who booked: the salon’s facts as before, no contact, no '
        'line in the trail', () async {
      final res = await get('b', sub: awa.id, role: 'user');
      expect(res.statusCode, HttpStatus.ok);
      expect(res.headers.containsKey('Cache-Control'), isFalse);
      final mine = await body(res);
      expect(mine['providerName'], isNotNull, reason: 'the client’s read');
      for (final key in [
        'clientContact',
        'salonClientId',
        'clientDisplayName',
        'clientNoShowCount',
      ]) {
        expect(mine.containsKey(key), isFalse, reason: key);
      }
      expect(await w.contactReads('provider1'), isEmpty);
    });

    test('the salon open on the screen: another one’s booking is refused, and '
        'nothing is read for it', () async {
      Future<int> asked(String query) async => (await detail.onRequest(
        ctx(request('b', sub: owner, role: 'provider', query: query)),
        'b',
      )).statusCode;
      expect(await asked('?salonId=provider2'), HttpStatus.forbidden);
      expect(await w.contactReads('provider1'), isEmpty);
      expect(await asked('?salonId=provider1'), HttpStatus.ok);
      expect(await w.contactReads('provider1'), hasLength(1));
    });

    test('everybody else is refused', () async {
      final other = await w.client(phone: '+2250700000303');
      for (final (who, sub, role, status, error) in [
        ('another client', other.id, 'user', HttpStatus.forbidden, 'forbidden'),
        (
          'an administrator',
          'admin_1',
          'admin',
          HttpStatus.forbidden,
          'forbidden',
        ),
        (
          'another salon',
          await w.owner('provider2'),
          'provider',
          HttpStatus.forbidden,
          'forbidden',
        ),
        // A salon's token whose subject is the booking's client: the role
        // decides, not a matching id.
        (
          'the client’s id under a salon’s role',
          awa.id,
          'provider',
          HttpStatus.forbidden,
          'forbidden',
        ),
      ]) {
        final res = await get('b', sub: sub, role: role);
        expect(res.statusCode, status, reason: who);
        expect(await body(res), {'error': error}, reason: who);
      }
      final unknown = await get('nope', sub: owner, role: 'provider');
      expect(unknown.statusCode, HttpStatus.notFound);
      expect(await body(unknown), {'error': 'not_found'});
      expect((await get('b')).statusCode, HttpStatus.unauthorized);
      final post = await detail.onRequest(
        ctx(request('b', sub: owner, role: 'provider', method: 'POST')),
        'b',
      );
      expect(post.statusCode, HttpStatus.methodNotAllowed);
      expect(await w.contactReads('provider1'), isEmpty);
    });

    // The salon's own whole-list answers, and every answer to its actions.
    // The number is one nobody else has, so a copy of it anywhere is found.
    test('no other answer to a salon carries the number', () async {
      final slots = SlotService(w.providers, w.appts);
      final pro = ProAppointmentService(
        w.members,
        w.appts,
        clients: w.clients,
        providers: w.providers,
      );
      final lifecycle = AppointmentLifecycleService(
        w.appts,
        slots,
        w.providers,
      );
      // Real instants: the slot engine and « arrivé » read the wall clock.
      final now = DateTime.now().toUtc();
      w.now = now;
      var monday = DateTime.utc(now.year, now.month, now.day + 1, 10);
      while (monday.weekday != DateTime.monday) {
        monday = monday.add(const Duration(days: 1));
      }
      var n = 0;
      Future<String> fresh(String status, {DateTime? at}) async {
        final id = 'x${n++}';
        await w.booking(
          id,
          userId: awa.id,
          status: status,
          at: at ?? monday.add(Duration(days: 7, minutes: 40 * n)),
        );
        return id;
      }

      final answers = <String, Object?>{};
      void keep(String what, ({bool ok, String? error, Object? body}) r) {
        expect(r.ok, isTrue, reason: 'the scenario: $what (${r.error})');
        answers[what] = r.body;
      }

      ({bool ok, String? error, Object? body}) of(ProLifecycleResult r) =>
          (ok: r.ok, error: r.error, body: r.appointment);

      keep('accept', of(await pro.accept(await fresh('pending'), owner)));
      keep('reject', of(await pro.reject(await fresh('pending'), owner)));
      final today = await fresh('confirmed', at: now);
      keep('arrive', of(await pro.arrive(today, owner, now: now)));
      keep('complete', of(await pro.complete(today, owner)));
      keep('no-show', of(await pro.noShow(await fresh('confirmed'), owner)));
      final moved = await lifecycle.rescheduleByProvider(
        await fresh('confirmed'),
        'provider1',
        monday.add(const Duration(hours: 4)),
      );
      keep('reschedule', (
        ok: moved.ok,
        error: moved.error,
        body: moved.appointment,
      ));
      final manual =
          await BookingService(
            w.providers,
            w.appts,
            slots,
            clients: w.clients,
          ).bookManual(
            providerId: 'provider1',
            serviceIds: ['service1'],
            appointmentDateTime: monday.add(const Duration(days: 1)),
            clientName: 'Awa',
          );
      keep('a booking the salon enters', (
        ok: manual.ok,
        error: manual.error,
        body: manual.appointment,
      ));

      final rows = await list.onRequest(
        ctx(
          Request.get(
            Uri.parse('http://localhost/appointments'),
            headers: {
              'Authorization':
                  'Bearer ${tokens.issueAccessToken(subject: owner, role: 'provider').token}',
            },
          ),
        ),
      );
      final listed = await body(rows);
      expect(listed['total'], greaterThan(5), reason: 'the scenario');
      answers['the list'] = listed;
      final day = await w.journal.dayFor(owner, 'provider1', now);
      expect(day.data!['appointments'], isNotEmpty, reason: 'the scenario');
      keep('the journal', (ok: day.ok, error: day.error, body: day.data));

      final card = (await w.cards.byUserId('provider1', awa.id))!['id'];
      final opened = await w.clients.card(owner, 'provider1', card as String);
      expect(opened.data!['upcoming'], isNotNull, reason: 'the scenario');
      keep('the card', (ok: opened.ok, error: opened.error, body: opened.data));
      final visits = await w.clients.visits(owner, 'provider1', card);
      expect(visits.data!['items'], isNotEmpty, reason: 'the scenario');
      keep('the visits', (
        ok: visits.ok,
        error: visits.error,
        body: visits.data,
      ));
      final base = await w.clients.list(owner, 'provider1');
      keep('the client base', (
        ok: base.ok,
        error: base.error,
        body: base.data,
      ));

      final revenue = RevenueAnalyticsService(
        w.members,
        w.appts,
        w.providers,
        w.cards,
      );
      const month = RevenueQuery(kind: RevenuePeriodKind.month);
      final ledger = await revenue.ledger(
        owner,
        'provider1',
        month,
        status: RevenueLedgerStatus.completed,
        page: 1,
        pageSize: 20,
      );
      expect(ledger.data!['items'], isNotEmpty, reason: 'the scenario');
      keep('the revenue ledger', (
        ok: ledger.ok,
        error: ledger.error,
        body: ledger.data,
      ));

      for (final e in answers.entries) {
        final text = jsonEncode(e.value);
        expect(text, isNot(contains('clientContact')), reason: e.key);
        expect(text, isNot(contains(number.substring(1))), reason: e.key);
      }
      expect(
        await w.contactReads('provider1'),
        isEmpty,
        reason: 'and none of them read it',
      );
    });

    // What the test above cannot see: an answer it does not call (the dashboard,
    // the administrator's pages), or one added later. Only two files may name
    // the field, one may ask for the number, and the files that read ANY
    // account's number are these: a new one is a new reader, so check who
    // receives it before adding it. Blind spot: a SQL join on `phone_number`.
    test('one reader of the number, and one answer that carries it', () {
      final sources = [
        for (final dir in ['lib', 'routes'])
          for (final f in Directory(dir).listSync(recursive: true))
            if (f is File && f.path.endsWith('.dart')) f,
      ];
      List<String> naming(Pattern p) => [
        for (final f in sources)
          if (_code(f).contains(p)) f.path,
      ]..sort();
      expect(naming("'clientContact'"), [
        'lib/src/appointments/journal_service.dart',
        'lib/src/clients/clients_service.dart', // the off-day mask removes it
      ]);
      expect(naming('.contactOf('), [
        'lib/src/appointments/journal_service.dart',
      ]);
      expect(
        '.contactOf('
            .allMatches(
              _code(File('lib/src/appointments/journal_service.dart')),
            )
            .length,
        1,
      );
      expect(
        naming(RegExp(r'\.phoneNumber\b')),
        [
          // Accounts and their own answers.
          'lib/src/auth/auth_repository.dart',
          'lib/src/auth/provider_auth_repository.dart',
          'lib/src/db/postgres_auth_repository.dart',
          // A Pro account's number, not a client's.
          'lib/src/access/membership_service.dart',
          'lib/src/access/salon_directory_service.dart',
          'lib/src/salon_provisioning_service.dart',
          // The salon owner's, for an ADMIN only: the Salons list, the
          // validation queue and the request's page read it through this one
          // reader (docs/design/admin-salons-list-owner.md §5.1). It took
          // the validation service's place in this list.
          'lib/src/access/salon_owner_contacts.dart',
          // A client's own, for an ADMIN only: the Clients' row, which used to
          // be `toJson()` and is now built key by key
          // (docs/design/admin-clients-page-erase.md §3.1). Never a booking's.
          'lib/src/admin/admin_user_service.dart',
          // A client's: a proven one on their card, the contact of this test.
          'lib/src/clients/clients_service.dart',
          // A client's: where MyWeli's own message goes, and the manual bookings
          // a proven number finds for its owner.
          'lib/src/messaging/booking_notifier.dart',
          'routes/appointments/index.dart',
        ]..sort(),
      );
      // The owner's number leaves that reader as `.phone` and inside
      // `toAdminJson()`, which the scan above cannot see. So the files that
      // may hold the reader are pinned too: each answers an admin only.
      expect(naming('SalonOwnerContact'), [
        'lib/src/access/salon_owner_contacts.dart',
        'lib/src/admin/admin_provider_service.dart',
        'lib/src/dependencies.dart',
        'lib/src/validation/salon_validation_service.dart',
      ]);
      expect(naming(RegExp(r'\.booking\(\s*principal')), [
        'routes/appointments/[id]/index.dart',
      ]);
    });
  });
}
