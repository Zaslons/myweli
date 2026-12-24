import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/appointments/appointment_lifecycle_service.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/appointments/slot_service.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/deposit_service.dart';
import 'package:myweli_backend/src/messaging/booking_notifier.dart';
import 'package:myweli_backend/src/messaging/messaging_models.dart';
import 'package:myweli_backend/src/messaging/salon_notifier.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:myweli_backend/src/storage/storage_service.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import '../../routes/appointments/[id]/cancel.dart' as cancel_route;
import '../../routes/appointments/[id]/deposit.dart' as deposit_route;
import '../../routes/appointments/[id]/index.dart' as one_route;
import '../../routes/appointments/[id]/reschedule.dart' as reschedule_route;
import '../../routes/appointments/index.dart' as list_route;

class _MockRequestContext extends Mock implements RequestContext {}

class _MockNotifier extends Mock implements BookingNotifier {}

class _MockSalonNotifier extends Mock implements SalonNotifier {}

/// A free start a week ahead, never a Sunday: the seeded salon is closed then.
DateTime _slotAt(int hour) {
  final now = DateTime.now().toUtc();
  var d = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).add(const Duration(days: 7));
  while (d.weekday == DateTime.sunday) {
    d = d.add(const Duration(days: 1));
  }
  return DateTime.utc(d.year, d.month, d.day, hour);
}

/// The source without its comments: `/* … */`, and `//` to the end of a
/// line where it does not stand inside a quoted string. A rule about what the
/// code does must not be satisfied by a sentence that describes it; and a
/// string that holds `//`, an address for one, must not hide the rest of its
/// line.
///
/// Crude on purpose. It reads one line at a time: it does not know a string
/// written over several lines, nor a raw string that ends on a backslash, and
/// it takes `/*` inside a string for a comment.
String _stripComments(String source) => source
    .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
    .split('\n')
    .map(_withoutLineComment)
    .join('\n');

String _withoutLineComment(String line) {
  String? quote; // the quote of the string this character stands in
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (quote != null) {
      if (c == r'\') {
        i++; // the character it escapes
      } else if (c == quote) {
        quote = null;
      }
    } else if (c == "'" || c == '"') {
      quote = c;
    } else if (c == '/' && i + 1 < line.length && line[i + 1] == '/') {
      return line.substring(0, i);
    }
  }
  return line;
}

