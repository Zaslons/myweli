import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/deposit_service.dart';
import 'package:myweli_backend/src/messaging/booking_notifier.dart';
import 'package:myweli_backend/src/messaging/messaging_models.dart';
import 'package:myweli_backend/src/messaging/salon_notifier.dart';
import 'package:myweli_backend/src/storage/storage_service.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import '../routes/appointments/[id]/deposit.dart' as deposit_route;
import 'contract/openapi_shape.dart';

class _MockRequestContext extends Mock implements RequestContext {}

class _MockNotifier extends Mock implements BookingNotifier {}

class _MockSalonNotifier extends Mock implements SalonNotifier {}

/// `//` to end of line and `/* … */`: a rule about what the route does must
/// not be satisfied by a sentence that describes it. Crude on purpose, as in
/// `booking_notices_test.dart`.
String _stripComments(String source) => source
    .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
    .replaceAll(RegExp(r'//[^\n]*'), '');

/// A deposit proof the server refuses: once the booking's time has come, and
/// where no deposit is due. docs/design/deposit-proof-late-or-not-due.md §3.1
/// and §7.
///
/// Every booking here is dated by [at] and every call is judged at [now], the
/// instant the test chose: nothing in this file reads the wall clock.
void main() {
  setUpAll(() {
    registerFallbackValue(MessageTemplate.bookingConfirmed);
    registerFallbackValue(SalonEvent.newBooking);
  });

  final root = Directory.current.path.endsWith('backend')
      ? '${Directory.current.path}/..'
      : Directory.current.path;

  /// The booking's time.
  final at = DateTime.utc(2027, 3, 14, 15);

  /// The server's present, moved by each test.
  late DateTime now;

  late InMemoryAppointmentRepository appts;
  late FakeStorageService store;
  late DepositService service;
  final tokens = TokenService(secret: 'test-secret');
  final accessA = tokens
      .issueAccessToken(subject: 'user_A', role: 'user')
      .token;

  const key = 'pending/deposit/user_A/x.jpg';
  const promoted = 'deposit/user_A/x.jpg';

  DepositService serviceOver(FakeStorageService storage) => DepositService(
    appts,
    MembershipService(
      InMemoryMembershipRepository(),
      InMemoryProviderAuthRepository(tokens: tokens, echoDevCode: true),
    ),
    storage,
    clock: () => now,
  );

  /// One booking. [date] and [deposit] take any value, so a row the database
  /// could never hold (no date, no amount) can still be put to the service.
  Future<void> seed(
    String id, {
    String userId = 'user_A',
    String status = 'pending',
    Object? date = #theBookingsTime,
    Object? deposit = 4500,
    bool withDeposit = true,
    String? screenshot,
  }) => appts.create({
    'id': id,
    'userId': userId,
    'providerId': 'provider1',
    'serviceIds': ['service1'],
    'artistId': null,
    'appointmentDate': date == #theBookingsTime ? at.toIso8601String() : date,
    'durationMinutes': 60,
    'status': status,
    'totalPrice': 15000,
    if (withDeposit) 'depositAmount': deposit,
    'balanceDue': 10500,
    'depositScreenshotUrl': screenshot,
    'createdAt': DateTime.utc(2027).toIso8601String(),
  });

  /// Nothing left the waiting area, nothing was removed, and the booking holds
  /// what it held: a refusal stores nothing.
  Future<void> expectNothingStored(String id, {String? stillHolds}) async {
    expect(store.copied, isEmpty, reason: 'a refused image was promoted');
    expect(store.deleted, isEmpty, reason: 'a refusal deleted an object');
    expect((await appts.byId(id))!['depositScreenshotUrl'], stillHolds);
  }

  setUp(() {
    appts = InMemoryAppointmentRepository();
    store = FakeStorageService();
    service = serviceOver(store);
    now = at.subtract(const Duration(days: 1));
  });

  group('the booking’s time (the server’s own clock)', () {
    test('one minute before: the proof is taken', () async {
      await seed('a1');
      now = at.subtract(const Duration(minutes: 1));
      final r = await service.submit('user_A', 'a1', key);
      expect(r.ok, isTrue);
      expect(r.replayed, isFalse);
      expect((r.data! as Map)['depositScreenshotUrl'], promoted);
    });

    test('exactly at the time: refused — at the time is past', () async {
      await seed('a1');
      now = at;
      final r = await service.submit('user_A', 'a1', key);
      expect(r.ok, isFalse);
      expect(r.error, 'appointment_passed');
      expect(r.data, isNull);
      await expectNothingStored('a1');
    });

    test('one millisecond after, one minute after, one year after: '
        'refused', () async {
      await seed('a1');
      for (final late in const [
        Duration(milliseconds: 1),
        Duration(minutes: 1),
        Duration(days: 365),
      ]) {
        now = at.add(late);
        final r = await service.submit('user_A', 'a1', key);
        expect(r.error, 'appointment_passed', reason: '$late after');
      }
      await expectNothingStored('a1');
    });

    test('the present is read at each call, not once when the service is '
        'built', () async {
      await seed('a1');
      now = at.add(const Duration(minutes: 1));
      expect(
        (await service.submit('user_A', 'a1', key)).error,
        'appointment_passed',
      );
      now = at.subtract(const Duration(minutes: 1));
      expect((await service.submit('user_A', 'a1', key)).ok, isTrue);
    });

    test('two instants are compared, however the time is written: an offset '
        'is not read as UTC', () async {
      // 16:00 at +01:00 IS 15:00 UTC: the same instant as [at].
      await seed('a1', date: '2027-03-14T16:00:00.000+01:00');
      now = at.subtract(const Duration(minutes: 1));
      expect((await service.submit('user_A', 'a1', key)).ok, isTrue);

      await seed('a2', date: '2027-03-14T16:00:00.000+01:00');
      now = at;
      expect(
        (await service.submit('user_A', 'a2', key)).error,
        'appointment_passed',
      );
    });

    test('a new image after the time, on a booking that already holds a '
        'proof: refused, and the proof it holds stays', () async {
      await seed('a1', screenshot: 'deposit/user_A/first.jpg');
      now = at.add(const Duration(minutes: 5));
      final r = await service.submit('user_A', 'a1', key);
      expect(r.error, 'appointment_passed');
      await expectNothingStored('a1', stillHolds: 'deposit/user_A/first.jpg');
    });

    test('an image too large, after the time: refused for the time, and the '
        'image is not even looked at', () async {
      // The time rule sits ABOVE the size check, which is where an object
      // leaves `pending/` or is deleted. Below it, this would answer
      // `upload_too_large` and delete the object.
      store = FakeStorageService(sizes: {key: 50 * 1024 * 1024});
      service = serviceOver(store);
      await seed('a1');
      now = at.add(const Duration(minutes: 1));
      final r = await service.submit('user_A', 'a1', key);
      expect(r.error, 'appointment_passed');
      await expectNothingStored('a1');
    });
  });

  group('a lost answer, sent again', () {
    test('the same image after the time is answered as sent: it WAS '
        'sent', () async {
      await seed('a1');
      now = at.subtract(const Duration(minutes: 1));
      expect((await service.submit('user_A', 'a1', key)).ok, isTrue);
      final copiedOnce = List.of(store.copied);
      final deletedOnce = List.of(store.deleted);

      now = at.add(const Duration(hours: 2));
      final again = await service.submit('user_A', 'a1', key);
      expect(again.ok, isTrue, reason: 'a proof that was sent is not « late »');
      expect(again.replayed, isTrue);
      expect((again.data! as Map)['depositScreenshotUrl'], promoted);
      // Nothing more was moved or removed by the second sending.
      expect(store.copied, copiedOnce);
      expect(store.deleted, deletedOnce);
    });

    test('once the salon answered, the same image is `invalid_state`, before '
        'and after the time alike', () async {
      await seed('a1', status: 'confirmed', screenshot: promoted);
      for (final n in [
        at.subtract(const Duration(minutes: 1)),
        at.add(const Duration(minutes: 1)),
      ]) {
        now = n;
        expect(
          (await service.submit('user_A', 'a1', key)).error,
          'invalid_state',
        );
      }
    });
  });

  group('no deposit due', () {
    test('a booking that asks for no deposit takes no proof', () async {
      await seed('a1', deposit: 0);
      final r = await service.submit('user_A', 'a1', key);
      expect(r.ok, isFalse);
      expect(r.error, 'no_deposit_due');
      expect(r.data, isNull);
      await expectNothingStored('a1');
    });

    test('an amount below zero, a missing amount, an amount that is not a '
        'number: none is a deposit due', () async {
      await seed('neg', deposit: -1);
      await seed('nul', deposit: null);
      await seed('str', deposit: '4500');
      await seed('none', withDeposit: false);
      for (final id in ['neg', 'nul', 'str', 'none']) {
        expect(
          (await service.submit('user_A', id, key)).error,
          'no_deposit_due',
          reason: id,
        );
        await expectNothingStored(id);
      }
    });

    test('the smallest deposit is a deposit', () async {
      await seed('a1', deposit: 1);
      expect((await service.submit('user_A', 'a1', key)).ok, isTrue);
    });

    test('above the image’s name and above a second sending: on such a '
        'booking every call gets the one answer', () async {
      // The road that books with a proof inline stores one even where no
      // deposit is due (question 4 of the spec, left for its own step).
      await seed('a1', deposit: 0, screenshot: promoted);
      expect(
        (await service.submit('user_A', 'a1', 'not-a-key')).error,
        'no_deposit_due',
      );
      expect(
        (await service.submit('user_A', 'a1', key)).error,
        'no_deposit_due',
        reason: 'the recorded image, sent again',
      );
      await expectNothingStored('a1', stillHolds: promoted);
    });

    test('with no deposit AND the time passed, the answer is '
        '`no_deposit_due`', () async {
      await seed('a1', deposit: 0);
      now = at.add(const Duration(minutes: 1));
      expect(
        (await service.submit('user_A', 'a1', key)).error,
        'no_deposit_due',
      );
    });
  });

  group('what comes first', () {
    test('someone else’s booking is `forbidden`, whatever else is true of '
        'it: the new answers tell a stranger nothing', () async {
      await seed('late');
      await seed('free', deposit: 0);
      await seed('undated', date: 'not a date');
      now = at.add(const Duration(minutes: 1));
      for (final id in ['late', 'free', 'undated']) {
        expect(
          (await service.submit(
            'user_B',
            id,
            'pending/deposit/user_B/x.jpg',
          )).error,
          'forbidden',
          reason: id,
        );
      }
    });

    test('a booking that is no longer waiting is `invalid_state`, late or '
        'not, with a deposit or not', () async {
      await seed('cancelled', status: 'cancelled');
      await seed('confirmed', status: 'confirmed');
      await seed('rejected', status: 'rejected', deposit: 0);
      for (final n in [
        at.subtract(const Duration(minutes: 1)),
        at.add(const Duration(minutes: 1)),
      ]) {
        now = n;
        for (final id in ['cancelled', 'confirmed', 'rejected']) {
          expect(
            (await service.submit('user_A', id, key)).error,
            'invalid_state',
            reason: '$id at $n',
          );
        }
      }
    });

    test('an image that is not the caller’s is `invalid_input` after the '
        'time too: the name is checked before the clock', () async {
      await seed('a1');
      now = at.add(const Duration(minutes: 1));
      expect(
        (await service.submit(
          'user_A',
          'a1',
          'pending/deposit/user_B/x.jpg',
        )).error,
        'invalid_input',
      );
      expect((await service.submit('user_A', 'a1', 42)).error, 'invalid_input');
    });

    test('an unknown booking is `not_found`', () async {
      now = at.add(const Duration(minutes: 1));
      expect((await service.submit('user_A', 'nope', key)).error, 'not_found');
    });
  });

  group('a date the server cannot read', () {
    test('refuses, and never takes the proof: no text, no value, a value '
        'that is not text', () async {
      await seed('words', date: 'not a date');
      await seed('empty', date: '');
      await seed('nul', date: null);
      await seed('number', date: 1805036400000);
      for (final id in ['words', 'empty', 'nul', 'number']) {
        final r = await service.submit('user_A', id, key);
        expect(r.ok, isFalse, reason: id);
        expect(r.error, 'invalid_state', reason: id);
        await expectNothingStored(id);
      }
    });
  });

  group('the route', () {
    late _MockNotifier notifier;
    late _MockSalonNotifier salonNotifier;

    RequestContext ctx(Request request) {
      final context = _MockRequestContext();
      when(() => context.request).thenReturn(request);
      when(() => context.read<TokenService>()).thenReturn(tokens);
      when(() => context.read<DepositService>()).thenReturn(service);
      when(() => context.read<SalonNotifier>()).thenReturn(salonNotifier);
      when(() => context.read<BookingNotifier>()).thenReturn(notifier);
      return context;
    }

    Request post(String id) => Request(
      'POST',
      Uri.parse('http://localhost/appointments/$id/deposit'),
      headers: {'Authorization': 'Bearer $accessA'},
      body: jsonEncode({'screenshotKey': key}),
    );

    setUp(() {
      notifier = _MockNotifier();
      salonNotifier = _MockSalonNotifier();
      when(() => notifier.notify(any(), any())).thenAnswer((_) async {});
      when(() => salonNotifier.notify(any(), any())).thenAnswer((_) async {});
    });

    /// What each refusal for good is made of. A row of the shared table with
    /// no entry here fails its test: the table may not name a code this file
    /// cannot make the server answer.
    final arrange = <String, Future<void> Function()>{
      'appointment_passed': () async {
        await seed('a1');
        now = at;
      },
      'invalid_state': () => seed('a1', status: 'cancelled'),
      'no_deposit_due': () => seed('a1', deposit: 0),
    };

    final rows =
        ((jsonDecode(
                      File(
                        '$root/docs/design/fixtures/deposit-refusals.json',
                      ).readAsStringSync(),
                    )
                    as Map<String, dynamic>)['rows']
                as List)
            .cast<Map<String, dynamic>>();

    test('control: before the time, with a deposit due, the proof is taken '
        'and both sides are told once', () async {
      await seed('a1');
      final res = await deposit_route.onRequest(ctx(post('a1')), 'a1');
      expect(res.statusCode, HttpStatus.ok);
      verify(
        () => notifier.notify(any(), MessageTemplate.depositReceived),
      ).called(1);
      verify(
        () => salonNotifier.notify(any(), SalonEvent.depositSubmitted),
      ).called(1);
    });

    test('the shared table holds the three refusals for good, and says which '
        'two a screen names', () {
      expect(rows.map((r) => r['code']).toList(), [
        'appointment_passed',
        'invalid_state',
        'no_deposit_due',
      ]);
      expect(
        {
          for (final r in rows)
            if (r['closes'] == true) r['code'],
        },
        {'appointment_passed', 'invalid_state'},
      );
      for (final r in rows) {
        // A code a screen closes on has its sentence; the other has none.
        expect(
          r['text'] is String && (r['text'] as String).trim().isNotEmpty,
          r['closes'],
          reason: '${r['code']}',
        );
      }
    });

    for (final row in rows) {
      final code = row['code'] as String;
      test('$code: the route answers ${row['status']} with that code, and '
          'tells neither the client nor the salon', () async {
        final make = arrange[code];
        expect(
          make,
          isNotNull,
          reason: 'the table names « $code » and no case here produces it',
        );
        await make!();
        final res = await deposit_route.onRequest(ctx(post('a1')), 'a1');
        expect(res.statusCode, row['status']);
        final body = await res.json() as Map;
        expect(body['error'], code);
        // The envelope and nothing else: no booking, no date, no amount.
        expect(body.keys.toSet().difference({'error', 'message'}), isEmpty);
        verifyNever(() => notifier.notify(any(), any()));
        verifyNever(() => salonNotifier.notify(any(), any()));
        await expectNothingStored('a1');
      });
    }

    test('every conflict the route can answer has its row in the table: a '
        'fourth code without its words fails here', () {
      final source = _stripComments(
        File(
          '$root/backend/routes/appointments/[id]/deposit.dart',
        ).readAsStringSync(),
      );
      final conflicts = RegExp(
        r"jsonError\(\s*HttpStatus\.conflict,\s*'([a-z_]+)'",
      ).allMatches(source).map((m) => m.group(1)).toSet();
      expect(
        conflicts,
        isNotEmpty,
        reason: 'the route no longer spells a conflict this test can read',
      );
      expect(conflicts, {
        for (final r in rows)
          if (r['status'] == HttpStatus.conflict) r['code'],
      });
    });

    test('the contract lists each of them under 409, and states the two '
        'rules', () {
      final op = OpenApiShape().operation('/appointments/{id}/deposit', 'post');
      final conflict = (op['responses'] as YamlMap)['409'] as YamlMap;
      final listed = '${conflict['description']}';
      for (final r in rows) {
        expect(listed, contains('`${r['code']}`'), reason: '409 description');
      }
      final described = '${op['description']}';
      expect(described, contains('`appointment_passed`'));
      expect(described, contains('`no_deposit_due`'));
    });
  });

  group('the composition root', () {
    test('gives the deposit service no clock of its own: production reads '
        'the wall clock', () {
      final source = _stripComments(
        File('$root/backend/lib/src/dependencies.dart').readAsStringSync(),
      );
      final built = RegExp(
        r'depositService\s*=\s*DepositService\(([^;]*)\);',
        dotAll: true,
      ).firstMatch(source);
      expect(built, isNotNull, reason: 'the service is no longer built here');
      expect(built!.group(1), isNot(contains('clock')));
    });
  });
}
