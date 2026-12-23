import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/providers/admin/admin_auth_provider.dart';
import 'package:myweli/providers/admin/admin_client_outcome.dart';
import 'package:myweli/providers/admin/admin_user_detail_provider.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/interfaces/session_store.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/dart_source.dart';

/// A client's page, its store
/// (docs/design/admin-clients-page-erase.md §2.4–§2.10, §5.2, §8.5 item 5):
/// each action is one awaited call with a typed end, an answer belongs to the
/// client it was asked for, and the admin's password is held nowhere.
http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

Future<http.Response> _drop() async =>
    throw http.ClientException('dropped (scripted)');

/// What the tests type; nowhere to be found in the store afterwards.
const _typed = 'typed by a test';

void main() {
  final a = ClientId('user_a');
  final b = ClientId('user_b');

  late InMemorySessionStore store;
  late List<http.Request> asked;
  late Future<http.Response> Function(http.Request) server;
  late AdminAuthProvider auth;
  late AdminUserDetailProvider p;
  late bool here;

  http.Response page(
    String id, {
    String status = 'active',
    Object? bookings = kUsualBookings,
    List<Map<String, dynamic>> disputes = const [],
    bool old = false,
  }) => _json(
    clientDetailJson(
      row: clientRow(id: id, name: 'Client $id', status: status, old: old),
      bookings: bookings,
      openDisputes: disputes,
      old: old,
    ),
  );

  /// Every route, doing what it is asked.
  Future<http.Response> answering(http.Request r) async {
    final parts = r.url.pathSegments;
    return switch (parts.last) {
      'ban' => _json(clientStatusJson(id: parts[2])),
      'unban' => _json(clientStatusJson(id: parts[2], status: 'active')),
      'erase' || 'logout' => http.Response('', 204),
      _ => page(parts.last),
    };
  }

  bool writes(http.Request r) => r.method != 'GET';
  int reads() => asked.where((r) => !writes(r)).length;
  int sent() => asked.where(writes).length;

  Future<ClientStatusOutcome> ban([ClientId? id]) =>
      p.ban(id ?? a, reason: 'spam', isHere: () => here);
  Future<ClientEraseOutcome> erase([ClientId? id]) => p.erase(
    id ?? a,
    confirmEmail: kClientEmail,
    reason: EraseReason.testAccount,
    password: _typed,
    isHere: () => here,
  );

  setUp(() async {
    store = InMemorySessionStore();
    await store.save(jsonEncode({'token': 't', 'refreshToken': 'r'}));
    asked = [];
    here = true;
    server = answering;
    final service = AdminService(
      client: MockClient((r) {
        asked.add(r);
        return server(r);
      }),
      baseUrl: 'http://x',
      store: store,
    );
    auth = AdminAuthProvider(service: service);
    await auth.restore();
    p = AdminUserDetailProvider(service: service, auth: auth);
    addTearDown(() {
      p.dispose();
      auth.dispose();
    });
    await p.load(a);
    expect(p.detail!.client.id, a, reason: 'the scenario');
    asked.clear();
  });

  group('reading', () {
    test('another client’s page empties the store at once', () async {
      final gate = Completer<http.Response>();
      server = (_) => gate.future;
      final loaded = p.load(b);
      expect((p.id, p.detail, p.isLoading), (b, null, true));
      gate.complete(page('user_b'));
      await loaded;
      expect((p.detail!.client.id, p.isLoading), (b, false));
    });

    test('the same one’s stays while it is read again; a failure leaves it, '
        'and says so apart', () async {
      final gate = Completer<http.Response>();
      server = (_) => gate.future;
      final again = p.refresh();
      expect((p.isLoading, p.isRefreshing), (false, true));
      expect(p.detail, isNotNull);
      gate.complete(refusal(500, 'internal_error'));
      expect(await again, isFalse);
      expect(p.detail, isNotNull);
      expect((p.error, p.refreshError), (null, kGenericErrorMessage));

      server = answering;
      expect(await p.refresh(), isTrue);
      expect(p.refreshError, isNull);
    });

    test('a first read that fails, and a client that does not exist', () async {
      server = (_) => _drop();
      await p.load(b);
      expect((p.error, p.errorCode), (kNoConnectionMessage, 'network'));
      server = (_) async => refusal(404, 'not_found');
      await p.load(b);
      expect(p.errorCode, 'not_found');
      expect(p.error, AdminService.clientSentenceFor('not_found'));
    });

    test('A’s late answer never lands on B', () async {
      final late = Completer<http.Response>();
      server = (r) =>
          r.url.path.endsWith('user_a') ? late.future : answering(r);
      unawaited(p.refresh());
      await pumpEventQueue();
      await p.load(b);
      late.complete(page('user_a'));
      await pumpEventQueue();
      expect((p.id, p.detail!.client.id), (b, b));
    });

    test('of two reads of one client, the latest asked is shown', () async {
      final first = Completer<http.Response>();
      server = (_) => first.future;
      unawaited(p.refresh());
      await pumpEventQueue();
      server = (_) async => page('user_a', status: 'banned');
      await p.refresh();
      first.complete(page('user_a'));
      await pumpEventQueue();
      expect(p.detail!.client.isBanned, isTrue);
    });
  });

  group('« Effacer le compte » is disabled', () {
    Future<EraseBlock?> after(http.Response answer) async {
      server = (_) async => answer;
      await p.load(a);
      return p.eraseBlock;
    }

    Map<String, dynamic> row({String? email, bool review = false}) =>
        clientRow(id: 'user_a', email: email, reviewAccount: review);

    test('by the first reason that applies, in order', () async {
      expect(p.eraseBlock, isNull);
      expect(
        await after(
          _json(
            {...clientDetailJson(row: row(review: true))}..remove('bookings'),
          ),
        ),
        EraseBlock.reviewAccount,
      );
      expect(
        await after(
          _json({...clientDetailJson(row: row())}..remove('bookings')),
        ),
        EraseBlock.olderServer,
        reason: 'before « no address »',
      );
      expect(
        await after(_json(clientDetailJson(row: row()))),
        EraseBlock.noAddress,
      );
      expect(
        await after(_json(clientDetailJson(row: row(email: '  ')))),
        EraseBlock.noAddress,
      );
    });

    test('not by bookings to come nor by an open dispute: the server '
        'decides', () async {
      expect(
        await after(page('user_a', disputes: [openDisputeJson()])),
        isNull,
      );
      expect(p.detail!.bookings!.upcoming.total, 1);
    });

    test('while nothing is held, and while an action is out', () async {
      final gate = Completer<http.Response>();
      server = (r) => writes(r) ? gate.future : answering(r);
      final banned = ban();
      expect(
        (p.eraseBlock, p.acting),
        (EraseBlock.acting, AdminClientAction.ban),
      );
      gate.complete(_json(clientStatusJson(id: 'user_a')));
      await banned;
      expect(p.eraseBlock, isNull);
      p.clear();
      expect(p.eraseBlock, EraseBlock.notLoaded);
    });

    test('and nothing is sent to a server that checks nothing, even from a '
        'dialog already open', () async {
      await after(page('user_a', old: true));
      asked.clear();
      final outcome = await erase();
      expect(sent(), 0);
      expect(
        outcome,
        isA<EraseRefused>()
            .having((o) => o.field, 'field', EraseField.dialog)
            .having(
              (o) => o.message,
              'message',
              'Le serveur ne gère pas encore l’effacement depuis cette page.',
            ),
      );
    });
  });

  group('« Bannir » and « Réactiver »', () {
    test('done: the answer enters the page, whose bookings stay; nothing is '
        'read again', () async {
      final bookings = p.detail!.bookings;
      final outcome = await ban();
      expect(outcome, isA<StatusChanged>());
      expect(outcome.closesDialog, isTrue);
      expect(outcome.whenLeft, AdminActionResult.done);
      expect(p.detail!.client.isBanned, isTrue);
      expect(p.detail!.lastSuspension, isNotNull);
      expect(p.detail!.bookings, bookings);
      expect((sent(), reads()), (1, 0));
      expect(p.acting, isNull);

      expect(await p.unban(a, isHere: () => here), isA<StatusChanged>());
      expect(p.detail!.client.isBanned, isFalse);
    });

    test('an older server’s answer has no suspension: the page is read '
        'again', () async {
      server = (r) async => writes(r)
          ? _json(clientStatusJson(id: 'user_a', old: true))
          : page('user_a', status: 'banned', old: true);
      expect(await ban(), isA<StatusChanged>());
      await pumpEventQueue();
      expect((sent(), reads()), (1, 1));
    });

    test('a read that left before the ban does not write the old status '
        'back', () async {
      final before = Completer<http.Response>();
      server = (r) => writes(r) ? answering(r) : before.future;
      unawaited(p.refresh());
      await pumpEventQueue();
      server = (r) async =>
          writes(r) ? await answering(r) : page('user_a', status: 'banned');
      await ban();
      before.complete(page('user_a'));
      await pumpEventQueue();
      expect(p.detail!.client.isBanned, isTrue);
      expect(p.isRefreshing, isFalse);
    });

    test('refused: the reason, and the page as it was', () async {
      server = (_) async => refusal(400, 'note_too_long');
      final outcome = await ban();
      expect(
        outcome,
        isA<StatusRefused>()
            .having((o) => o.code, 'code', 'note_too_long')
            .having(
              (o) => o.message,
              'message',
              'Le motif dépasse 500 caractères.',
            ),
      );
      expect(outcome.closesDialog, isFalse);
      expect(outcome.whenLeft, AdminActionResult.refused);
      expect(p.detail!.client.isBanned, isFalse);
      expect(reads(), 0);
    });

    test('the client is gone: the page lets go of it', () async {
      server = (_) async => refusal(404, 'not_found');
      final outcome = await ban();
      expect(outcome, isA<StatusClientGone>());
      expect(outcome.closesDialog, isTrue);
      expect((p.detail, p.errorCode), (null, 'not_found'));
    });

    for (final (what, answer, expected)
        in <(String, Future<http.Response> Function(), Type)>[
          (
            'the page shows the new status',
            () async => page('user_a', status: 'banned'),
            StatusFoundChanged,
          ),
          (
            'the page shows the old one',
            () async => page('user_a'),
            StatusNotSeen,
          ),
          ('the page is not read', _drop, StatusUnanswered),
          (
            'the client is gone',
            () async => refusal(404, 'not_found'),
            StatusClientGone,
          ),
        ]) {
      test('no answer, then $what: one read, no second write', () async {
        final read = Completer<void>();
        server = (r) async {
          if (writes(r)) return _drop();
          await read.future;
          return answer();
        };
        final outcome = ban();
        await pumpEventQueue();
        expect((p.checking, p.acting), (true, AdminClientAction.ban));
        read.complete();
        expect((await outcome).runtimeType, expected);
        expect((sent(), reads()), (1, 1));
        expect((p.checking, p.acting), (false, null));
      });
    }

    test('no answer, and the page was left: no read', () async {
      server = (r) => writes(r) ? _drop() : answering(r);
      here = false;
      final outcome = await ban();
      expect(outcome, isA<StatusUnanswered>());
      expect(outcome.closesDialog, isFalse);
      expect(outcome.whenLeft, AdminActionResult.unanswered);
      expect((sent(), reads()), (1, 0));
    });

    test('a second press sends nothing', () async {
      final gate = Completer<http.Response>();
      server = (_) => gate.future;
      final first = ban();
      expect(await ban(), isA<StatusUnanswered>());
      await pumpEventQueue();
      expect(sent(), 1);
      gate.complete(_json(clientStatusJson(id: 'user_a')));
      expect(await first, isA<StatusChanged>());
    });
  });

  group('« Effacer le compte »', () {
    test('done: the page lets go of the person', () async {
      final outcome = await erase();
      expect(outcome, isA<EraseDone>());
      expect(outcome.closesDialog, isTrue);
      expect(outcome.whenLeft, AdminActionResult.done);
      expect((p.detail, p.errorCode), (null, 'not_found'));
      expect((sent(), reads()), (1, 0));
      expect(p.isErasing(a), isFalse);
      expect(await erase(), isA<EraseFoundGone>());
      expect(sent(), 1, reason: 'nobody to erase: nothing is sent');
    });

    test('a read that left before cannot bring the person back', () async {
      final before = Completer<http.Response>();
      server = (r) => writes(r) ? answering(r) : before.future;
      unawaited(p.refresh());
      await pumpEventQueue();
      await erase();
      before.complete(page('user_a'));
      await pumpEventQueue();
      expect(p.detail, isNull);
    });

    test('already gone', () async {
      server = (_) async => refusal(404, 'not_found');
      expect(await erase(), isA<EraseFoundGone>());
      expect(p.detail, isNull);
    });

    for (final (code, field) in [
      ('confirmation_mismatch', EraseField.email),
      ('wrong_password', EraseField.password),
      ('locked_out', EraseField.dialog),
      ('throttle_unavailable', EraseField.dialog),
      ('demo_account_locked', EraseField.dialog),
      ('email_unverified', EraseField.dialog),
      ('invalid_input', EraseField.dialog),
    ]) {
      test('refused, $code: said at ${field.name}, the page kept', () async {
        server = (_) async => clientRefusal(code);
        final outcome = await erase();
        expect(
          outcome,
          isA<EraseRefused>()
              .having((o) => o.field, 'field', field)
              .having((o) => o.code, 'code', code)
              .having(
                (o) => o.message,
                'message',
                AdminService.clientSentenceFor(code),
              ),
        );
        expect(outcome.closesDialog, isFalse);
        expect(outcome.whenLeft, AdminActionResult.refused);
        expect(p.detail, isNotNull);
        expect(reads(), 0);
      });
    }

    test('stopped by bookings, by disputes: each with its lines', () async {
      server = (_) async => refusal(409, 'future_bookings', {
        'bookings': [bookingJson(), bookingJson(id: 'bad', at: 'x')],
        'total': 21,
      });
      expect(
        await erase(),
        isA<EraseBlockedByBookings>()
            .having((o) => o.items.single.id, 'the readable one', 'a1')
            .having((o) => o.total, 'total', 21),
      );
      server = (_) async => refusal(409, 'open_dispute', {
        'disputes': [openDisputeJson()],
      });
      expect(
        await erase(),
        isA<EraseBlockedByDisputes>().having(
          (o) => o.items.single.id,
          'id',
          'd1',
        ),
      );
    });

    for (final (what, answer, expected)
        in <(String, Future<http.Response> Function(), Type)>[
          (
            'the page finds nobody',
            () async => refusal(404, 'not_found'),
            EraseFoundGone,
          ),
          ('the client is there', () async => page('user_a'), EraseNotSeen),
          ('the page is not read', _drop, EraseUnanswered),
        ]) {
      test('no answer, then $what: one read, no second erase', () async {
        server = (r) => writes(r) ? _drop() : answer();
        final outcome = await erase();
        expect(outcome.runtimeType, expected);
        expect((sent(), reads()), (1, 1));
        expect(outcome.closesDialog, expected == EraseFoundGone);
      });
    }

    test('no answer, and the page was left: no read', () async {
      server = (r) => writes(r) ? _drop() : answering(r);
      here = false;
      final outcome = await erase();
      expect(outcome, isA<EraseUnanswered>());
      expect(outcome.whenLeft, AdminActionResult.unanswered);
      expect((sent(), reads()), (1, 0));
    });

    test('while it is out: its client’s bar is busy, also when the page is '
        'opened again, and a second one sends nothing', () async {
      final gate = Completer<http.Response>();
      server = (r) => writes(r) ? gate.future : answering(r);
      final erased = erase();
      expect(
        (p.eraseBlock, p.acting),
        (EraseBlock.erasing, AdminClientAction.erase),
      );
      expect(await erase(), isA<EraseUnanswered>());
      await pumpEventQueue();
      expect(sent(), 1);

      await p.load(b);
      expect((p.acting, p.eraseBlock), (null, null));
      expect(p.isErasing(a), isTrue);
      await p.load(a);
      expect(
        (p.acting, p.eraseBlock),
        (AdminClientAction.erase, EraseBlock.erasing),
      );
      expect(await ban(), isA<StatusUnanswered>());
      expect(sent(), 1);

      gate.complete(clientRefusal('confirmation_mismatch'));
      await erased;
      expect((p.acting, p.eraseBlock), (null, null));
    });
  });

  group('an action’s end never touches another client’s page', () {
    for (final (what, act, answer)
        in <(String, Future<Object> Function(), http.Response)>[
          ('a ban, done', ban, _json(clientStatusJson(id: 'user_a'))),
          ('a ban, « gone »', ban, refusal(404, 'not_found')),
          ('an erase, done', erase, http.Response('', 204)),
          ('an erase, « gone »', erase, refusal(404, 'not_found')),
        ]) {
      test(what, () async {
        final gate = Completer<http.Response>();
        server = (r) => writes(r) && r.url.path.contains('user_a')
            ? gate.future
            : answering(r);
        final ended = act();
        await p.load(b);
        here = false;
        asked.clear();
        final held = p.detail;

        gate.complete(answer);
        await ended;
        await pumpEventQueue();
        expect((p.id, p.detail), (b, held));
        expect((p.error, p.acting, p.checking), (null, null, false));
        expect(asked, isEmpty);
      });
    }

    test('no answer for A while B is shown, the dialog’s page still '
        'there: B is not read again', () async {
      final gate = Completer<void>();
      server = (r) async {
        if (!writes(r)) return answering(r);
        await gate.future;
        return _drop();
      };
      final erased = erase();
      await p.load(b);
      asked.clear();
      gate.complete();
      expect(await erased, isA<EraseUnanswered>());
      expect(asked, isEmpty);
      expect(p.id, b);
    });

    test('a ban of a client that is not held busies nobody’s bar, and '
        'writes nothing on the page', () async {
      final gate = Completer<http.Response>();
      server = (_) => gate.future;
      final held = p.detail;
      final banned = ban(b);
      expect((p.acting, p.eraseBlock), (null, null));
      gate.complete(_json(clientStatusJson(id: 'user_b')));
      expect(await banned, isA<StatusChanged>());
      expect(p.detail, held);
    });

    test('left and opened again under a ban: the page is read again, and '
        'the ban of B in between stays B’s', () async {
      final gate = Completer<http.Response>();
      var status = 'active';
      server = (r) => writes(r)
          ? gate.future
          : Future.value(page(r.url.pathSegments.last, status: status));
      final banned = ban();
      await p.load(b);
      await p.load(a);
      expect(p.acting, isNull);
      asked.clear();
      status = 'banned';
      gate.complete(_json(clientStatusJson(id: 'user_a')));
      expect(await banned, isA<StatusChanged>());
      await pumpEventQueue();
      expect(reads(), 1);
      expect(p.detail!.client.isBanned, isTrue);
    });
  });

  group('the session ends under an action', () {
    test('a ban: nothing is written, nothing more is asked', () async {
      final gate = Completer<http.Response>();
      server = (r) => r.url.path.endsWith('/ban') ? gate.future : answering(r);
      final banned = ban();
      await pumpEventQueue();
      await auth.logout();
      asked.clear();
      gate.complete(_json(clientStatusJson(id: 'user_a')));
      final outcome = await banned;
      expect(outcome, isA<StatusSessionEnded>());
      expect((outcome.closesDialog, outcome.whenLeft), (true, null));
      await pumpEventQueue();
      expect((p.id, p.detail, p.acting), (null, null, null));
      expect(asked, isEmpty);
    });

    for (final (what, answer, result)
        in <(String, Future<http.Response> Function(), AdminActionResult)>[
          ('done', () async => http.Response('', 204), AdminActionResult.done),
          (
            'gone already',
            () async => refusal(404, 'not_found'),
            AdminActionResult.done,
          ),
          (
            'refused',
            () async => clientRefusal('confirmation_mismatch'),
            AdminActionResult.refused,
          ),
          ('no answer', _drop, AdminActionResult.unanswered),
        ]) {
      test('an erase, $what: kept for the next sign-in, said once', () async {
        final gate = Completer<void>();
        server = (r) async {
          if (!r.url.path.endsWith('/erase')) return answering(r);
          await gate.future;
          return answer();
        };
        final erased = erase();
        await pumpEventQueue();
        await auth.logout();
        expect(p.isErasing(a), isTrue, reason: 'still out');
        expect(p.takeLateErase(), isNull);
        asked.clear();

        gate.complete();
        final outcome = await erased;
        expect(outcome, isA<EraseSessionEnded>());
        expect((outcome.closesDialog, outcome.whenLeft), (true, null));
        expect(asked, isEmpty);
        expect((p.id, p.detail, p.isErasing(a)), (null, null, false));

        p.clear(); // the session ends a second time
        expect(p.takeLateErase(), (id: a, result: result));
        expect(p.takeLateErase(), isNull);
      });
    }

    for (final (what, act) in [
      ('a ban', () => ban()),
      ('a reactivation', () => p.unban(a, isHere: () => here)),
    ]) {
      test('$what with no answer, while the page is read again: nothing is '
          'said', () async {
        final read = Completer<void>();
        server = (r) async {
          if (r.url.path.endsWith('ban')) return _drop();
          if (!writes(r)) await read.future;
          return answering(r);
        };
        final moved = act();
        await pumpEventQueue();
        expect(p.checking, isTrue, reason: 'the scenario');
        await auth.logout();
        read.complete();
        expect(await moved, isA<StatusSessionEnded>());
        expect((p.id, p.detail, p.acting), (null, null, null));
      });
    }

    test('an erase with no answer, while the page is read again: kept for the '
        'next sign-in as unknown', () async {
      final read = Completer<void>();
      server = (r) async {
        if (r.url.path.endsWith('/erase')) return _drop();
        if (!writes(r)) await read.future;
        return answering(r);
      };
      final erased = erase();
      await pumpEventQueue();
      expect(p.checking, isTrue, reason: 'the scenario');
      await auth.logout();
      read.complete();
      expect(await erased, isA<EraseSessionEnded>());
      expect(p.takeLateErase(), (id: a, result: AdminActionResult.unanswered));
      expect((p.id, p.detail), (null, null));
    });

    test('another tab signed out under it, and the answer says nothing: '
        'kept too, and the console is told', () async {
      server = (r) async {
        await store.clear();
        return http.Response('<html>', 502);
      };
      here = false;
      expect(await erase(), isA<EraseSessionEnded>());
      await pumpEventQueue();
      expect(auth.isAuthenticated, isFalse);
      expect(p.takeLateErase()!.result, AdminActionResult.unanswered);
      expect(p.detail, isNull);
    });

    test('the same under a ban', () async {
      server = (r) async {
        await store.clear();
        return http.Response('<html>', 502);
      };
      here = false;
      expect(await ban(), isA<StatusSessionEnded>());
      await pumpEventQueue();
      expect(auth.isAuthenticated, isFalse);
    });

    test('an answered erase or ban is worded as it is while the session '
        'lasts: a 401 is not « expired »', () async {
      server = (r) async => r.url.path.endsWith('/refresh')
          ? _json({'accessToken': 't2', 'refreshToken': 'r2'})
          : refusal(401, 'unauthorized');
      expect(
        await erase(),
        isA<EraseRefused>()
            .having((o) => o.field, 'field', EraseField.dialog)
            .having((o) => o.message, 'message', kGenericErrorMessage),
      );
      expect(await ban(), isA<StatusRefused>());
      expect(p.takeLateErase(), isNull);
      expect(p.detail, isNotNull);
    });

    test('the server ends it at the renewal: the erase was refused', () async {
      server = (r) async => refusal(401, 'unauthorized');
      expect(await erase(), isA<EraseSessionEnded>());
      expect(p.takeLateErase()!.result, AdminActionResult.refused);
    });
  });

  test('disposed with an erase out: it tells nobody, asks nothing', () async {
    final service = AdminService(
      client: MockClient((r) => server(r)),
      baseUrl: 'http://x',
      store: store,
    );
    final gone = AdminUserDetailProvider(service: service, auth: auth);
    await gone.load(a);
    final gate = Completer<http.Response>();
    server = (_) => gate.future;
    final erased = gone.erase(
      a,
      confirmEmail: kClientEmail,
      reason: EraseReason.testAccount,
      password: _typed,
      isHere: () => false,
    );
    await pumpEventQueue();
    gone.dispose();
    gate.complete(http.Response('', 204));
    expect(await erased, isA<EraseSessionEnded>());
  });

  test('what each end does to its dialog, and says once the page is '
      'left', () {
    const done = AdminActionResult.done;
    const refused = AdminActionResult.refused;
    const unanswered = AdminActionResult.unanswered;
    final status = <ClientStatusOutcome, (bool, AdminActionResult?)>{
      const StatusChanged(): (true, done),
      const StatusFoundChanged(): (true, done),
      const StatusNotSeen(): (false, unanswered),
      const StatusUnanswered(): (false, unanswered),
      const StatusRefused('x', 'y'): (false, refused),
      const StatusClientGone(): (true, refused),
      const StatusSessionEnded(): (true, null),
    };
    final erase = <ClientEraseOutcome, (bool, AdminActionResult?)>{
      const EraseDone(): (true, done),
      const EraseFoundGone(): (true, done),
      const EraseRefused(EraseField.email, 'x', 'y'): (false, refused),
      const EraseBlockedByBookings([], 0): (false, refused),
      const EraseBlockedByDisputes([]): (false, refused),
      const EraseNotSeen(): (false, unanswered),
      const EraseUnanswered(): (false, unanswered),
      const EraseSessionEnded(): (true, null),
    };
    final dispute = <DisputeOpenOutcome, (bool, AdminActionResult?)>{
      const DisputeOpened('d'): (true, done),
      const DisputeAlreadyOpen('d'): (false, refused),
      const DisputeFoundOpen('d'): (true, done),
      const DisputeNotSeen(): (false, unanswered),
      const DisputeUnanswered(): (false, unanswered),
      const DisputeRefused('y'): (false, refused),
      const DisputeSessionEnded(): (true, null),
    };
    status.forEach(
      (o, end) => expect((o.closesDialog, o.whenLeft), end, reason: '$o'),
    );
    erase.forEach(
      (o, end) => expect((o.closesDialog, o.whenLeft), end, reason: '$o'),
    );
    dispute.forEach(
      (o, end) => expect((o.closesDialog, o.whenLeft), end, reason: '$o'),
    );
  });

  group('the password', () {
    test('is in the one request, and in no outcome', () async {
      server = (_) async => refusal(403, 'wrong_password');
      final outcome = await erase();
      expect(asked.single.body, contains(_typed));
      expect(asked.single.url.toString(), isNot(contains('typed')));
      expect((outcome as EraseRefused).message, isNot(contains(_typed)));
    });

    test('is a parameter and an argument in the store, and nothing '
        'else', () {
      List<String> named(String file) => [
        for (final line in stripDartComments(
          File(file).readAsStringSync(),
        ).split('\n'))
          if (line.toLowerCase().contains('password')) line.trim(),
      ];
      expect(named('lib/providers/admin/admin_user_detail_provider.dart'), [
        'required String password,',
        'password: password,',
        // The refusal's code, and the field it is said at.
        "'wrong_password' => EraseField.password,",
      ]);
      expect(named('lib/providers/admin/admin_client_outcome.dart'), [
        'enum EraseField { email, caseRef, password, dialog }',
      ]);
    });
  });
}
