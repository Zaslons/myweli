import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli_backend/src/appointments/appointment_lifecycle_service.dart';
import 'package:myweli_backend/src/appointments/slot_service.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/demo_client_seam.dart';
import 'package:myweli_backend/src/demo/demo_client_service.dart';
import 'package:myweli_backend/src/email/email_provider.dart';
import 'package:myweli_backend/src/favorites_repository.dart';
import 'package:myweli_backend/src/messaging/salon_notifier.dart';
import 'package:myweli_backend/src/notifications/notification_prefs_repository.dart';
import 'package:myweli_backend/src/notifications/notifications_repository.dart';
import 'package:myweli_backend/src/privacy/user_erasure_service.dart';
import 'package:myweli_backend/src/push/device_token_repository.dart';
import 'package:myweli_backend/src/push/push_provider.dart';
import 'package:myweli_backend/src/push/push_service.dart';
import 'package:myweli_backend/src/reviews_repository.dart';
import 'package:myweli_backend/src/storage/storage_service.dart';
import 'package:test/test.dart';

import '../appointments/client_contact_contract.dart';

/// The code the tests configure.
const kTestDemoCode = '314159';

/// The salons, teams and clients of decision 297's tests, and the review
/// account's service over them.
class DemoWorld {
  DemoWorld(this.salons, {String? code = kTestDemoCode}) {
    erasure = UserErasureService(
      salons.users,
      devices,
      InMemoryNotificationsRepository(),
      InMemoryNotificationPrefsRepository(),
      InMemoryFavoritesRepository(),
      InMemoryReviewsRepository(),
      salons.appts,
      salons.clients,
      FakeStorageService(),
      client: MockClient((r) async {
        erased.add(r.url.path);
        return http.Response('', 204);
      }),
    );
    service = withCode(code);
  }

  final ContactWorld salons;
  final devices = InMemoryDeviceTokenRepository();

  /// What the salons' teams are told.
  final feed = InMemoryNotificationsRepository();

  /// The path of every object erased from storage.
  final erased = <String>[];
  late final UserErasureService erasure;
  late final DemoClientService service;

  AuthRepository get users => salons.users;

  DemoClientService withCode(
    String? code, {
    AppointmentLifecycleService? lifecycle,
    void Function(String) log = print,
  }) => DemoClientService(
    DemoClientSeam(code),
    salons.users,
    erasure,
    salons.appts,
    lifecycle ??
        AppointmentLifecycleService(
          salons.appts,
          SlotService(salons.providers, salons.appts),
          salons.providers,
        ),
    SalonNotifier(
      salons.memberships,
      PushService(LogPushProvider(), InMemoryDeviceTokenRepository()),
      feed,
      InMemoryNotificationPrefsRepository(),
      salons.providers,
      email: LogEmailProvider(),
    ),
    log: log,
  );

  Future<OtpVerifyResult> tryCode(String code) =>
      service.signIn(email: kDemoClientEmail, otp: code);

  Future<OtpVerifyResult> signIn() async {
    final r = await tryCode(kTestDemoCode);
    expect(r.error, isNull, reason: 'the fixed code signs in');
    return r;
  }

  Future<String?> statusOf(String id) async =>
      (await salons.appts.byId(id))?['status'] as String?;

  Future<List<String>> toldTo(String accountId) async => [
    for (final n in await feed.listForUser(accountId)) n['title'] as String,
  ];
}