/// What a client's READ of a booking answers and a client's WRITE does not
/// (docs/design/booking-write-answers.md §2.1).
///
/// The two read routes add the salon's facts to the stored booking
/// (`withProviderFacts`). The move, the cancellation and the deposit proof
/// answer the stored booking alone, and the contract says so on each. The
/// client app is built on that difference: it keeps the facts it read, and
/// takes the rest from a write's answer (`Appointment.completedFrom`). Its
/// test doubles answer a write WITHOUT those fields.
///
/// **One list, held on both sides:**
/// `docs/design/fixtures/appointment-read-facts.json`. The app's tests hold
/// their doubles and their model to it
/// (`mobile/test/unit/reschedule_answer_test.dart`). This file holds it to
/// the server, three ways, because each sees what the others cannot:
///
/// - **The real routes, called** on the in-memory stores, for the salon and
///   the bookings seeded here. Sees a field however the code adds it (a
///   double-quoted key, a helper, a spread, a route file). Does NOT see a
///   field added under a condition these bookings do not meet, nor a path of
///   a write that is not walked here.
/// - **The keys the enrichment's source writes**, by a pattern
///   (`'name':`), comments apart. Sees a key written under a condition these
///   bookings do not meet. Does NOT see a key written another way (a
///   constant, a double-quoted key, a helper), nor one added outside that
///   file. It can also call a key what is not one (`cond ? 'x' : …`): a
///   false alarm, to be read.
/// - **The production store's file**, by its source: it writes none of the
///   facts' names as a string. The routes above run on the in-memory store,
///   which never reaches that file. Does NOT see a fact that row would carry
///   without its name written there: a stored map spread into the row, a key
///   built from a column's name.
///
/// **What none of them sees:** a fact added to a read under a condition not
/// met here AND written another way than `'name':`; a write that answers a
/// fact on a path not walked here (the paths walked: a proof, the same proof
/// sent again, a move of a booking waiting and of one accepted, a
/// cancellation of each); a fact the production store's row carries without
/// naming it; the production database itself.
///
/// A write that starts answering the facts on a path walked here turns it
/// red. That can be a decision (the other side of §3): the contract's
/// paragraph, the list and the app's doubles then change with it.
void main() {
  setUpAll(() {
    registerFallbackValue(MessageTemplate.bookingConfirmed);
    registerFallbackValue(SalonEvent.newBooking);
  });

  final root = Directory.current.path.endsWith('backend')
      ? '${Directory.current.path}/..'
      : Directory.current.path;
  final fixture =
      jsonDecode(
            File(
              '$root/docs/design/fixtures/appointment-read-facts.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final facts = (fixture['facts'] as List).cast<String>().toSet();
  final backfilled = (fixture['storedAndBackfilled'] as List)
      .cast<String>()
      .toSet();

  final tokens = TokenService(secret: 'test-secret');
  final access = tokens.issueAccessToken(subject: 'user_A', role: 'user').token;

  late InMemoryAppointmentRepository appts;
  late InMemoryProvidersRepository providers;
  late RequestContext Function(Request) ctx;

  /// Two free starts, a week ahead. Computed once for each test: read again
  /// after midnight UTC, the day would be another one than the day asked for.
  late DateTime morning;
  late DateTime afternoon;

  setUp(() {
    morning = _slotAt(9);
    afternoon = _slotAt(14);
    providers = InMemoryProvidersRepository();
    appts = InMemoryAppointmentRepository();
    final providerAuth = InMemoryProviderAuthRepository(
      tokens: tokens,
      echoDevCode: true,
    );
    final members = MembershipService(
      InMemoryMembershipRepository(),
      providerAuth,
    );
    final lifecycle = AppointmentLifecycleService(
      appts,
      SlotService(providers, appts),
      providers,
    );
    final deposits = DepositService(appts, members, FakeStorageService());
    final accounts = InMemoryAuthRepository(tokens: tokens, echoDevCode: true);
    final notifier = _MockNotifier();
    final salonNotifier = _MockSalonNotifier();
    when(() => notifier.notify(any(), any())).thenAnswer((_) async {});
    when(
      () => salonNotifier.notify(
        any(),
        any(),
        previousAppointmentDate: any(named: 'previousAppointmentDate'),
      ),
    ).thenAnswer((_) async {});

    ctx = (request) {
      final context = _MockRequestContext();
      when(() => context.request).thenReturn(request);
      when(() => context.read<TokenService>()).thenReturn(tokens);
      when(() => context.read<AppointmentRepository>()).thenReturn(appts);
      when(() => context.read<ProvidersRepository>()).thenReturn(providers);
      when(() => context.read<AuthRepository>()).thenReturn(accounts);
      when(() => context.read<MembershipService>()).thenReturn(members);
      when(
        () => context.read<AppointmentLifecycleService>(),
      ).thenReturn(lifecycle);
      when(() => context.read<DepositService>()).thenReturn(deposits);
      when(() => context.read<BookingNotifier>()).thenReturn(notifier);
      when(() => context.read<SalonNotifier>()).thenReturn(salonNotifier);
      return context;
    };
  });

  /// One booking of the caller's, three days ahead, with a deposit to send.
  Future<String> seed(
    String id, {
    int? durationMinutes = 60,
    String status = 'pending',
  }) async {
    await appts.create({
      'id': id,
      'userId': 'user_A',
      'providerId': 'provider1',
      'serviceIds': ['service1'],
      'artistId': null,
      'appointmentDate': DateTime.now()
          .toUtc()
          .add(const Duration(days: 3))
          .toIso8601String(),
      'durationMinutes': durationMinutes,
      'status': status,
      'totalPrice': 15000,
      'depositAmount': 4500,
      'balanceDue': 10500,
      'depositScreenshotUrl': null,
      'createdAt': DateTime.utc(2027).toIso8601String(),
    });
    return id;
  }

  Request get(String path) => Request.get(
    Uri.parse('http://localhost$path'),
    headers: {'Authorization': 'Bearer $access'},
  );

  Request post(String path, [Object? body]) => Request.post(
    Uri.parse('http://localhost$path'),
    headers: {'Authorization': 'Bearer $access'},
    body: jsonEncode(body ?? const {}),
  );

  Future<Map<String, dynamic>> answered(Response res, String what) async {
    expect(res.statusCode, HttpStatus.ok, reason: what);
    return (await res.json() as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> readOne(String id) async => answered(
    await one_route.onRequest(ctx(get('/appointments/$id')), id),
    'GET /appointments/$id',
  );

  /// The three writes whose contract says « as stored », in an order one
  /// booking can go through: a proof while it waits, a move, a cancellation.
  Future<Map<String, Map<String, dynamic>>> theThreeWrites(String id) async => {
    'POST /appointments/{id}/deposit': await answered(
      await deposit_route.onRequest(
        ctx(
          post('/appointments/$id/deposit', {
            'screenshotKey': 'pending/deposit/user_A/x.jpg',
          }),
        ),
        id,
      ),
      'the proof',
    ),
    'POST /appointments/{id}/reschedule': await answered(
      await reschedule_route.onRequest(
        ctx(
          post('/appointments/$id/reschedule', {
            'newDateTime': morning.toIso8601String(),
          }),
        ),
        id,
      ),
      'the move',
    ),
    'POST /appointments/{id}/cancel': await answered(
      await cancel_route.onRequest(ctx(post('/appointments/$id/cancel')), id),
      'the cancellation',
    ),
  };

  test('the list holds twenty facts and one stored field, each once', () {
    expect(facts, hasLength(20));
    expect((fixture['facts'] as List).length, facts.length);
    expect(backfilled, {'durationMinutes'});
    expect(facts.intersection(backfilled), isEmpty);
  });

  test('a read answers every fact of the list, on the booking alone and in '
      'the caller’s list — and nothing else that the stored booking does not '
      'carry', () async {
    final id = await seed('a1');
    final stored = (await appts.byId(id))!.keys.toSet();
    expect(stored.intersection(facts), isEmpty, reason: 'the scenario');

    final one = await readOne(id);
    expect(one.keys.toSet().difference(stored), facts);

    final listed = await answered(
      await list_route.onRequest(ctx(get('/appointments'))),
      'GET /appointments',
    );
    final item = (listed['items'] as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((a) => a['id'] == id);
    expect(item.keys.toSet(), one.keys.toSet());

    // Said, not only named: the seeded salon has a name and a time zone.
    expect(one['providerName'], isNotNull);
    expect(one['providerTimezone'], isNotNull);
    expect(one['serviceNames'], isNotEmpty);
  });

  test('the proof, the move and the cancellation each answer the stored '
      'booking: none of the facts, and a read answers exactly the list '
      'more', () async {
    final id = await seed('a1');
    final one = (await readOne(id)).keys.toSet();
    final writes = await theThreeWrites(id);
    expect(writes, hasLength(3));

    for (final MapEntry(key: route, value: answer) in writes.entries) {
      final keys = answer.keys.toSet();
      expect(keys.intersection(facts), isEmpty, reason: route);
      expect(one.difference(keys), facts, reason: route);
      expect(answer['id'], id, reason: route);
    }
    // Each did what it says: the three answers are not one row read thrice.
    expect(
      writes['POST /appointments/{id}/deposit']!['depositScreenshotUrl'],
      'deposit/user_A/x.jpg',
    );
    expect(
      writes['POST /appointments/{id}/reschedule']!['appointmentDate'],
      morning.toIso8601String(),
    );
    expect(writes['POST /appointments/{id}/cancel']!['status'], 'cancelled');
  });

  test(
    'the duration is the stored one: a read fills it in from the '
    'catalogue where the booking stores none, and a write does not',
    () async {
      final id = await seed('legacy', durationMinutes: null);

      final one = await readOne(id);
      expect(one['durationMinutes'], isNotNull, reason: 'filled in on a read');

      final writes = await theThreeWrites(id);
      for (final MapEntry(key: route, value: answer) in writes.entries) {
        expect(answer['durationMinutes'], isNull, reason: route);
      }

      // …and where the booking stores one, both answer it.
      final kept = await seed('a2', durationMinutes: 45);
      expect((await readOne(kept))['durationMinutes'], 45);
      final move = await answered(
        await reschedule_route.onRequest(
          ctx(
            post('/appointments/$kept/reschedule', {
              'newDateTime': afternoon.toIso8601String(),
            }),
          ),
          kept,
        ),
        'the move',
      );
      expect(move['durationMinutes'], 45);
    },
  );

  test('the other paths of a write answer none of the facts either: the '
      'same proof sent again, and a move and a cancellation of a booking the '
      'salon accepted', () async {
    Future<Map<String, dynamic>> proof(String id) async => answered(
      await deposit_route.onRequest(
        ctx(
          post('/appointments/$id/deposit', {
            'screenshotKey': 'pending/deposit/user_A/x.jpg',
          }),
        ),
        id,
      ),
      'the proof',
    );
    final waiting = await seed('a1');
    final first = await proof(waiting);
    final again = await proof(waiting);
    expect(again, first, reason: 'the scenario: answered as sent');

    final accepted = await seed('a2', status: 'confirmed');
    final moved = await answered(
      await reschedule_route.onRequest(
        ctx(
          post('/appointments/$accepted/reschedule', {
            'newDateTime': afternoon.toIso8601String(),
          }),
        ),
        accepted,
      ),
      'the move of an accepted booking',
    );
    expect(moved['appointmentDate'], afternoon.toIso8601String());
    final cancelled = await answered(
      await cancel_route.onRequest(
        ctx(post('/appointments/$accepted/cancel')),
        accepted,
      ),
      'the cancellation of an accepted booking',
    );
    expect(cancelled['status'], 'cancelled');

    for (final MapEntry(key: path, value: answer) in {
      'the proof sent again': again,
      'the move of an accepted booking': moved,
      'the cancellation of an accepted booking': cancelled,
    }.entries) {
      expect(answer.keys.toSet().intersection(facts), isEmpty, reason: path);
    }
  });

  group('the source says the same', () {
    test('the control of the reading: a comment is left out, and `//` inside '
        'a quoted string hides nothing after it', () {
      expect(
        _stripComments(
          "a /* b 'gone': */ c\n"
          "{'kept': 'https://myweli.com/x', 'alsoKept': 1}, // 'gone': 2\n"
          '{"it\'s": "a // b", \'kept3\': 3} /// \'gone\': 4\n',
        ),
        "a  c\n"
        "{'kept': 'https://myweli.com/x', 'alsoKept': 1}, \n"
        '{"it\'s": "a // b", \'kept3\': 3} \n',
      );
    });

    test('the keys the enrichment writes are the list and the stored field '
        'it fills in — under whatever condition each is written', () {
      // Its map keys, comments apart: `'providerName': …`. A key written
      // under a condition the bookings of this file do not meet is seen
      // here, and nowhere above.
      final written = RegExp(r"'([A-Za-z0-9_]+)'\s*:")
          .allMatches(
            _stripComments(
              File(
                '$root/backend/lib/src/appointments/appointment_enrichment.dart',
              ).readAsStringSync(),
            ),
          )
          .map((m) => m.group(1)!)
          .toSet();
      expect(written, {...facts, ...backfilled});
    });

    test('the production store’s row names none of the facts', () {
      // `_toDto` serves the read and the update alike. The routes above run
      // on the in-memory store, which never reaches this file.
      final source = _stripComments(
        File(
          '$root/backend/lib/src/db/postgres_appointment_repository.dart',
        ).readAsStringSync(),
      );
      expect(source, contains("'depositScreenshotUrl':"), reason: 'control');
      for (final fact in facts) {
        expect(source, isNot(contains("'$fact'")), reason: fact);
        expect(source, isNot(contains('"$fact"')), reason: fact);
      }
    });
  });

  group('the contract says the same', () {
    final contract =
        loadYaml(File('$root/docs/api/openapi.yaml').readAsStringSync())
            as YamlMap;

    test('the fields its `Appointment` marks « Consumer-read enrichment » '
        'are the list, and its duration is the one it calls backfilled', () {
      final properties =
          (((contract['components'] as YamlMap)['schemas']
                      as YamlMap)['Appointment']
                  as YamlMap)['properties']
              as YamlMap;
      final marked = {
        for (final MapEntry(:key, :value) in properties.entries)
          if ('${(value as YamlMap)['description'] ?? ''}'.contains(
            'Consumer-read enrichment',
          ))
            key as String,
      };
      expect(marked, facts);
      for (final field in backfilled) {
        expect(
          '${(properties[field] as YamlMap)['description']}',
          contains('Backfilled'),
          reason: field,
        );
      }
    });

    test('each of the three writes is described as answering the stored '
        'booking, without those fields', () {
      for (final path in [
        '/appointments/{id}/deposit',
        '/appointments/{id}/reschedule',
        '/appointments/{id}/cancel',
      ]) {
        final ok =
            ((((contract['paths'] as YamlMap)[path] as YamlMap)['post']
                        as YamlMap)['responses']
                    as YamlMap)['200']
                as YamlMap;
        final said = '${ok['description']}'.replaceAll(RegExp(r'\s+'), ' ');
        expect(said, contains('**as stored**'), reason: path);
        expect(
          said,
          contains(
            'None of the fields the `Appointment` schema marks '
            '« Consumer-read enrichment » is answered',
          ),
          reason: path,
        );
        expect(
          said,
          contains('`durationMinutes` is the stored value, not backfilled'),
          reason: path,
        );
      }
    });
  });
}
