import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/admin_provider_account_lookup.dart';
import 'package:myweli/models/team_member.dart';
import 'package:myweli/services/admin/admin_response.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/interfaces/session_store.dart';

import '../support/admin_salons_fixtures.dart';

/// docs/design/admin-salons-list-owner.md §2.8, §3.6 — « Trouver par
/// e-mail »: the lookup's answer read into its model, « Autres accès »
/// derived from it, and `AdminService.findProviderAccount` against a
/// `MockClient` — what it sends, and every outcome as the CODE the dialog
/// words. The bodies are the backend's
/// (`AdminProviderAccountService.lookup`, `routes/admin/provider-accounts/
/// lookup.dart`): JSON `{error}`, 400 `invalid_input` / `invalid_body`, 404
/// `not_found`.
void main() {
  group('AdminProviderAccountLookup.fromJson', () {
    test('reads the account, its salons and every membership row', () {
      final a = AdminProviderAccountLookup.fromJson(lookupJson());
      expect(a.accountId, 'acc_1');
      expect(a.email, 'awa@example.com');
      expect(a.createdAt, DateTime.utc(2026, 11, 12, 9));
      expect(a.ownedSalons, const [
        AdminLookupOwnedSalon(
          id: SalonId('provider_1'),
          name: 'Beauté Divine',
          status: 'active',
        ),
      ]);
      expect(a.ownedSalons.single.isGone, isFalse);
      expect(a.memberships, const [
        AdminLookupMembership(
          providerId: SalonId('provider_1'),
          salonName: 'Beauté Divine',
          role: TeamRole.owner,
          status: TeamMemberStatus.active,
        ),
        AdminLookupMembership(
          providerId: SalonId('provider_7'),
          salonName: 'Institut Plateau',
          role: TeamRole.manager,
          status: TeamMemberStatus.active,
        ),
      ]);
    });

    test('an owned salon whose record is gone: no name, no status', () {
      final a = AdminProviderAccountLookup.fromJson(
        lookupJson(
          ownedSalons: [
            {'id': 'provider_3', 'name': null, 'status': null},
          ],
          memberships: [],
        ),
      );
      expect(a.ownedSalons.single.id, 'provider_3');
      expect(a.ownedSalons.single.name, isNull);
      expect(a.ownedSalons.single.isGone, isTrue);
    });

    test('a draft with no name yet is NOT gone: it has a status', () {
      final a = AdminProviderAccountLookup.fromJson(
        lookupJson(
          ownedSalons: [
            {'id': 'provider_3', 'name': null, 'status': 'draft'},
          ],
        ),
      );
      expect(a.ownedSalons.single.isGone, isFalse);
    });

    test('an account with no salon and no access', () {
      final a = AdminProviderAccountLookup.fromJson(
        lookupJson(ownedSalons: [], memberships: []),
      );
      expect(a.ownedSalons, isEmpty);
      expect(a.memberships, isEmpty);
      expect(a.otherAccesses, isEmpty);
    });

    test('each role and each access state, as the contract names them', () {
      final a = AdminProviderAccountLookup.fromJson(
        lookupJson(
          ownedSalons: [],
          memberships: [
            lookupMembership(role: 'owner', status: 'active'),
            lookupMembership(role: 'manager', status: 'invited'),
            lookupMembership(role: 'reception', status: 'revoked'),
            lookupMembership(role: 'staff', status: 'active'),
          ],
        ),
      );
      expect(
        [for (final m in a.memberships) m.role],
        [TeamRole.owner, TeamRole.manager, TeamRole.reception, TeamRole.staff],
      );
      expect(
        [for (final m in a.memberships) m.status],
        [
          TeamMemberStatus.active,
          TeamMemberStatus.invited,
          TeamMemberStatus.revoked,
          TeamMemberStatus.active,
        ],
      );
    });

    test('a state this build does not know is none of the three', () {
      final m = AdminLookupMembership.fromJson(
        lookupMembership(status: 'paused'),
      );
      expect(m.status, isNull);
      expect(m.accessLabel, '—');
      expect(m.isActiveOwner, isFalse);
    });

    test('an answer that is not the contract’s does not read', () {
      for (final broken in <Map<String, dynamic>>[
        lookupJson()..remove('accountId'),
        lookupJson()..remove('email'),
        lookupJson()..remove('createdAt'),
        lookupJson(createdAt: 'hier'),
        lookupJson()..remove('ownedSalons'),
        lookupJson()..remove('memberships'),
        {...lookupJson(), 'ownedSalons': 'none'},
        <String, dynamic>{},
      ]) {
        expect(
          () => AdminProviderAccountLookup.fromJson(broken),
          throwsA(anything),
          reason: '$broken',
        );
      }
    });
  });

  group('« Autres accès » — the memberships minus the owned salons’ owner '
      'rows', () {
    AdminProviderAccountLookup read({
      required List<Map<String, dynamic>> owned,
      required List<Map<String, dynamic>> memberships,
    }) => AdminProviderAccountLookup.fromJson(
      lookupJson(ownedSalons: owned, memberships: memberships),
    );

    const p1 = {
      'id': 'provider_1',
      'name': 'Beauté Divine',
      'status': 'active',
    };
    const p2 = {'id': 'provider_2', 'name': 'Beauté 2', 'status': 'draft'};

    test('the fixture: the owner row leaves, the manager row stays', () {
      final a = AdminProviderAccountLookup.fromJson(lookupJson());
      expect(a.memberships, hasLength(2));
      expect(a.otherAccesses.map((m) => m.providerId), ['provider_7']);
      expect(a.otherAccesses.single.role, TeamRole.manager);
    });

    test('an owner of two salons and nothing else has no other access', () {
      final a = read(
        owned: [p1, p2],
        memberships: [
          lookupMembership(),
          lookupMembership(providerId: 'provider_2', salonName: 'Beauté 2'),
        ],
      );
      expect(a.otherAccesses, isEmpty);
    });

    test('only ACTIVE OWNER rows leave; every other row of an owned salon '
        'stays', () {
      final a = read(
        owned: [p1],
        memberships: [
          lookupMembership(), // active owner: listed above already
          lookupMembership(status: 'revoked'), // an owner row, removed
          lookupMembership(status: 'invited'), // an owner row, not accepted
          lookupMembership(role: 'manager'), // another role in the same salon
        ],
      );
      expect(
        [for (final m in a.otherAccesses) (m.role, m.status)],
        [
          (TeamRole.owner, TeamMemberStatus.revoked),
          (TeamRole.owner, TeamMemberStatus.invited),
          (TeamRole.manager, TeamMemberStatus.active),
        ],
      );
    });

    test('an active owner row of a salon NOT listed as owned stays', () {
      // The server lists every active owner row's salon as owned; a row it
      // did not list is shown rather than dropped — nothing is hidden twice.
      final a = read(
        owned: [p1],
        memberships: [
          lookupMembership(),
          lookupMembership(providerId: 'provider_5', salonName: 'Ailleurs'),
        ],
      );
      expect(a.otherAccesses.map((m) => m.providerId), ['provider_5']);
    });

    test('a salon owned through the account’s link alone keeps its other '
        'rows', () {
      // Owned (the legacy link), with no owner row: only a removed access.
      final a = read(
        owned: [p1],
        memberships: [lookupMembership(role: 'staff', status: 'revoked')],
      );
      expect(a.otherAccesses, hasLength(1));
    });

    test('the order is the server’s', () {
      final a = read(
        owned: [],
        memberships: [
          lookupMembership(providerId: 'provider_8', role: 'staff'),
          lookupMembership(providerId: 'provider_3', role: 'reception'),
        ],
      );
      expect(a.otherAccesses.map((m) => m.providerId), [
        'provider_8',
        'provider_3',
      ]);
    });
  });

  group('the access in words (§2.10)', () {
    test('the three states', () {
      expect(adminAccessLabel(TeamMemberStatus.active), 'Actif');
      expect(
        adminAccessLabel(TeamMemberStatus.invited),
        'Invitation en attente',
      );
      expect(adminAccessLabel(TeamMemberStatus.revoked), 'Accès retiré');
      expect(adminAccessLabel(null), '—');
    });

    test('a membership words its own', () {
      expect(
        AdminLookupMembership.fromJson(
          lookupMembership(status: 'invited'),
        ).accessLabel,
        'Invitation en attente',
      );
    });
  });

  group('AdminLookupFailure.ofCode — what the dialog words', () {
    test('the three codes it has words for; everything else is « other »', () {
      expect(
        AdminLookupFailure.ofCode('not_found'),
        AdminLookupFailure.notFound,
      );
      expect(
        AdminLookupFailure.ofCode('invalid_input'),
        AdminLookupFailure.invalidInput,
      );
      expect(
        AdminLookupFailure.ofCode('network'),
        AdminLookupFailure.noConnection,
      );
      for (final code in [
        null,
        'invalid_body',
        'bad_response',
        'forbidden',
        'unauthorized',
        'session_unavailable',
        kRouteMissingCode,
      ]) {
        expect(
          AdminLookupFailure.ofCode(code),
          AdminLookupFailure.other,
          reason: '$code',
        );
      }
    });
  });

  group('AdminService.findProviderAccount', () {
    late InMemorySessionStore store;

    setUp(() async {
      store = InMemorySessionStore();
      await store.save(jsonEncode({'token': 't', 'refreshToken': 'r'}));
    });

    AdminService svc(MockClient c) =>
        AdminService(client: c, baseUrl: 'http://x', store: store);

    AdminService answering(int status, Object body) => svc(
      MockClient(
        (_) async => http.Response(
          body is String ? body : jsonEncode(body),
          status,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );

    test('POSTs the address in the BODY, and in no web address', () async {
      late http.Request asked;
      final s = svc(
        MockClient((req) async {
          asked = req;
          return http.Response(
            jsonEncode(lookupJson()),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final res = await s.findProviderAccount('awa@example.com');

      expect(asked.method, 'POST');
      expect(asked.url.path, '/admin/provider-accounts/lookup');
      expect(asked.url.hasQuery, isFalse);
      expect('${asked.url}', isNot(contains('@')));
      expect('${asked.url}', isNot(contains('awa')));
      expect(asked.headers['Authorization'], 'Bearer t');
      expect(asked.headers['content-type'], startsWith('application/json'));
      expect(jsonDecode(asked.body), {'email': 'awa@example.com'});

      expect(res.success, isTrue);
      expect(res.data, AdminProviderAccountLookup.fromJson(lookupJson()));
      expect(res.data!.otherAccesses.single.providerId, 'provider_7');
    });

    test('the address is sent trimmed, its case kept', () async {
      late http.Request asked;
      final s = svc(
        MockClient((req) async {
          asked = req;
          return http.Response(jsonEncode(lookupJson()), 200);
        }),
      );
      await s.findProviderAccount('  Awa.Kone@Example.com ');
      expect(jsonDecode(asked.body), {'email': 'Awa.Kone@Example.com'});
    });

    test('404 `not_found` is « no account » — never a missing route', () async {
      final res = await answering(404, {
        'error': 'not_found',
      }).findProviderAccount('nobody@example.com');
      expect(res.success, isFalse);
      expect(res.code, 'not_found');
      expect(res.routeMissing, isFalse);
      expect(AdminLookupFailure.ofCode(res.code), AdminLookupFailure.notFound);
    });

    test('a 404 that is not the server’s JSON is « other », not « no '
        'account » and not a missing route', () async {
      final res = await answering(
        404,
        'Route not found',
      ).findProviderAccount('awa@example.com');
      expect(res.success, isFalse);
      expect(res.code, isNull);
      expect(res.routeMissing, isFalse);
      expect(AdminLookupFailure.ofCode(res.code), AdminLookupFailure.other);
    });

    test('400 `invalid_input`: the server refuses the address', () async {
      final res = await answering(400, {
        'error': 'invalid_input',
      }).findProviderAccount('a@@b');
      expect(res.success, isFalse);
      expect(res.code, 'invalid_input');
      expect(
        AdminLookupFailure.ofCode(res.code),
        AdminLookupFailure.invalidInput,
      );
    });

    test('no answer at all is `network`', () async {
      final s = svc(
        MockClient((req) async => throw http.ClientException('offline')),
      );
      final res = await s.findProviderAccount('awa@example.com');
      expect(res.success, isFalse);
      expect(res.code, 'network');
      expect(res.error, kNoConnectionMessage);
      expect(
        AdminLookupFailure.ofCode(res.code),
        AdminLookupFailure.noConnection,
      );
    });

    test('every other failure is « other »', () async {
      final cases = <(int, Object)>[
        (400, {'error': 'invalid_body'}),
        (403, {'error': 'forbidden'}),
        (500, {'error': 'internal_error'}),
        (500, '<html>Bad gateway</html>'),
        (502, ''),
      ];
      for (final (status, body) in cases) {
        final res = await answering(
          status,
          body,
        ).findProviderAccount('awa@example.com');
        expect(res.success, isFalse, reason: '$status $body');
        expect(
          AdminLookupFailure.ofCode(res.code),
          AdminLookupFailure.other,
          reason: '$status $body',
        );
      }
    });

    test('a 200 this build cannot read is `bad_response`, never half an '
        'account', () async {
      final res = await answering(
        200,
        lookupJson()..remove('createdAt'),
      ).findProviderAccount('awa@example.com');
      expect(res.success, isFalse);
      expect(res.data, isNull);
      expect(res.code, 'bad_response');
      expect(AdminLookupFailure.ofCode(res.code), AdminLookupFailure.other);
    });
  });
}