/// The store-review account of the client app, on either store
/// (docs/design/client-review-account.md §5, T90).
void demoClientContract(
  Future<DemoWorld> Function() make, {
  required Future<void> Function(
    DemoWorld w,
    String userId,
    String email, {
    required bool proven,
  })
  plantEmail,
}) {
  late DemoWorld w;
  setUp(() async => w = await make());

  void expectProfile(AuthUser u) {
    expect(
      (u.id, u.name, u.phoneNumber, u.phoneVerified, u.avatarUrl),
      (kDemoClientId, kDemoClientName, kDemoClientPhone, false, null),
    );
    expect((u.email, u.emailVerified), (kDemoClientEmail, true));
  }

  group('signing in', () {
    test('the fixed code makes the account: its profile, a real session, '
        'nothing to register', () async {
      expect(await w.users.userById(kDemoClientId), isNull);
      final r = await w.signIn();
      expectProfile(r.user!);
      expectProfile((await w.users.userById(kDemoClientId))!);
      expect((await w.users.refresh(r.tokens!.refreshToken)).ok, isTrue);
    });

    test('only that code: not another, not one the repository made, and not '
        'one when none is configured', () async {
      final made = (await w.users.requestEmailOtp(kDemoClientEmail)).devCode!;
      for (final code in ['271828', made, '']) {
        final r = await w.tryCode(code);
        expect((r.ok, r.error, r.tokens), (false, 'otp_invalid', null));
      }
      for (final configured in [null, '', '12345', 'abcdef']) {
        final r = await w
            .withCode(configured)
            .signIn(email: kDemoClientEmail, otp: configured ?? '');
        expect(r.error, 'otp_invalid', reason: '« $configured »');
      }
      expect(await w.users.userById(kDemoClientId), isNull);
    });

    test('its code opens that address only', () async {
      final awa = await w.salons.client(phone: '+2250700000101');
      final r = await w.service.signIn(email: awa.email!, otp: kTestDemoCode);
      expect((r.ok, r.error), (false, 'otp_invalid'));
    });

    test('wrong codes lock nobody out', () async {
      await w.signIn();
      for (var i = 0; i < 8; i++) {
        await w.tryCode('271828');
      }
      await w.signIn();
    });

    test('whoever else holds the address loses it, proven or not, and keeps '
        'their account', () async {
      for (final proven in [false, true]) {
        final squatter = await w.salons.client(phone: '+2250700000101');
        await plantEmail(w, squatter.id, kDemoClientEmail, proven: proven);
        expectProfile((await w.signIn()).user!);
        final after = (await w.users.userById(squatter.id))!;
        expect((after.email, after.name), (null, 'Awa'), reason: '$proven');
      }
    });

    // Found by the review: the sign-in was four steps, and a deletion between two
    // of them left another account holding the address for good.
    test('a deletion at the same moment: the next sign-in is the same account, '
        'and no other has its address', () async {
      for (var i = 0; i < 40; i++) {
        await w.signIn();
        final racing = (w.tryCode(kTestDemoCode), w.tryCode(kTestDemoCode));
        final deleting = w.erasure.eraseUser(kDemoClientId);
        for (final r in [await racing.$1, await racing.$2]) {
          expect((r.ok, r.user?.id), (true, kDemoClientId));
        }
        await deleting;
        expectProfile((await w.signIn()).user!);
      }
      final holders = await w.users.listUsers(
        q: kDemoClientEmail,
        page: 1,
        pageSize: 10,
      );
      expect([for (final u in holders.items) u.id], [kDemoClientId]);
    });
  });

  group('each sign-in puts the profile back', () {
    const photo = 'https://cdn.test/avatar/$kDemoClientId/p1.jpg';

    test('the name, the number and the photo, whose file goes; another '
        'account keeps its own', () async {
      await w.signIn();
      final awa = await w.salons.client(phone: '+2250700000101');
      await w.users.updateUser(awa.id, avatarUrl: 'https://cdn.test/awa.jpg');
      await w.users.updateUser(
        kDemoClientId,
        name: 'John',
        phone: '+2250700000999',
        avatarUrl: photo,
      );
      final again = await w.signIn();
      // A real null: the app reads an empty text as a photo.
      expectProfile(again.user!);
      expect(w.erased.single, contains('avatar/$kDemoClientId/p1.jpg'));
      final other = (await w.users.userById(awa.id))!;
      expect(
        (other.name, other.phoneNumber, other.avatarUrl),
        ('Awa', '+2250700000101', 'https://cdn.test/awa.jpg'),
      );
    });

    test('a ban is not lifted by it', () async {
      final first = await w.signIn();
      await w.users.setStatus(kDemoClientId, 'banned');
      final r = await w.tryCode(kTestDemoCode);
      expect((r.ok, r.error), (false, 'account_suspended'));
      expect((await w.users.userById(kDemoClientId))!.status, 'banned');
      expect((await w.users.refresh(first.tokens!.refreshToken)).ok, isFalse);
      await w.users.setStatus(kDemoClientId, 'active');
      await w.signIn();
    });
  });

  test('deleted for real, and back under the same identifier', () async {
    final owner = await w.salons.owner('provider1');
    final first = await w.signIn();
    final soon = DateTime.now().toUtc().add(const Duration(days: 2));
    await w.salons.booking('b1', userId: kDemoClientId, at: soon);
    expect(
      (await w.erasure.eraseUser(kDemoClientId)).error,
      'future_bookings',
      reason: 'as for anyone',
    );
    await w.salons.appts.update('b1', {'status': 'cancelled'});
    expect((await w.erasure.eraseUser(kDemoClientId)).ok, isTrue);
    expect(await w.users.userById(kDemoClientId), isNull);
    expect((await w.users.refresh(first.tokens!.refreshToken)).ok, isFalse);

    expectProfile((await w.signIn()).user!);
    // « Rendez-vous » is empty, though the identifier is the same; the salon keeps
    // its book, with nobody's name.
    expect(await w.salons.appts.listForUser(kDemoClientId), isEmpty);
    w.salons.now = DateTime.now().toUtc();
    final kept = await w.salons.read(owner, 'b1');
    expect(kept['status'], 'cancelled');
    expect(kept.containsKey('clientContact'), isFalse);
    expect(kept.containsKey('clientDisplayName'), isFalse);
    // Its new bookings are its own, and read as such by the salon.
    await w.salons.booking('b2', userId: kDemoClientId, at: soon);
    expect(
      (await w.salons.read(owner, 'b2'))['clientDisplayName'],
      kDemoClientName,
    );
  });

  test('a salon reads « Test MyWeli » and the number that rings nowhere, '
      'whatever the profile says', () async {
    final owner = await w.salons.owner('provider1');
    await w.signIn();
    await w.users.updateUser(
      kDemoClientId,
      name: 'John',
      phone: '+2250700000999',
    );
    final awa = await w.salons.client(phone: '+2250700000101');
    await w.salons.booking('demo', userId: kDemoClientId);
    await w.salons.booking('awa', userId: awa.id);

    final demo = await w.salons.read(owner, 'demo');
    expect(demo['clientDisplayName'], kDemoClientName);
    expect(demo['clientContact'], {
      'phone': kDemoClientPhone,
      'verified': false,
    });
    final hers = await w.salons.read(owner, 'awa');
    expect(hers['clientDisplayName'], 'Awa');
    expect(hers['clientContact'], {
      'phone': '+2250700000101',
      'verified': false,
    });
  });

  group('the bookings it forgets', () {
    final noon = DateTime.utc(2030, 6, 12, 12);
    final tomorrow = noon.add(const Duration(hours: 22));

    Future<void> forget(
      String id, {
      String userId = kDemoClientId,
      Duration age = const Duration(hours: 3, minutes: 1),
      DateTime? at,
      DateTime? now,
      String status = 'pending',
      String? clientPhone,
    }) => w.salons.booking(
      id,
      userId: userId,
      at: at ?? tomorrow,
      status: status,
      clientPhone: clientPhone,
      createdAt: (now ?? noon).subtract(age),
    );

    test(
      'cancelled 3 hours after they were made, and the salon told, once',
      () async {
        final owner = await w.salons.owner('provider1');
        await w.salons.memberships.ensureOwner(
          providerId: 'provider1',
          accountId: owner,
          email: 'owner@salon.test',
        );
        await forget('asked');
        await forget(
          'accepted',
          status: 'confirmed',
          at: noon.add(const Duration(hours: 1)),
        );
        expect(await w.service.cancelForgotten(noon), 2);
        expect(await w.statusOf('asked'), 'cancelled');
        expect(await w.statusOf('accepted'), 'cancelled');
        expect(await w.toldTo(owner), [
          'Réservation annulée',
          'Réservation annulée',
        ]);
        expect(await w.service.cancelForgotten(noon), 0);
        expect(await w.toldTo(owner), hasLength(2));
      },
    );

    test('not before, not once their time has passed, not one already closed, '
        'and never anybody else’s', () async {
      final awa = await w.salons.client(phone: '+2250700000101');
      await forget('young', age: const Duration(hours: 2, minutes: 59));
      await forget('past', at: noon.subtract(const Duration(minutes: 1)));
      await forget('done', status: 'completed');
      await forget('hers', userId: awa.id);
      // A walk-in the salon entered with the fictional number.
      await forget('walk-in', userId: 'manual', clientPhone: kDemoClientPhone);
      expect(await w.service.cancelForgotten(noon), 0);
      for (final (id, status) in [
        ('young', 'pending'),
        ('past', 'pending'),
        ('done', 'completed'),
        ('hers', 'pending'),
        ('walk-in', 'pending'),
      ]) {
        expect(await w.statusOf(id), status, reason: id);
      }
    });

    test('between 7:00 and 21:00 only: a salon is not told at night', () async {
      final day = DateTime.utc(2030, 6, 12);
      await forget('b', age: const Duration(days: 1), now: day);
      for (final (h, m) in [(21, 0), (23, 30), (3, 30), (6, 59)]) {
        final at = day.add(Duration(hours: h, minutes: m));
        expect(await w.service.cancelForgotten(at), 0, reason: '$h:$m');
      }
      expect(
        await w.service.cancelForgotten(day.add(const Duration(hours: 7))),
        1,
      );
      await forget('evening', age: const Duration(days: 1), now: day);
      expect(
        await w.service.cancelForgotten(
          day.add(const Duration(hours: 20, minutes: 59)),
        ),
        1,
      );
    });

    test('twenty at a time: the next tick takes the rest', () async {
      for (var i = 0; i < 23; i++) {
        await forget('b$i', at: tomorrow.add(Duration(minutes: 30 * i)));
      }
      expect(await w.service.cancelForgotten(noon), 20);
      expect(await w.service.cancelForgotten(noon), 3);
    });

    test('with the code unset too: a closed account’s bookings go', () async {
      await forget('b');
      expect(await w.withCode(null).cancelForgotten(noon), 1);
    });
  });
}
