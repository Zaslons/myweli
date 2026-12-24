import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:test/test.dart';

/// « A typed number opens nothing » and « one proven number, one account »
/// (decisions 430 to 432 and 434, docs/design/phone-number-one-account.md
/// §3.1, §3.2 and §3.4; threat model T92), run against BOTH stores: in memory
/// (`phone_proven_test.dart`) and Postgres
/// (`db/postgres_phone_proven_test.dart`). Not a test file itself.
///
/// The phone sign-in these go through is switched off in production
/// (`AUTH_METHODS`); the rule is held here so that it is right the day it is
/// not.
void phoneProvenContract({required AuthRepository Function() repo}) {
  final run = DateTime.now().microsecondsSinceEpoch;
  var n = 0;
  String address() => 'phone${n++}-$run@example.test';

  /// A number shaped like an Ivorian one, that nothing else here holds.
  String number() =>
      '+22507${((run + n++) % 100000000).toString().padLeft(8, '0')}';

  /// An account made by an e-mail code: it holds no number.
  Future<String> byEmail() async {
    final email = address();
    final code = (await repo().requestEmailOtp(email)).devCode!;
    final r = await repo().verifyEmailOtp(email, code);
    expect(r.ok, isTrue, reason: 'the premise: ${r.error}');
    return r.user!.id;
  }

  /// What `PATCH /me` does with a number: it is typed, nothing proves it.
  Future<void> types(String id, String phone) async {
    final u = await repo().updateUser(id, phone: phone);
    expect(u?.phoneNumber, phone, reason: 'the premise: the number is stored');
  }

  /// A correct code for [phone]: what `POST /auth/otp/verify` does.
  Future<OtpVerifyResult> prove(String phone) async {
    final code = (await repo().requestOtp(phone)).devCode!;
    return repo().verifyOtp(phone, code);
  }

  /// A new account that holds [phone] as proven.
  Future<String> provenHolder(String phone) async {
    final r = await prove(phone);
    expect(r.ok, isTrue, reason: 'the premise: ${r.error}');
    expect(r.user!.phoneVerified, isTrue, reason: 'the premise');
    return r.user!.id;
  }

  Future<AuthUser> read(String id) async => (await repo().userById(id))!;

  Future<(String?, bool)> numberOf(String id) async {
    final u = await read(id);
    return (u.phoneNumber, u.phoneVerified);
  }

  /// The accounts that hold [phone] as proven, read through the admin list.
  Future<List<String>> provenOn(String phone) async => [
    for (final u in (await repo().listUsers(q: phone, pageSize: 100)).items)
      if (u.phoneNumber == phone && u.phoneVerified) u.id,
  ];

  group('a typed number opens nothing', () {
    test(
      'a correct code for a number one account typed signs in as a NEW '
      'account; the typer is neither signed into nor marked proven',
      () async {
        final a = await byEmail();
        final x = number();
        await types(a, x);

        final r = await prove(x);
        expect(r.ok, isTrue);
        expect(r.user!.id, isNot(a));
        expect((r.user!.phoneNumber, r.user!.phoneVerified), (x, true));
        expect(r.user!.authProvider, 'phone');
        expect(r.user!.email, isNull, reason: 'none of the typer\'s data');
        expect(await numberOf(a), (x, false));
        // And the next code opens that same new account.
        expect((await prove(x)).user!.id, r.user!.id);
        expect(await provenOn(x), [r.user!.id]);
      },
    );

    test(
      'two accounts typed it: neither is opened, neither is marked',
      () async {
        final a = await byEmail();
        final b = await byEmail();
        final x = number();
        await types(a, x);
        await types(b, x);

        final r = await prove(x);
        expect(r.ok, isTrue);
        expect([a, b], isNot(contains(r.user!.id)));
        expect(await numberOf(a), (x, false));
        expect(await numberOf(b), (x, false));
      },
    );

    test('two accounts may store the same typed number: nothing is '
        'refused, and each still holds it', () async {
      final a = await byEmail();
      final b = await byEmail();
      final x = number();
      expect((await repo().updateUser(a, phone: x))?.phoneNumber, x);
      expect((await repo().updateUser(b, phone: x))?.phoneNumber, x);
      expect(await numberOf(a), (x, false));
      expect(await numberOf(b), (x, false));
      expect(await provenOn(x), isEmpty);
    });
  });

  group('a proven number is on one account', () {
    test('the holder is opened, whoever typed the number since', () async {
      final x = number();
      final h = await provenHolder(x);
      final b = await byEmail();
      await types(b, x);

      final r = await prove(x);
      expect(r.ok, isTrue);
      expect(r.user!.id, h);
      expect(await numberOf(h), (x, true));
      expect(await numberOf(b), (x, false));
      expect(await provenOn(x), [h]);
    });

    test('whatever the order of typing and proving, one account holds it '
        'as proven, and it is the one the first code made', () async {
      final x = number();
      final a = await byEmail();
      await types(a, x);
      final first = (await prove(x)).user!.id;
      final b = await byEmail();
      await types(b, x);
      final second = (await prove(x)).user!.id;
      final c = await byEmail();
      await types(c, x);
      await types(a, x); // the same number, sent again
      final third = (await prove(x)).user!.id;

      expect([a, b, c], isNot(contains(first)));
      expect((second, third), (first, first));
      expect(await provenOn(x), [first]);
      for (final typer in [a, b, c]) {
        expect(await numberOf(typer), (x, false), reason: typer);
      }
    });

    test('a typer who changes its number, clears it or is deleted does not '
        'disturb the holder', () async {
      final x = number();
      final h = await provenHolder(x);
      for (final leaves in <Future<void> Function(String)>[
        (id) => repo().updateUser(id, phone: number()),
        (id) => repo().updateUser(id, phone: ''),
        (id) => repo().deleteUser(id),
      ]) {
        final b = await byEmail();
        await types(b, x);
        await leaves(b);
        expect((await prove(x)).user!.id, h);
        expect(await numberOf(h), (x, true));
        expect(await provenOn(x), [h]);
      }
    });

    test('a banned holder is refused, and no second account is made for its '
        'number', () async {
      final x = number();
      final h = await provenHolder(x);
      await repo().setStatus(h, 'banned');

      final r = await prove(x);
      expect((r.ok, r.error, r.user), (false, 'account_suspended', null));
      expect(await provenOn(x), [h]);
      expect((await repo().listUsers(q: x, pageSize: 100)).total, 1);
    });
  });

  group('a profile save and the proven state', () {
    test('a save without a number leaves the number and its state alone; the '
        'same number sent again keeps its state', () async {
      final x = number();
      final h = await provenHolder(x);
      await repo().updateUser(h, name: 'Awa');
      expect(await numberOf(h), (x, true));
      await repo().updateUser(h, phone: x);
      expect(await numberOf(h), (x, true));
      await repo().updateUser(h, name: 'Awa K.', phone: ' $x ');
      expect(await numberOf(h), (x, true));
      expect((await read(h)).name, 'Awa K.');
    });

    test('a changed number is not proven, a cleared one neither, and nothing '
        'a save does turns the state on', () async {
      final x = number();
      final y = number();
      final h = await provenHolder(x);
      await repo().updateUser(h, phone: y);
      expect(await numberOf(h), (y, false));
      await repo().updateUser(h, phone: y);
      expect(await numberOf(h), (y, false));
      // Back to the number it once proved: typed again, so not proven.
      await repo().updateUser(h, phone: x);
      expect(await numberOf(h), (x, false));
      await repo().updateUser(h, phone: '');
      expect(await numberOf(h), (null, false));
      await repo().updateUser(h, name: 'Awa');
      expect(await numberOf(h), (null, false));
    });

    test('a save of the name alone keeps the name of an account that has '
        'one, and an unknown account is null', () async {
      final a = await byEmail();
      await repo().updateUser(a, name: 'Awa');
      await repo().updateUser(a, phone: number());
      expect((await read(a)).name, 'Awa');
      await repo().updateUser(a, name: '');
      expect((await read(a)).name, 'Awa', reason: 'an empty name is no name');
      expect(await repo().updateUser('nobody', name: 'x', phone: ''), isNull);
    });
  });

  group('othersWithPhone', () {
    test('counts the OTHER accounts holding exactly the number, typed or '
        'proven, and never the account itself', () async {
      final x = number();
      final a = await byEmail();
      await types(a, x);
      expect(await repo().othersWithPhone(x, except: a), 0);

      final b = await byEmail();
      await types(b, x);
      expect(await repo().othersWithPhone(x, except: a), 1);
      expect(await repo().othersWithPhone(x, except: b), 1);

      final h = await provenHolder(x);
      expect(await repo().othersWithPhone(x, except: a), 2);
      expect(await repo().othersWithPhone(x, except: h), 2);
      expect(await repo().othersWithPhone(x, except: 'nobody'), 3);
    });

    test('a number nobody holds, a longer one and a left one: not '
        'counted', () async {
      final x = number();
      final a = await byEmail();
      final b = await byEmail();
      await types(a, x);
      await types(b, '${x}1');
      expect(await repo().othersWithPhone(x, except: a), 0);
      expect(await repo().othersWithPhone(number(), except: a), 0);
      await types(b, x);
      await repo().updateUser(b, phone: '');
      expect(await repo().othersWithPhone(x, except: a), 0);
    });
  });
}
