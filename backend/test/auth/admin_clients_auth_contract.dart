import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:test/test.dart';

import '../admin/text_like_audit_log.dart';

/// What the admin's Clients page needs of [AuthRepository], run against BOTH
/// stores: in memory (`admin_clients_auth_test.dart`) and Postgres
/// (`db/postgres_admin_clients_auth_test.dart`). Not a test file itself.
/// docs/design/admin-clients-page-erase.md §8.2.
///
/// [audit] is the log [repo] writes to; it must refuse a reason holding [nul].
/// [storeAddress] writes an address as it is given, capitals included, which
/// no sign-in does today. [forceStatus] sets a status the way an operator's
/// SQL does: no session ended, no line.
void adminClientsAuthContract({
  required AuthRepository Function() repo,
  required AuditLogRepository Function() audit,
  required Future<void> Function(String id, String email) storeAddress,
  required Future<void> Function(String id, String status) forceStatus,
}) {
  final run = DateTime.now().microsecondsSinceEpoch;
  var n = 0;
  String address() => 'client${n++}-$run@example.test';
  String number() => '+225${(run + n++) % 10000000000}'.padRight(14, '0');

  Future<OtpVerifyResult> byEmail(String email) async {
    final code = (await repo().requestEmailOtp(email)).devCode!;
    final r = await repo().verifyEmailOtp(email, code);
    expect(r.ok, isTrue, reason: 'the premise: ${r.error}');
    return r;
  }

  AuditEntry line(String action, String id, {String? reason, int? ended}) => (
    actorAdminId: 'admin_1',
    action: action,
    targetType: 'user',
    targetId: id,
    reason: reason,
    metadata: {'sessionsEnded': ?ended},
  );

  Future<List<Map<String, dynamic>>> linesOf(String id) async => [
    for (final l in (await audit().list(pageSize: 1000)).items)
      if (l['targetId'] == id) l,
  ];

  group('userByEmail', () {
    test(
      'finds the account, whatever the case and the spaces around',
      () async {
        final email = address();
        final id = (await byEmail(email)).user!.id;
        expect((await repo().userByEmail(' ${email.toUpperCase()} '))?.id, id);
      },
    );

    test(
      'finds an address stored with capitals, and an unproven one',
      () async {
        final id = (await byEmail(address())).user!.id;
        final email = address();
        await storeAddress(id, 'C${email.substring(1)}');
        expect((await repo().userByEmail(email))?.id, id);
      },
    );

    test(
      'a part of an address, a blank and an account with none: null',
      () async {
        final email = address();
        await byEmail(email);
        final phone = number();
        await repo().verifyOtp(
          phone,
          (await repo().requestOtp(phone)).devCode!,
        );
        expect(
          await repo().userByEmail(email.substring(0, email.length - 1)),
          isNull,
        );
        expect(await repo().userByEmail('%'), isNull);
        expect(await repo().userByEmail('  '), isNull);
        expect(await repo().userByEmail('null'), isNull);
      },
    );
  });

  test('usersByIds: each account once, unknown ids left out, nothing for an '
      'empty list', () async {
    final a = (await byEmail(address())).user!.id;
    final b = (await byEmail(address())).user!.id;
    await byEmail(address());
    expect(await repo().usersByIds([]), isEmpty);
    final found = await repo().usersByIds([a, 'user_unknown', b, a]);
    expect([for (final u in found) u.id], unorderedEquals([a, b]));
  });

  group('googleLinked and appleLinked', () {
    Future<void> expectLinks(
      String id, {
      bool google = false,
      bool apple = false,
    }) async {
      final u = (await repo().userById(id))!;
      expect(
        (google: u.googleLinked, apple: u.appleLinked),
        (google: google, apple: apple),
      );
    }

    for (final provider in ['google', 'apple']) {
      final google = provider == 'google';
      test('a new account made by $provider', () async {
        final r = await repo().loginWithSocial(
          provider: provider,
          sub: 'sub-${n++}-$run',
          email: address(),
          emailVerified: true,
        );
        expect(r.user!.googleLinked, google);
        expect(r.user!.appleLinked, !google);
        await expectLinks(r.user!.id, google: google, apple: !google);
      });

      test(
        'an existing account that receives $provider, then the other',
        () async {
          final email = address();
          final id = (await byEmail(email)).user!.id;
          await expectLinks(id);
          Future<void> link(String p) async {
            final r = await repo().loginWithSocial(
              provider: p,
              sub: 'sub-${n++}-$run',
              email: email,
              emailVerified: true,
            );
            expect(r.user!.id, id, reason: 'the premise: linked, not created');
          }

          await link(provider);
          await expectLinks(id, google: google, apple: !google);
          await link(google ? 'apple' : 'google');
          await expectLinks(id, google: true, apple: true);
        },
      );
    }

    test('are not in toJson, which the client\'s own app reads', () async {
      final u = (await byEmail(address())).user!;
      expect(u.toJson().keys, [
        'id',
        'phoneNumber',
        'phoneVerified',
        'name',
        'email',
        'emailVerified',
        'authProvider',
        'avatarUrl',
        'status',
        'createdAt',
      ]);
    });
  });

  group('setStatus with a line', () {
    Future<StatusChange?> set(String id, String status, {String? reason}) =>
        repo().setStatus(
          id,
          status,
          audit: (ended) => line(
            status == 'banned' ? 'user.ban' : 'user.unban',
            id,
            reason: reason,
            ended: ended,
          ),
        );

    test(
      'a ban, then its lifting: one line each, with the sessions ended',
      () async {
        final email = address();
        final id = (await byEmail(email)).user!.id;
        await byEmail(email);
        expect((await set(id, 'banned', reason: 'Abus'))!.sessionsEnded, 2);
        final ban = (await linesOf(id)).single;
        expect(ban['action'], 'user.ban');
        expect(ban['actorAdminId'], 'admin_1');
        expect(ban['reason'], 'Abus');
        expect(ban['metadata'], {'sessionsEnded': 2});

        expect((await set(id, 'active'))!.user.status, 'active');
        final lines = await linesOf(id);
        expect([
          for (final l in lines) l['action'],
        ], unorderedEquals(['user.ban', 'user.unban']));
      },
    );

    test('a repeated ban ends a session made since, and keeps the one line '
        'and its reason', () async {
      final email = address();
      final id = (await byEmail(email)).user!.id;
      await set(id, 'banned', reason: 'Premier');
      await forceStatus(id, 'active');
      await byEmail(email);
      await forceStatus(id, 'banned');
      final again = (await set(id, 'banned', reason: 'Second'))!;
      expect(again.sessionsEnded, 1);
      expect(again.user.status, 'banned');
      expect((await linesOf(id)).single['reason'], 'Premier');
    });

    test('two bans at once: one line, one reason', () async {
      final id = (await byEmail(address())).user!.id;
      final both = await Future.wait([
        for (final reason in ['Premier', 'Second'])
          set(id, 'banned', reason: reason),
      ]);
      expect([for (final r in both) r!.user.status], ['banned', 'banned']);
      expect(await linesOf(id), hasLength(1));
    });

    test(
      '« active » on an active account: no line, its session kept',
      () async {
        final r = await byEmail(address());
        expect((await set(r.user!.id, 'active'))!.sessionsEnded, 0);
        expect(await linesOf(r.user!.id), isEmpty);
        expect((await repo().refresh(r.tokens!.refreshToken)).ok, isTrue);
      },
    );

    test('an unknown id: null, no line', () async {
      final id = 'user_unknown_${n++}_$run';
      expect(await set(id, 'banned'), isNull);
      expect(await linesOf(id), isEmpty);
    });

    test('the line cannot be written: it throws, and the status and the '
        'session are as they were', () async {
      final r = await byEmail(address());
      final id = r.user!.id;
      await expectLater(
        set(id, 'banned', reason: 'a${nul}b'),
        throwsA(isA<Exception>()),
      );
      expect((await repo().userById(id))!.status, 'active');
      expect(await linesOf(id), isEmpty);
      expect((await repo().refresh(r.tokens!.refreshToken)).ok, isTrue);
    });
  });

  group('deleteUser', () {
    test('with a line: the account and its session gone, one line', () async {
      final r = await byEmail(address());
      final id = r.user!.id;
      final erase = line('user.erase', id, reason: 'support_request');
      expect(await repo().deleteUser(id, audit: erase), isTrue);
      expect(await repo().userById(id), isNull);
      expect(await repo().userByEmail(r.user!.email!), isNull);
      expect((await repo().refresh(r.tokens!.refreshToken)).ok, isFalse);
      final written = (await linesOf(id)).single;
      expect(written['action'], 'user.erase');
      expect(written['reason'], 'support_request');

      expect(
        await repo().deleteUser(id, audit: erase),
        isFalse,
        reason: 'no account left',
      );
      expect(await linesOf(id), hasLength(1));
    });

    test('without one, as DELETE /me: no line', () async {
      final id = (await byEmail(address())).user!.id;
      expect(await repo().deleteUser(id), isTrue);
      expect(await repo().userById(id), isNull);
      expect(await linesOf(id), isEmpty);
    });

    /// An account with an address, a number and a pending code on each.
    Future<({String id, String email, String phone, String mail, String sms})>
    withCodes() async {
      final email = address();
      final phone = number();
      final id = (await byEmail(email)).user!.id;
      await repo().updateUser(id, phone: phone);
      return (
        id: id,
        email: email,
        phone: phone,
        mail: (await repo().requestEmailOtp(email)).devCode!,
        sms: (await repo().requestOtp(phone)).devCode!,
      );
    }

    test(
      'both kinds of pending codes go, the address stored with capitals',
      () async {
        final a = await withCodes();
        await storeAddress(a.id, 'C${a.email.substring(1)}');
        expect(await repo().deleteUser(a.id), isTrue);
        expect(
          (await repo().verifyEmailOtp(a.email, a.mail)).error,
          'otp_none',
        );
        expect((await repo().verifyOtp(a.phone, a.sms)).error, 'otp_none');
      },
    );

    test('the line cannot be written: it throws, and the account and its '
        'codes are there', () async {
      final a = await withCodes();
      await expectLater(
        repo().deleteUser(
          a.id,
          audit: line('user.erase', a.id, reason: 'a${nul}b'),
        ),
        throwsA(isA<Exception>()),
      );
      expect(await linesOf(a.id), isEmpty);
      expect(await repo().userById(a.id), isNotNull);
      expect((await repo().verifyEmailOtp(a.email, a.mail)).user?.id, a.id);
      // The phone code is there too: it is accepted. It opens a NEW account,
      // not this one, which only typed the number (decision 432, threat model
      // T92; docs/design/phone-number-one-account.md §3.2).
      final bySms = await repo().verifyOtp(a.phone, a.sms);
      expect(bySms.ok, isTrue, reason: 'the code was kept: ${bySms.error}');
      expect(bySms.user?.id, isNot(a.id));
    });
  });
}
