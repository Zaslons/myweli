import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/salon_owner_contacts.dart';
import 'package:myweli_backend/src/auth/demo_seam.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:test/test.dart';

class _MockMembers extends Mock implements MembershipRepository {}

class _MockAccounts extends Mock implements ProviderAuthRepository {}

/// The one reader of « this salon's owner » behind the admin's Salons list,
/// the validation queue and the request's page
/// (docs/design/admin-salons-list-owner.md §3.1, §8 backend test 1).
///
/// Every address here is `example.com`, the relay's own domain, or the
/// stores' review identity: no real person's.
void main() {
  late InMemoryMembershipRepository members;
  late InMemoryProviderAuthRepository accounts;
  late SalonOwnerContacts reader;
  var n = 0;

  setUp(() {
    members = InMemoryMembershipRepository();
    accounts = InMemoryProviderAuthRepository(
      tokens: TokenService(secret: 'test-secret'),
      echoDevCode: true,
    );
    reader = SalonOwnerContacts(members, accounts);
  });

  /// A salon owner's account: an address and the phone typed at sign-up.
  Future<ProviderAccount> account({
    String? email,
    String phone = '+2250500000001',
  }) async {
    n++;
    final r = await accounts.register(
      businessName: 'Salon $n',
      businessType: 'salon',
      phoneNumber: phone,
      email: email ?? 'owner$n@example.com',
      authProvider: 'google',
      googleSub: 'sub-owner-$n',
    );
    expect(r.ok, isTrue, reason: '${r.error}');
    return r.provider!;
  }

  /// The active owner row of [salon] for [acc], holding [rowEmail].
  Future<Member> owner(String salon, ProviderAccount acc, String rowEmail) =>
      members.ensureOwner(
        providerId: salon,
        accountId: acc.id,
        email: rowEmail,
      );

  Future<SalonOwnerContact?> of(String salon) async =>
      (await reader.of([salon]))[salon];

  test('an owner with an address: the row\'s address, the account\'s '
      'phone', () async {
    final acc = await account(email: 'awa@example.com');
    await owner('s1', acc, 'awa@example.com');
    final o = (await of('s1'))!;
    expect(o.accountId, acc.id);
    expect(o.email, 'awa@example.com');
    expect(o.phone, '+2250500000001');
    expect(o.reviewAccount, isFalse);
    expect(o.toAdminJson(), {
      'accountId': acc.id,
      'email': 'awa@example.com',
      'phone': '+2250500000001',
      'reviewAccount': false,
    });
  });

  test('a phone in the row\'s e-mail column is never given as an address: '
      'null when the account holds none', () async {
    final acc = await account();
    // An account from before the sign-in overhaul: no address at all.
    (await accounts.accountById(acc.id))!.email = null;
    await owner('s1', acc, '+2250700000001');
    final o = (await of('s1'))!;
    expect(o.email, isNull);
    expect(o.phone, '+2250500000001');
  });

  test('the row\'s address comes before the account\'s', () async {
    final acc = await account(email: 'compte@example.com');
    await owner('s1', acc, 'ligne@example.com');
    expect((await of('s1'))!.email, 'ligne@example.com');
  });

  test('…and the account\'s address when it holds one', () async {
    final acc = await account(email: 'fatou@example.com');
    await owner('s1', acc, '+2250700000002');
    expect((await of('s1'))!.email, 'fatou@example.com');
  });

  test('an account phone of \'\' is no number: null', () async {
    // A team member's bare account holds `''`.
    final bare = await accounts.createMemberAccount(
      email: 'membre@example.com',
      authProvider: 'google',
      googleSub: 'sub-bare',
    );
    expect(bare.provider!.phoneNumber, '', reason: 'control: a bare account');
    await owner('s1', bare.provider!, 'membre@example.com');
    final o = (await of('s1'))!;
    expect(o.phone, isNull);
    expect(o.toAdminJson()['phone'], isNull);
  });

  test(
    'an owner with neither an address nor a phone is still an owner',
    () async {
      final bare = await accounts.createMemberAccount(
        email: 'sans@example.com',
        authProvider: 'google',
        googleSub: 'sub-neither',
      );
      (await accounts.accountById(bare.provider!.id))!.email = null;
      await owner('s1', bare.provider!, '+2250700000003');
      expect((await of('s1'))!.toAdminJson(), {
        'accountId': bare.provider!.id,
        'email': null,
        'phone': null,
        'reviewAccount': false,
      });
    },
  );

  test('no owner row: the salon is absent', () async {
    expect(await reader.of(['s_none']), isEmpty);
  });

  test('a revoked owner is no owner', () async {
    final acc = await account();
    final row = await owner('s1', acc, 'owner@example.com');
    await members.revoke(row.id);
    expect(await of('s1'), isNull);
  });

  test('an invitation alone is no owner', () async {
    await members.invite(
      providerId: 's1',
      email: 'invite@example.com',
      role: 'owner',
      expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
    );
    expect(await of('s1'), isNull);
  });

  test('a manager is no owner', () async {
    final acc = await account();
    final invited = await members.invite(
      providerId: 's1',
      email: 'gerant@example.com',
      role: 'manager',
      expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
    );
    final accepted = await members.activate(invited!.id, acc.id);
    expect(accepted?.status, 'active', reason: 'control: an active member');
    expect(await of('s1'), isNull);
  });

  test('one owner of two salons is given for both', () async {
    final acc = await account(email: 'deux@example.com');
    await owner('s1', acc, 'deux@example.com');
    await owner('s2', acc, 'deux@example.com');
    final all = await reader.of(['s1', 's2', 's3']);
    expect(all.keys, unorderedEquals(['s1', 's2']));
    expect(all['s1']!.accountId, acc.id);
    expect(all['s2']!.accountId, acc.id);
  });

  test('an Apple relay address is returned as stored, unmarked', () async {
    const relay = 'abc123xyz@privaterelay.appleid.com';
    final acc = await account(email: relay);
    await owner('s1', acc, relay);
    final o = (await of('s1'))!;
    expect(o.email, relay);
    expect(o.reviewAccount, isFalse);
    expect(o.toAdminJson().keys, [
      'accountId',
      'email',
      'phone',
      'reviewAccount',
    ], reason: '« Relais Apple » is not a key: the console reads the ending');
  });

  test('the stores\' review account is flagged, whatever its case', () async {
    final acc = await account(email: kDemoProviderEmail);
    await owner('s1', acc, kDemoProviderEmail);
    expect((await of('s1'))!.reviewAccount, isTrue);

    final shouted = await account(email: 'autre@example.com');
    await owner('s3', shouted, '  ${kDemoProviderEmail.toUpperCase()} ');
    expect(
      (await of('s3'))!.reviewAccount,
      isTrue,
      reason: 'trimmed and case-insensitive, as isDemoIdentity reads it',
    );

    final other = await account(email: 'revue@example.com');
    await owner('s2', other, 'revue@example.com');
    expect(
      (await of('s2'))!.reviewAccount,
      isFalse,
      reason: 'one exact address, never a family',
    );
  });

  test('the flag follows the account\'s address when the row holds a '
      'phone', () async {
    final acc = await account(email: kDemoProviderEmail);
    await owner('s1', acc, '+2250700000004');
    expect((await of('s1'))!.reviewAccount, isTrue);
  });

  test('an owner row whose account is gone: the row\'s address, no '
      'phone', () async {
    await members.ensureOwner(
      providerId: 's1',
      accountId: 'provider_gone',
      email: 'parti@example.com',
    );
    final o = (await of('s1'))!;
    expect(o.account, isNull);
    expect(o.toAdminJson(), {
      'accountId': 'provider_gone',
      'email': 'parti@example.com',
      'phone': null,
      'reviewAccount': false,
    });
  });

  group('round trips', () {
    late _MockMembers m;
    late _MockAccounts a;

    setUp(() {
      m = _MockMembers();
      a = _MockAccounts();
      when(() => m.activeOwnersOf(any())).thenAnswer(
        (i) => members.activeOwnersOf(
          i.positionalArguments.single as Iterable<String>,
        ),
      );
      when(() => a.accountsByIds(any())).thenAnswer(
        (i) => accounts.accountsByIds(
          i.positionalArguments.single as Iterable<String>,
        ),
      );
    });

    test('no ids: no query at all', () async {
      expect(await SalonOwnerContacts(m, a).of(const []), isEmpty);
      verifyNever(() => m.activeOwnersOf(any()));
      verifyNever(() => a.accountsByIds(any()));
    });

    test('no owner among the salons: the accounts are not read', () async {
      expect(await SalonOwnerContacts(m, a).of(['s1', 's2']), isEmpty);
      verify(() => m.activeOwnersOf(any())).called(1);
      verifyNever(() => a.accountsByIds(any()));
    });

    test('many salons: one read of the owners, one of the accounts', () async {
      for (var i = 0; i < 30; i++) {
        final acc = await account();
        await owner('s$i', acc, 'o$i@example.com');
      }
      final all = await SalonOwnerContacts(
        m,
        a,
      ).of([for (var i = 0; i < 30; i++) 's$i']);
      expect(all, hasLength(30));
      verify(() => m.activeOwnersOf(any())).called(1);
      verify(() => a.accountsByIds(any())).called(1);
    });
  });
}
