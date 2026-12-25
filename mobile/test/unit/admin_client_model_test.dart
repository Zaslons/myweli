import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/utils/app_locale.dart';
import 'package:myweli/core/utils/client_labels.dart';
import 'package:myweli/models/admin_client.dart';

import '../support/admin_clients_fixtures.dart';

/// What the console reads of a client
/// (docs/design/admin-clients-page-erase.md §3, §5.2, §8.5 item 1): leniently,
/// and never inventing what a server did not say.
void main() {
  setUpAll(initAppFormatting);

  group('a client', () {
    test('every key is read', () {
      final c = AdminClient.fromJson(
        clientRow(emailVerified: false, reviewAccount: true),
      );
      expect(c.id, 'user_1');
      expect(c.name, 'Awa Koné');
      expect((c.email, c.emailVerified), (kClientEmail, false));
      expect((c.phoneNumber, c.phoneVerified), ('+2250700000001', true));
      expect(c.signInMethods, ['google', 'email', 'phone']);
      expect(c.knowsSignIn, isTrue);
      expect(c.reviewAccount, isTrue);
      expect((c.status, c.state), ('active', AdminClientStatus.active));
      expect(c.createdAt, DateTime.utc(2026, 11, 12, 9));
    });

    test('no way in is proven: known, and none', () {
      final c = AdminClient.fromJson(clientRow(signInMethods: const []));
      expect((c.signInMethods.length, c.knowsSignIn), (0, true));
    });

    test('an older server: the ways to sign in are not known', () {
      final c = AdminClient.fromJson(clientRow(old: true));
      expect((c.signInMethods.length, c.knowsSignIn), (0, false));
      expect((c.email, c.createdAt), (null, null));
      expect(c.reviewAccount, isFalse);
    });

    test('a status this build does not know stays as sent, and is neither '
        'active nor banned', () {
      final c = AdminClient.fromJson(clientRow(status: 'frozen'));
      expect(c.status, 'frozen');
      expect(c.state, AdminClientStatus.unknown);
      expect(c.isBanned, isFalse);
    });

    test('without an id it is refused', () {
      expect(
        () => AdminClient.fromJson({...clientRow()}..remove('id')),
        throwsFormatException,
      );
    });
  });

  group('a page of the list', () {
    test('its rows and the server’s count', () {
      final page = AdminClientsPage.fromJson(
        clientsPage(items: clientRows(2), total: 51),
      );
      expect(page.items.map((c) => c.id), ['user_1', 'user_2']);
      expect((page.total, page.page, page.pageSize), (51, 1, 50));
    });

    test('a row that cannot be read is dropped, the total stays', () {
      final page = AdminClientsPage.fromJson(
        clientsPage(
          items: [
            clientRow(),
            {'name': 'sans id'},
          ],
          total: 2,
        ),
      );
      expect((page.items.length, page.total), (1, 2));
    });

    group('how many other accounts carry a row’s number', () {
      AdminClientsPage read(Object? sent) => AdminClientsPage.fromJson(
        clientsPage(
          items: [
            {...clientRow(), 'phoneAlsoOn': sent},
            clientRow(id: 'user_2'),
          ],
        ),
      );

      test('as sent, by account id, beside the rows and not in them', () {
        final page = AdminClientsPage.fromJson(
          clientsPage(items: clientRows(3), alsoOn: {'user_1': 2, 'user_3': 1}),
        );
        expect(page.phoneAlsoOn, {'user_1': 2, 'user_3': 1});
        expect([for (final c in page.items) page.othersOn(c.id)], [2, 0, 1]);
        expect(page.othersOn(ClientId('user_99')), 0, reason: 'no such row');
        // The rows are the rows a ban answers: the count is not theirs.
        expect(page.items.first, AdminClient.fromJson(clientRows(1).single));
      });

      test('a server that does not send it: none, and the rows are read', () {
        final page = AdminClientsPage.fromJson(
          clientsPage(items: clientRows(2), counts: false),
        );
        expect(page.items, hasLength(2));
        expect(page.phoneAlsoOn, isEmpty);
        expect(page.othersOn(ClientId('user_1')), 0);
      });

      test('what is not a count is none, and takes neither its row nor the '
          'page down', () {
        for (final sent in <Object?>[null, '3', -2, 0, true, <Object>[]]) {
          final page = read(sent);
          expect(page.phoneAlsoOn, isEmpty, reason: '$sent');
          expect(page.items, hasLength(2), reason: '$sent');
        }
        // As a wrong server would send them: read from JSON text. On the
        // Dart VM, where these tests run, « 1e999 » is a double and is
        // refused as one. The console runs compiled to JavaScript, where it
        // would pass for a whole number: `_others` asks `isFinite` for that,
        // and no test here runs there. That one check is held by reading.
        for (final sent in ['1.9', '0.5', '1e999', '-1e999']) {
          final page = read(jsonDecode(sent));
          expect(page.phoneAlsoOn, isEmpty, reason: sent);
          expect(page.items, hasLength(2), reason: sent);
        }
        expect(read(jsonDecode('7')).phoneAlsoOn, {'user_1': 7});
      });

      test('a row that cannot be read is dropped with its count', () {
        final page = AdminClientsPage.fromJson(
          clientsPage(
            items: [
              clientRow(),
              {'name': 'sans id', 'phoneAlsoOn': 4},
            ],
            alsoOn: {'user_1': 1},
          ),
        );
        expect(page.items.single.id, 'user_1');
        expect(page.phoneAlsoOn, {'user_1': 1});
      });

      test('two pages that differ by a count alone are not the same '
          'page', () {
        AdminClientsPage of(int others) =>
            AdminClientsPage.fromJson(clientsPage(alsoOn: {'user_1': others}));
        expect(of(1), of(1));
        expect(of(1), isNot(of(2)));
        expect(of(1), isNot(of(0)));
      });

      test('the count cannot be changed from outside the page', () {
        final page = AdminClientsPage.fromJson(
          clientsPage(alsoOn: {'user_1': 1}),
        );
        expect(
          () => page.phoneAlsoOn[ClientId('user_2')] = 3,
          throwsUnsupportedError,
        );
      });
    });

    test('what is not a list of clients is refused, never read as none', () {
      expect(() => AdminClientsPage.fromJson(const {}), throwsFormatException);
      expect(
        () => AdminClientsPage.fromJson(
          clientsPage(
            items: [
              {'name': 'sans id'},
            ],
          ),
        ),
        throwsFormatException,
      );
    });
  });

  group('a client’s page', () {
    test('its bookings, its counts, its disputes, its last suspension', () {
      final d = AdminClientDetail.fromJson(
        clientDetailJson(
          bookings: bookingsJson(
            upcoming: [bookingJson(dispute: bookingDisputeJson())],
            upcomingTotal: 21,
          ),
          openDisputes: [openDisputeJson()],
          suspension: suspensionJson(liftedAt: '2026-12-02T10:00:00.000Z'),
        ),
      );
      final next = d.bookings!.upcoming;
      expect((next.items.length, next.total), (1, 21));
      final b = next.items.single;
      expect((b.id, b.status, b.totalPrice), ('a1', 'confirmed', 15000));
      expect(b.at, DateTime.utc(2027, 1, 12, 9));
      expect((b.salon!.id, b.salon!.name), ('provider_9', 'Salon Belle Vue'));
      expect((b.dispute!.id, b.dispute!.isOpen), ('d1', true));
      final counts = d.bookings!.counts!;
      expect((counts.completed, counts.cancelled, counts.noShow), (3, 1, 0));
      expect(d.openDisputes.single.appointmentId, 'a1');
      expect(d.knowsOpenDisputes, isTrue);
      expect(d.lastSuspension!.reason, 'Rendez-vous non honorés');
      expect(d.lastSuspension!.liftedAt, DateTime.utc(2026, 12, 2, 10));
    });

    test('an older server: no `bookings` is NOT « no booking »', () {
      final d = AdminClientDetail.fromJson(clientDetailJson(old: true));
      expect(d.bookings, isNull);
      expect(d.openDisputes, isEmpty);
      expect(d.knowsOpenDisputes, isFalse);
      expect(d.lastSuspension, isNull);
    });

    test('a section that is missing is not an empty one', () {
      expect(AdminBookings.maybe({...bookingsJson()}..remove('past')), isNull);
      expect(AdminBookings.maybe(const []), isNull);
      expect(
        AdminBookings.maybe(bookingsJson(upcoming: [], past: []))!.past.total,
        0,
      );
    });

    test('a booking that cannot be read is dropped, the others and the '
        'total stay', () {
      final b = AdminBookings.maybe(
        bookingsJson(
          upcoming: [
            bookingJson(),
            bookingJson(id: 'bad', at: 'pas une date'),
            bookingJson(id: 'a3'),
          ],
        ),
      )!;
      expect(b.upcoming.items.map((x) => x.id), ['a1', 'a3']);
      expect(b.upcoming.total, 3);
    });

    test('an open dispute that cannot be read leaves the list in doubt', () {
      final d = AdminClientDetail.fromJson(
        clientDetailJson(
          openDisputes: [
            openDisputeJson(),
            {'id': 'd2'},
          ],
        ),
      );
      expect(d.openDisputes.single.id, 'd1');
      expect(d.knowsOpenDisputes, isFalse);
    });

    test('a salon that no longer exists', () {
      expect(AdminBooking.fromJson(bookingJson(salon: null)).salon, isNull);
    });

    group('« ce numéro figure aussi sur … »', () {
      int read(Map<String, dynamic> json) =>
          AdminClientDetail.fromJson(json).phoneAlsoOn;

      test('the count of the other accounts, as sent', () {
        expect(read(clientDetailJson()), 0);
        expect(read(clientDetailJson(phoneAlsoOn: 1)), 1);
        expect(read(clientDetailJson(phoneAlsoOn: 3)), 3);
      });

      test('a server that does not send it: none, and nothing else of the '
          'page is lost', () {
        final d = AdminClientDetail.fromJson(
          clientDetailJson(phoneAlsoOn: null),
        );
        expect(d.phoneAlsoOn, 0);
        expect(d.bookings, isNotNull);
        expect(read(clientDetailJson(old: true)), 0);
      });

      test('what is not a count is none: never a sentence about fewer than '
          'no account, nor about words', () {
        for (final sent in <Object?>[null, '3', -2, true, <Object>[]]) {
          expect(
            read({...clientDetailJson(), 'phoneAlsoOn': sent}),
            0,
            reason: '$sent',
          );
        }
      });

      test('a fraction is not rounded into a count, and a number too large '
          'to be one does not take the page down', () {
        // As a wrong server would send them: read from JSON text.
        for (final sent in ['1.9', '0.5', '1e999', '-1e999']) {
          final json = {...clientDetailJson(), 'phoneAlsoOn': jsonDecode(sent)};
          expect(read(json), 0, reason: sent);
          // The rest of the page is read all the same.
          expect(
            AdminClientDetail.fromJson(json).bookings,
            isNotNull,
            reason: sent,
          );
        }
        expect(
          read({...clientDetailJson(), 'phoneAlsoOn': jsonDecode('7')}),
          7,
        );
      });

      test('a ban’s answer has no count: the page keeps its own', () {
        final before = AdminClientDetail.fromJson(
          clientDetailJson(phoneAlsoOn: 2),
        );
        expect(clientStatusJson().containsKey('phoneAlsoOn'), isFalse);
        final after = before.withStatus(
          AdminClientStatusChange.fromJson(clientStatusJson()),
        );
        expect(after.client.isBanned, isTrue, reason: 'the scenario');
        expect(after.phoneAlsoOn, 2);
      });

      test('two pages that differ by it alone are not the same page', () {
        final one = AdminClientDetail.fromJson(
          clientDetailJson(phoneAlsoOn: 1),
        );
        final two = AdminClientDetail.fromJson(
          clientDetailJson(phoneAlsoOn: 2),
        );
        expect(one == two, isFalse);
        expect(
          one,
          AdminClientDetail.fromJson(clientDetailJson(phoneAlsoOn: 1)),
        );
      });
    });

    test('a ban’s answer takes the place of the client and its suspension; '
        'the bookings and the disputes stay', () {
      final before = AdminClientDetail.fromJson(
        clientDetailJson(openDisputes: [openDisputeJson()]),
      );
      final after = before.withStatus(
        AdminClientStatusChange.fromJson(clientStatusJson()),
      );
      expect(after.client.isBanned, isTrue);
      expect(after.lastSuspension, isNotNull);
      expect(after.bookings, before.bookings);
      expect(after.openDisputes, before.openDisputes);
      expect(after.knowsOpenDisputes, isTrue);
    });
  });

  test('a salon’s bookings: who each is for', () {
    AdminBookingClient read(Map<String, dynamic> client) =>
        AdminBooking.fromJson(bookingJson(client: client)).client!;

    final account = read(bookingClientJson());
    expect(account.kind, AdminBookingClientKind.account);
    expect((account.id, account.name), ('user_1', 'Awa Koné'));
    final manual = read(bookingClientJson(kind: 'manual'));
    expect((manual.kind, manual.id), (AdminBookingClientKind.manual, null));
    expect(
      read(bookingClientJson(kind: 'gone')).kind,
      AdminBookingClientKind.gone,
    );
    final other = read({'kind': 'group', 'id': 'g1', 'name': 'Un groupe'});
    expect((other.kind, other.id), (AdminBookingClientKind.unknown, null));
    expect(AdminBookings.maybe(salonBookingsJson())!.counts, isNull);
  });

  group('« Trouver par e-mail »', () {
    test('the account', () {
      final a = AdminClientLookup.fromJson(clientLookupJson());
      expect((a.id, a.email, a.status), ('user_1', kClientEmail, 'active'));
      expect((a.emailVerified, a.reviewAccount), (true, false));
      expect(a.createdAt, DateTime.utc(2026, 11, 12, 9));
    });

    test('without an id, an address or a date: no half account', () {
      for (final key in ['id', 'email', 'createdAt']) {
        expect(
          () =>
              AdminClientLookup.fromJson({...clientLookupJson()}..remove(key)),
          throwsA(anything),
          reason: key,
        );
      }
    });

    test('each code’s failure', () {
      expect(
        [
          for (final code in [
            'not_found',
            'invalid_input',
            'network',
            'method_not_allowed',
            'internal_error',
            null,
          ])
            AdminClientLookupFailure.ofCode(code),
        ],
        [
          AdminClientLookupFailure.notFound,
          AdminClientLookupFailure.invalidInput,
          AdminClientLookupFailure.noConnection,
          AdminClientLookupFailure.olderServer,
          AdminClientLookupFailure.other,
          AdminClientLookupFailure.other,
        ],
      );
    });
  });

  group('the words', () {
    test('the other accounts of a number: none says nothing; one; several. '
        'The count is glued to the word after it', () {
      expect(ClientLabels.phoneAlsoOn(0), isNull);
      expect(ClientLabels.phoneAlsoOn(-1), isNull);
      expect(
        ClientLabels.phoneAlsoOn(1),
        'Ce numéro figure aussi sur 1\u00a0autre compte client.',
      );
      expect(
        ClientLabels.phoneAlsoOn(2),
        'Ce numéro figure aussi sur 2\u00a0autres comptes clients.',
      );
      expect(
        ClientLabels.phoneAlsoOn(3),
        'Ce numéro figure aussi sur 3\u00a0autres comptes clients.',
      );
      expect(ClientLabels.seePhoneAccounts, 'Voir ces comptes');
      expect(
        ClientLabels.seePhoneAccountsHeard,
        'Voir ces comptes qui ont le même numéro',
      );
    });

    test('a row of the list, under a number others carry: none says nothing; '
        'one; several. The count is glued to the word after it', () {
      expect(ClientLabels.alsoOnMark(0), isNull);
      expect(ClientLabels.alsoOnMark(-1), isNull);
      expect(ClientLabels.alsoOnMark(1), 'Aussi sur 1\u00a0autre compte');
      expect(ClientLabels.alsoOnMark(2), 'Aussi sur 2\u00a0autres comptes');
      expect(ClientLabels.alsoOnMark(120), 'Aussi sur 120\u00a0autres comptes');
    });

    test('the list’s fourth tab, its empty state, and a server that does not '
        'narrow the list: word for word (decisions 456, 458, 459)', () {
      expect(
        [
          ClientLabels.tabAll,
          ClientLabels.tabActive,
          ClientLabels.tabBanned,
          ClientLabels.tabSharedPhone,
        ],
        ['Tous', 'Actifs', 'Bannis', 'Numéro partagé'],
      );
      expect(ClientLabels.emptySharedPhone, 'Aucun numéro partagé');
      expect(
        ClientLabels.emptySharedPhoneText,
        'Aucun numéro ne figure sur plusieurs comptes clients.',
      );
      expect(
        ClientLabels.sharedPhoneOlderServer,
        'Le serveur ne gère pas encore cette liste.',
      );
    });

    test('what is heard of « Voir ces comptes » begins with the words on '
        'screen: someone who speaks to their computer says what they see', () {
      expect(
        ClientLabels.seePhoneAccountsHeard,
        startsWith('${ClientLabels.seePhoneAccounts} '),
      );
    });

    test('a client without a name', () {
      expect(ClientLabels.nameOr('  '), 'Client sans nom');
      expect(ClientLabels.nameOr(null), 'Client sans nom');
      expect(ClientLabels.nameOr('Awa'), 'Awa');
    });

    test('a booking’s hour is its salon’s; without a zone, Abidjan’s', () {
      final at = DateTime.utc(2026, 11, 12, 23, 30);
      expect(ClientLabels.bookingWhen(at), '12 nov. 2026 à 23:30');
      expect(
        ClientLabels.bookingWhen(at, tz: 'Africa/Lagos'),
        '13 nov. 2026 à 00:30',
      );
      expect(ClientLabels.day(at), '12 nov. 2026');
    });
  });
}
