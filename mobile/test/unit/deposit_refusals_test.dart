import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/deposit_refusal.dart';
import 'package:myweli/core/utils/deposit_state.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/services/interfaces/appointment_service_interface.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/frozen_clock.dart';
import '../support/write_answer.dart';

class _Service extends Mock implements AppointmentServiceInterface {}

/// A deposit proof the server refuses for good
/// (docs/design/deposit-proof-late-or-not-due.md §3.3 and §7): the words, the
/// code's road from the service to the window, the server's word on a
/// booking's time, and the sample service refusing as the server does.
///
/// The website reads the same table (`web/tests/deposit-refusals.test.tsx`) and
/// so does the server (`backend/test/deposit_late_or_not_due_test.dart`): a
/// sentence changed on one surface turns that surface red; changed in the
/// file, it turns them all red.
void main() {
  final rows =
      ((jsonDecode(
                    File(
                      '../docs/design/fixtures/deposit-refusals.json',
                    ).readAsStringSync(),
                  )
                  as Map<String, dynamic>)['rows']
              as List)
          .cast<Map<String, dynamic>>();

  group('the shared table', () {
    test('holds the three refusals for good', () {
      expect(rows.map((r) => r['code']), [
        'appointment_passed',
        'invalid_state',
        'no_deposit_due',
      ]);
    });

    for (final row in rows) {
      final code = row['code'] as String;
      test(
        '$code: ${row['closes'] == true ? 'the window closes on exactly '
                  'its sentence' : 'no words of its own, and the window '
                  'stays'}',
        () {
          expect(depositRefusedForGood(code), row['text']);
          expect(
            DepositSending.notSent(code: code).closedFor,
            row['text'],
            reason: 'what the window reads',
          );
        },
      );
    }

    test('the app closes on no code the table does not name', () {
      expect(kDepositRefusedForGood.keys.toSet(), {
        for (final r in rows)
          if (r['closes'] == true) r['code'],
      });
    });

    test('a failure another sending can fix closes nothing: no code, an '
        'unknown code, the caller’s own faults, our storage', () {
      for (final code in [
        null,
        '',
        'storage_unavailable',
        'upload_too_large',
        'upload_not_found',
        'invalid_input',
        'forbidden',
        'not_found',
        'unauthorized',
        'rate_limited',
        'APPOINTMENT_PASSED',
      ]) {
        expect(depositRefusedForGood(code), isNull, reason: '$code');
        expect(DepositSending.notSent(code: code).closedFor, isNull);
      }
    });

    test('a proof that was sent closes nothing', () {
      expect(const DepositSending.sent().closedFor, isNull);
      expect(const DepositSending.sent().sent, isTrue);
    });

    // What the two sentences may and may not say (spec §0, questions 2 and 3).
    for (final sentence in kDepositRefusedForGood.values) {
      test('« ${sentence.substring(0, 36)}… » claims nothing MyWeli does not '
          'know', () {
        // An earlier proof may already be recorded when the refusal comes.
        expect(sentence, isNot(contains('n’a pas été envoyé')));
        // No refund is promised, and MyWeli holds no money.
        expect(sentence.toLowerCase(), isNot(contains('rembours')));
        expect(
          sentence,
          endsWith(
            'Si vous avez déjà payé l’acompte, voyez directement avec le '
            'salon\u00a0: MyWeli ne détient aucun acompte.',
          ),
        );
        // Its last clauses are the sentence already approved for the page.
        expect(sentence, endsWith(kDepositSeeTheSalon.substring(1)));
        // French: a no-break space before each colon, never a plain one.
        expect(sentence, isNot(contains(' :')));
        expect('\u00a0:'.allMatches(sentence), hasLength(2));
      });
    }
  });

  group('how the window ended', () {
    test('four endings, each its own', () {
      const sent = DepositEnd.sent();
      const owed = DepositEnd.notSent();
      const closed = DepositEnd.closed();
      const refused = DepositEnd.refused('Pourquoi.');
      expect({sent, owed, closed, refused}, hasLength(4));
      expect(const DepositEnd.refused('Pourquoi.'), refused);
      expect(const DepositEnd.refused('Autre.'), isNot(refused));

      expect(
        [sent.sent, owed.sent, closed.sent, refused.sent],
        [true, false, false, false],
      );
      // Only one of them leaves the page under something to say.
      expect(
        [sent.refusal, owed.refusal, closed.refusal, refused.refusal],
        [null, null, null, 'Pourquoi.'],
      );
      expect(
        [sent.saidWhy, owed.saidWhy, closed.saidWhy, refused.saidWhy],
        [false, false, true, false],
      );
      expect(
        [sent.forGood, owed.forGood, closed.forGood, refused.forGood],
        [false, false, true, true],
      );
    });
  });

  group('the server’s word outlasts the device’s clock', () {
    final at = DateTime.utc(2027, 3, 14, 15);

    test('nothing said by the server: the device’s instant, whichever side '
        'of the booking it is on', () {
      for (final device in [
        at.subtract(const Duration(hours: 3)),
        at,
        at.add(const Duration(hours: 3)),
      ]) {
        expect(instantForBooking(at, device, serverSaidPassed: false), device);
      }
    });

    test('the server said the time has come and the device still says '
        '« ahead »: the booking’s own time, which counts as past', () {
      final late = at.subtract(const Duration(hours: 3));
      final judged = instantForBooking(at, late, serverSaidPassed: true);
      expect(judged, at);
      expect(at.isAfter(judged), isFalse, reason: 'no longer ahead');
    });

    test('…and a device already past the time keeps its own instant', () {
      final after = at.add(const Duration(minutes: 5));
      expect(instantForBooking(at, after, serverSaidPassed: true), after);
      expect(instantForBooking(at, at, serverSaidPassed: true), at);
    });

    Appointment booking({String? proof}) => Appointment(
      id: 'a1',
      userId: 'u1',
      providerId: const SalonId('p1'),
      serviceIds: const ['s1'],
      appointmentDate: at,
      status: AppointmentStatus.pending,
      totalPrice: 20000,
      depositAmount: 6000,
      balanceDue: 14000,
      depositScreenshotUrl: proof,
      createdAt: DateTime.utc(2027),
    );

    test('the deposit row then offers no sending — and without the server’s '
        'word it still does (the control)', () {
      final late = at.subtract(const Duration(hours: 3));
      DepositState row(Appointment a, {required bool said}) => depositState(
        a,
        instantForBooking(a.appointmentDate, late, serverSaidPassed: said),
      )!;

      final control = row(booking(), said: false);
      expect(control.action, DepositAction.send);
      expect(control.label, 'Acompte à envoyer');

      final none = row(booking(), said: true);
      expect(none.action, isNull);
      expect(none.label, 'Aucun justificatif envoyé');

      final held = row(booking(proof: 'deposit/u1/first.jpg'), said: true);
      expect(held.action, DepositAction.viewProof);
      expect(held.label, 'Acompte — non confirmé');
      expect(held.sentence, kDepositSeeTheSalon);
    });
  });

  group('AppointmentProvider.submitDeposit', () {
    // Set once: the locator's services are `late final`.
    final service = _Service();

    setUpAll(() {
      serviceLocator.appointmentService = service;
      registerFallbackValue(<String>[]);
      registerFallbackValue(DateTime(2024));
      registerFallbackValue(const SalonId('p1'));
    });

    setUp(() => reset(service));

    final at = DateTime.utc(2030, 6, 24, 10);

    Appointment pending({
      String? proof,
      AppointmentStatus? status,
      DateTime? time,
    }) => Appointment(
      id: 'a1',
      userId: 'u1',
      providerId: const SalonId('p1'),
      serviceIds: const ['s1'],
      appointmentDate: time ?? at,
      status: status ?? AppointmentStatus.pending,
      totalPrice: 20000,
      depositAmount: 6000,
      balanceDue: 14000,
      depositScreenshotUrl: proof,
      createdAt: DateTime.utc(2024),
    );

    /// A booking as a READ answers it: with the salon's facts, which the
    /// server adds on its two read routes only.
    Appointment read({String? proof}) => pending(proof: proof).copyWith(
      providerName: 'Beauté Divine',
      providerStatus: 'suspended',
      providerPhone: '+2250700000002',
      providerAddress: 'Rue des Jardins, Cocody',
      providerTimezone: 'Africa/Abidjan',
      serviceNames: const ['Tresses'],
    );

    /// What a sending answers.
    ///
    /// **Once a proof is accepted, the reads that follow reach nobody.** The
    /// store reads the booking again behind an accepted write
    /// (docs/design/booking-reads-and-answers.md §3), and these tests hold
    /// what the ANSWER gives: what the page shows until that read is back,
    /// and for good when it fails. Answered by a double that still holds the
    /// booking as it was before the proof, that read would undo the answer
    /// for every test that looks after it is laid.
    ///
    /// The tests that look in the very turn the sending returns were not
    /// hidden by an answered read (tried on 2026-12-24): an accident of
    /// ordering, which one `await` more would end. Unanswered, nothing
    /// depends on it.
    void sendingAnswers(FutureOr<ApiResponse<Appointment>> Function() answer) {
      when(
        () => service.submitDeposit(
          appointmentId: any(named: 'appointmentId'),
          screenshotKey: any(named: 'screenshotKey'),
        ),
      ).thenAnswer((_) async {
        final response = await answer();
        if (response.success) {
          when(
            () => service.getAppointmentById(any()),
          ).thenThrow(const SocketException('no network'));
        }
        return response;
      });
    }

    Future<DepositSending> send(AppointmentProvider p) =>
        p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');

    /// Lets the quiet second read, which nobody awaits, come back.
    Future<void> settled() => Future<void>.delayed(Duration.zero);

    test('sent from a booking’s page: that page’s booking holds the proof — '
        'it kept « Acompte à envoyer » over a proof just sent', () async {
      when(
        () => service.getAppointmentById('a1'),
      ).thenAnswer((_) async => ApiResponse.success(pending()));
      sendingAnswers(() => ApiResponse.success(pending(proof: 'deposit/x')));

      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      expect(p.selectedAppointment!.depositScreenshotUrl, isNull);

      final ended = await send(p);
      expect(ended.sent, isTrue);
      expect(ended.code, isNull);
      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');
      expect(p.error, isNull);
      expect(p.errorCode, isNull);
    });

    test('the server answers a proof with the stored row, WITHOUT the salon’s '
        'facts: the booking held here keeps them, on its page and in the '
        'list — and what the row stores is the answer’s', () async {
      when(
        () => service.getAppointmentById('a1'),
      ).thenAnswer((_) async => ApiResponse.success(read()));
      when(
        () => service.getUserAppointments(status: any(named: 'status')),
      ).thenAnswer((_) async => ApiResponse.success([read()]));
      // As `POST /appointments/{id}/deposit` answers: no name, no status, no
      // number — and, to tell what is taken from what is kept, another total.
      final bare = asAWriteAnswers(
        read(proof: 'deposit/x'),
      ).copyWith(totalPrice: 1);
      expect(bare.providerName, isNull, reason: 'the scenario: a bare row');
      expect(bare.providerStatus, isNull, reason: 'the scenario: a bare row');
      sendingAnswers(() => ApiResponse.success(bare));

      final p = AppointmentProvider();
      await p.loadAppointments();
      await p.loadAppointmentById('a1');
      final ended = await send(p);
      expect(ended.sent, isTrue);

      for (final held in [p.selectedAppointment!, p.appointments.single]) {
        expect(held.depositScreenshotUrl, 'deposit/x');
        expect(held.totalPrice, 1, reason: 'the row’s own: the answer’s');
        expect(held, read(proof: 'deposit/x').copyWith(totalPrice: 1));
        expect(factsLost(read(), held), isEmpty);
        expect(held.providerName, 'Beauté Divine');
        expect(held.providerPhone, '+2250700000002');
        expect(held.providerAddress, 'Rue des Jardins, Cocody');
        expect(held.serviceNames, ['Tresses']);
        // A stopped salon is not taken for a live one.
        expect(held.providerStatus, 'suspended');
        expect(held.salonIsLive, isFalse);
      }
    });

    test('the salon had moved the booking since the app last read it: the '
        'proof’s answer shows the new time at once, on its page and in the '
        'list — it showed only at the next read', () async {
      final tomorrow = at.add(const Duration(days: 1));
      when(
        () => service.getAppointmentById('a1'),
      ).thenAnswer((_) async => ApiResponse.success(read()));
      when(
        () => service.getUserAppointments(status: any(named: 'status')),
      ).thenAnswer((_) async => ApiResponse.success([read()]));
      sendingAnswers(
        () => ApiResponse.success(
          asAWriteAnswers(read(proof: 'deposit/x'), appointmentDate: tomorrow),
        ),
      );

      final p = AppointmentProvider();
      await p.loadAppointments();
      await p.loadAppointmentById('a1');
      expect(p.selectedAppointment!.appointmentDate, at, reason: 'scenario');
      await send(p);

      for (final held in [p.selectedAppointment!, p.appointments.single]) {
        expect(held.appointmentDate, tomorrow);
        expect(held.depositScreenshotUrl, 'deposit/x');
        expect(factsLost(read(), held), isEmpty);
      }
      // From the answer alone: the page's opening, and the read behind the
      // proof, which reached nobody.
      verify(() => service.getAppointmentById('a1')).called(2);
    });

    test(
      'the list’s booking and the page’s are each completed from what '
      'that place held: the page’s was read alone, and is the newer',
      () async {
        // The list was read before the salon changed its number; the page after.
        when(
          () => service.getUserAppointments(status: any(named: 'status')),
        ).thenAnswer((_) async => ApiResponse.success([read()]));
        when(() => service.getAppointmentById('a1')).thenAnswer(
          (_) async => ApiResponse.success(
            read().copyWith(providerPhone: '+2250700000009'),
          ),
        );
        sendingAnswers(
          () => ApiResponse.success(asAWriteAnswers(read(proof: 'deposit/x'))),
        );

        final p = AppointmentProvider();
        await p.loadAppointments();
        await p.loadAppointmentById('a1');
        await send(p);

        expect(p.selectedAppointment!.providerPhone, '+2250700000009');
        expect(p.appointments.single.providerPhone, '+2250700000002');
        expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');
        expect(p.appointments.single.depositScreenshotUrl, 'deposit/x');
      },
    );

    test('sent for another booking than the page’s: that page is left '
        'alone', () async {
      when(() => service.getAppointmentById('b')).thenAnswer(
        (_) async => ApiResponse.success(pending().copyWith(id: 'b')),
      );
      sendingAnswers(() => ApiResponse.success(pending(proof: 'deposit/x')));

      final p = AppointmentProvider();
      await p.loadAppointmentById('b');
      await send(p);
      expect(p.selectedAppointment!.id, 'b');
      expect(p.selectedAppointment!.depositScreenshotUrl, isNull);
    });

    for (final row in rows) {
      final code = row['code'] as String;
      test('refused with $code: the code comes back with the answer, and is '
          'the provider’s too', () async {
        when(
          () => service.getAppointmentById('a1'),
        ).thenAnswer((_) async => ApiResponse.success(pending()));
        sendingAnswers(() => ApiResponse.error('Des mots.', code: code));

        final p = AppointmentProvider();
        final ended = await send(p);
        expect(ended.sent, isFalse);
        expect(ended.code, code);
        expect(ended.closedFor, row['text']);
        expect(p.errorCode, code);
        expect(p.error, 'Des mots.');
        await settled();
      });
    }

    test('the code of an EARLIER action is cleared: a refused booking’s is '
        'not this sending’s', () async {
      when(
        () => service.bookAppointment(
          providerId: any(named: 'providerId'),
          serviceIds: any(named: 'serviceIds'),
          appointmentDateTime: any(named: 'appointmentDateTime'),
          artistId: any(named: 'artistId'),
          notes: any(named: 'notes'),
          depositAmount: any(named: 'depositAmount'),
          depositScreenshotUrl: any(named: 'depositScreenshotUrl'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenAnswer(
        (_) async => ApiResponse.error('Pris.', code: 'slot_unavailable'),
      );
      when(
        () => service.getAppointmentById('a1'),
      ).thenAnswer((_) async => ApiResponse.success(pending()));

      final p = AppointmentProvider();
      await p.bookAppointment(
        providerId: const SalonId('p1'),
        serviceIds: const ['s1'],
        appointmentDateTime: DateTime.utc(2030, 6, 24, 10),
      );
      expect(p.errorCode, 'slot_unavailable', reason: 'the scenario');

      // Nothing answers: no code at all, and the older one is gone.
      when(
        () => service.submitDeposit(
          appointmentId: any(named: 'appointmentId'),
          screenshotKey: any(named: 'screenshotKey'),
        ),
      ).thenThrow(const SocketException('no network'));
      final ended = await send(p);
      expect(ended.sent, isFalse);
      expect(ended.code, isNull);
      expect(ended.closedFor, isNull);
      expect(p.errorCode, isNull);
      expect(p.error, kGenericErrorMessage);
      await settled();

      // …and it is cleared when the next sending succeeds, too.
      sendingAnswers(() => ApiResponse.error('Non.', code: 'invalid_state'));
      await send(p);
      expect(p.errorCode, 'invalid_state');
      sendingAnswers(() => ApiResponse.success(pending(proof: 'deposit/x')));
      await send(p);
      expect(p.errorCode, isNull);
      await settled();
    });

    test('only `appointment_passed` is the server’s word on the booking’s '
        'time; it holds until the account changes', () async {
      when(
        () => service.getAppointmentById(any()),
      ).thenAnswer((_) async => ApiResponse.success(pending()));
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      expect(p.timePassedByServer('a1', at), isFalse);

      for (final code in ['invalid_state', 'no_deposit_due', null]) {
        sendingAnswers(() => ApiResponse.error('Non.', code: code));
        await send(p);
        expect(p.timePassedByServer('a1', at), isFalse, reason: '$code');
      }

      sendingAnswers(
        () => ApiResponse.error('Trop tard.', code: 'appointment_passed'),
      );
      await send(p);
      expect(p.timePassedByServer('a1', at), isTrue);
      expect(
        p.timePassedByServer('a2', at),
        isFalse,
        reason: 'that booking only',
      );

      // A later failure of another kind does not take the word back.
      sendingAnswers(() => ApiResponse.error('Non.', code: 'invalid_state'));
      await send(p);
      expect(p.timePassedByServer('a1', at), isTrue);
      await settled();

      p.resetForAccountChange();
      expect(p.timePassedByServer('a1', at), isFalse);
    });

    test('the server’s word is on the TIME it refused: a booking the salon '
        'moves to a later time is ahead again; the same time, or an earlier '
        'one, stays past', () async {
      when(
        () => service.getAppointmentById(any()),
      ).thenAnswer((_) async => ApiResponse.success(pending()));
      sendingAnswers(
        () => ApiResponse.error('Trop tard.', code: 'appointment_passed'),
      );
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      await send(p);
      await settled();

      expect(p.timePassedByServer('a1', at), isTrue);
      expect(
        p.timePassedByServer('a1', at.subtract(const Duration(hours: 2))),
        isTrue,
        reason: 'moved earlier: all the more past',
      );
      expect(
        p.timePassedByServer('a1', at.add(const Duration(minutes: 1))),
        isFalse,
        reason: 'moved later: the server said nothing of that time',
      );
      expect(
        p.timePassedByServer('a1', at.add(const Duration(days: 1))),
        isFalse,
      );
    });

    test('the time refused is the one held here — in the list when no page '
        'is open on the booking, and none when it is held nowhere', () async {
      when(
        () => service.getAppointmentById(any()),
      ).thenAnswer((_) async => ApiResponse.success(pending()));
      when(
        () => service.getUserAppointments(status: any(named: 'status')),
      ).thenAnswer((_) async => ApiResponse.success([pending()]));
      sendingAnswers(
        () => ApiResponse.error('Trop tard.', code: 'appointment_passed'),
      );

      // Held nowhere: there is no time to hold the word for.
      final nowhere = AppointmentProvider();
      await send(nowhere);
      await settled();
      expect(nowhere.timePassedByServer('a1', at), isFalse);

      // In the list only.
      final listed = AppointmentProvider();
      await listed.loadAppointments();
      await send(listed);
      await settled();
      expect(listed.timePassedByServer('a1', at), isTrue);

      // On its page, at a time the list does not have: the page's counts.
      final later = at.add(const Duration(days: 3));
      when(
        () => service.getAppointmentById(any()),
      ).thenAnswer((_) async => ApiResponse.success(pending(time: later)));
      final open = AppointmentProvider();
      await open.loadAppointments();
      await open.loadAppointmentById('a1');
      await send(open);
      await settled();
      expect(open.timePassedByServer('a1', later), isTrue);
    });

    test('the time held here was OUT OF DATE, and later than the one the '
        'server refused: the read behind the message brings the word down to '
        'the server’s time — a later move to a time it never refused is ahead '
        'again', () async {
      // The salon had moved the booking from tomorrow to this morning, and
      // the app had not read it since.
      final tomorrow = at.add(const Duration(days: 1));
      final thisEvening = at.add(const Duration(hours: 8));
      var reads = 0;
      when(() => service.getAppointmentById('a1')).thenAnswer((_) async {
        reads++;
        return ApiResponse.success(pending(time: reads == 1 ? tomorrow : at));
      });
      sendingAnswers(
        () => ApiResponse.error('Trop tard.', code: 'appointment_passed'),
      );
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      expect(p.selectedAppointment!.appointmentDate, tomorrow);

      await send(p);
      await settled();
      expect(reads, 2, reason: 'the scenario: read again behind the message');
      expect(p.selectedAppointment!.appointmentDate, at);
      expect(p.timePassedByServer('a1', at), isTrue);
      expect(
        p.timePassedByServer('a1', thisEvening),
        isFalse,
        reason: 'the server refused this morning’s time, not this evening’s',
      );
      expect(p.timePassedByServer('a1', tomorrow), isFalse);
    });

    test('…and when that read fails, the booking’s page opened again brings '
        'the word down', () async {
      final tomorrow = at.add(const Duration(days: 1));
      final thisEvening = at.add(const Duration(hours: 8));
      sendingAnswers(
        () => ApiResponse.error('Trop tard.', code: 'appointment_passed'),
      );
      var reads = 0;
      when(() => service.getAppointmentById('a1')).thenAnswer((_) async {
        reads++;
        if (reads == 1) return ApiResponse.success(pending(time: tomorrow));
        if (reads == 2) throw const SocketException('no network');
        return ApiResponse.success(pending(time: at));
      });
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      await send(p);
      await settled();
      expect(reads, 2, reason: 'the scenario: the quiet read failed');
      // Nothing read since: the word is still on the time held.
      expect(p.timePassedByServer('a1', thisEvening), isTrue);

      await p.loadAppointmentById('a1');
      expect(p.selectedAppointment!.appointmentDate, at);
      expect(p.timePassedByServer('a1', at), isTrue);
      expect(p.timePassedByServer('a1', thisEvening), isFalse);
    });

    test('…and so does a write’s ANSWER, which replaces the time its page '
        'holds as a read does (asked of the store: the page withholds its '
        'buttons while the word covers its time)', () async {
      final tomorrow = at.add(const Duration(days: 1));
      final thisEvening = at.add(const Duration(hours: 8));
      var sendings = 0;
      sendingAnswers(() {
        sendings++;
        return sendings == 1
            ? ApiResponse.error('Trop tard.', code: 'appointment_passed')
            // Answered as sent, with the row the server holds: this
            // morning's time, which the app had never read.
            : ApiResponse.success(asAWriteAnswers(pending(proof: 'deposit/x')));
      });
      var reads = 0;
      when(() => service.getAppointmentById('a1')).thenAnswer((_) async {
        reads++;
        if (reads == 1) return ApiResponse.success(pending(time: tomorrow));
        throw const SocketException('no network');
      });
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      await send(p);
      await settled();
      expect(reads, 2, reason: 'the scenario: the quiet read failed');
      expect(
        p.timePassedByServer('a1', thisEvening),
        isTrue,
        reason: 'the scenario: the word is still on tomorrow’s time',
      );

      await send(p);
      expect(p.selectedAppointment!.appointmentDate, at);
      expect(p.timePassedByServer('a1', at), isTrue);
      expect(
        p.timePassedByServer('a1', thisEvening),
        isFalse,
        reason: 'the server never refused this evening’s time',
      );
    });

    test('the LIST read again does not bring the word down under an open '
        'page: that page still holds the later time, and would offer its '
        'button again on the time the server just refused', () async {
      final tomorrow = at.add(const Duration(days: 1));
      sendingAnswers(
        () => ApiResponse.error('Trop tard.', code: 'appointment_passed'),
      );
      var reads = 0;
      when(() => service.getAppointmentById('a1')).thenAnswer((_) async {
        reads++;
        if (reads == 1) return ApiResponse.success(pending(time: tomorrow));
        throw const SocketException('no network');
      });
      // The list answers what the server holds: this morning's time.
      when(
        () => service.getUserAppointments(status: any(named: 'status')),
      ).thenAnswer((_) async => ApiResponse.success([pending()]));
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      await send(p);
      await settled();
      expect(reads, 2, reason: 'the scenario: the quiet read failed');
      expect(p.selectedAppointment!.appointmentDate, tomorrow);
      expect(p.timePassedByServer('a1', tomorrow), isTrue);

      // « Voir le salon », from that page, reads the list.
      await p.loadAppointments();
      expect(p.appointments.single.appointmentDate, at, reason: 'the scenario');
      expect(
        p.selectedAppointment!.appointmentDate,
        tomorrow,
        reason: 'the scenario: the list’s read leaves the page’s booking',
      );
      expect(
        p.timePassedByServer('a1', p.selectedAppointment!.appointmentDate),
        isTrue,
        reason: 'the page asks with the time it holds',
      );
    });

    test('a read never RAISES the word: the booking read at a later time is '
        'ahead, and the time refused stays refused', () async {
      final tomorrow = at.add(const Duration(days: 1));
      var reads = 0;
      when(() => service.getAppointmentById('a1')).thenAnswer((_) async {
        reads++;
        return ApiResponse.success(pending(time: reads < 3 ? at : tomorrow));
      });
      sendingAnswers(
        () => ApiResponse.error('Trop tard.', code: 'appointment_passed'),
      );
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      await send(p);
      await settled();
      // The salon moves it to tomorrow, and its page is opened again.
      await p.loadAppointmentById('a1');
      expect(p.selectedAppointment!.appointmentDate, tomorrow);
      expect(p.timePassedByServer('a1', tomorrow), isFalse);
      expect(p.timePassedByServer('a1', at), isTrue);
    });

    test('a proof is LEAVING for its booking from the press to the answer, '
        'whatever the answer — and for that booking only', () async {
      when(
        () => service.getAppointmentById(any()),
      ).thenAnswer((_) async => ApiResponse.success(pending()));
      final endings = <String, ApiResponse<Appointment> Function()>{
        'sent': () => ApiResponse.success(pending(proof: 'deposit/x')),
        'refused': () => ApiResponse.error('Non.', code: 'invalid_state'),
        'nobody answered': () => throw const SocketException('no network'),
      };
      for (final MapEntry(key: name, value: ending) in endings.entries) {
        final written = Completer<void>();
        when(
          () => service.submitDeposit(
            appointmentId: any(named: 'appointmentId'),
            screenshotKey: any(named: 'screenshotKey'),
          ),
        ).thenAnswer((_) async {
          await written.future;
          return ending();
        });
        final p = AppointmentProvider();
        await p.loadAppointmentById('a1');
        expect(p.depositLeaving('a1'), isFalse, reason: name);

        final sending = send(p);
        expect(p.depositLeaving('a1'), isTrue, reason: name);
        expect(p.depositLeaving('a2'), isFalse, reason: name);
        // Another read of the booking ends meanwhile and gives `isLoading`
        // back: the proof is still leaving.
        await p.loadAppointmentById('a1');
        expect(p.isLoading, isFalse, reason: '$name — the scenario');
        expect(p.depositLeaving('a1'), isTrue, reason: name);

        var told = 0;
        p.addListener(() => told++);
        written.complete();
        await sending;
        expect(p.depositLeaving('a1'), isFalse, reason: name);
        expect(told, greaterThan(0), reason: '$name — the page is told');
      }
    });

    test('two proofs leaving for one booking: it is leaving until BOTH have '
        'ended', () async {
      final first = Completer<ApiResponse<Appointment>>();
      final second = Completer<ApiResponse<Appointment>>();
      var asked = 0;
      when(
        () => service.submitDeposit(
          appointmentId: any(named: 'appointmentId'),
          screenshotKey: any(named: 'screenshotKey'),
        ),
      ).thenAnswer((_) => (asked++ == 0 ? first : second).future);
      final p = AppointmentProvider();
      final one = send(p);
      final two = send(p);
      first.complete(ApiResponse.error('Non.', code: 'invalid_input'));
      await one;
      expect(p.depositLeaving('a1'), isTrue);
      second.complete(ApiResponse.success(pending(proof: 'deposit/x')));
      await two;
      expect(p.depositLeaving('a1'), isFalse);
    });

    test('a change of account forgets the proofs leaving: the next person’s '
        'booking is not busy with the last person’s sending, and the count '
        'stays right when that sending ends', () async {
      when(
        () => service.getAppointmentById(any()),
      ).thenAnswer((_) async => ApiResponse.success(pending()));
      final old = Completer<ApiResponse<Appointment>>();
      final mine = Completer<ApiResponse<Appointment>>();
      var asked = 0;
      when(
        () => service.submitDeposit(
          appointmentId: any(named: 'appointmentId'),
          screenshotKey: any(named: 'screenshotKey'),
        ),
      ).thenAnswer((_) => (asked++ == 0 ? old : mine).future);
      final p = AppointmentProvider();
      final theirs = send(p);
      expect(p.depositLeaving('a1'), isTrue, reason: 'the scenario');

      p.resetForAccountChange();
      expect(p.depositLeaving('a1'), isFalse);

      // The next person sends for a booking of the same id, and the last
      // person's sending ends while theirs is out.
      final sending = send(p);
      expect(p.depositLeaving('a1'), isTrue);
      old.complete(ApiResponse.success(pending(proof: 'deposit/old')));
      await theirs;
      expect(
        p.depositLeaving('a1'),
        isTrue,
        reason: 'the last person’s answer ended the next person’s sending',
      );
      mine.complete(ApiResponse.success(pending(proof: 'deposit/x')));
      await sending;
      expect(p.depositLeaving('a1'), isFalse);
    });

    test('after a refusal the booking is read again behind the message: its '
        'page and the list show what the server now holds', () async {
      // The salon accepted while the window was open, and a first proof had
      // been recorded.
      final now = pending(
        proof: 'deposit/first',
        status: AppointmentStatus.confirmed,
      );
      var reads = 0;
      when(() => service.getAppointmentById('a1')).thenAnswer((_) async {
        reads++;
        return ApiResponse.success(reads == 1 ? pending() : now);
      });
      when(
        () => service.getUserAppointments(status: any(named: 'status')),
      ).thenAnswer((_) async => ApiResponse.success([pending()]));
      sendingAnswers(() => ApiResponse.error('Non.', code: 'invalid_state'));

      final p = AppointmentProvider();
      await p.loadAppointments();
      await p.loadAppointmentById('a1');
      expect(p.selectedAppointment!.status, AppointmentStatus.pending);

      await send(p);
      await settled();
      expect(reads, 2, reason: 'read once more, by nobody’s asking');
      expect(p.selectedAppointment!.status, AppointmentStatus.confirmed);
      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/first');
      expect(p.appointments.single.status, AppointmentStatus.confirmed);
      // The message stays what the refusal said: the second read is quiet.
      expect(p.error, 'Non.');
    });

    test('a proof that was sent is read again once, behind its page, saying '
        'nothing — and its proof is the answer’s: it stays when that read '
        'reaches nobody', () async {
      var reads = 0;
      when(() => service.getAppointmentById('a1')).thenAnswer((_) async {
        reads++;
        if (reads > 1) throw const SocketException('no network');
        return ApiResponse.success(pending());
      });
      when(
        () => service.submitDeposit(
          appointmentId: any(named: 'appointmentId'),
          screenshotKey: any(named: 'screenshotKey'),
        ),
      ).thenAnswer(
        (_) async => ApiResponse.success(pending(proof: 'deposit/x')),
      );
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      expect(reads, 1, reason: 'the scenario: the page’s opening');

      expect((await send(p)).sent, isTrue);
      await settled();
      expect(reads, 2, reason: 'read once more, by nobody’s asking');
      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');
      expect(p.error, isNull);
      expect(p.isLoading, isFalse);
    });

    test('a sending that works is not undone by the first press’s late '
        'read: the row would say « Acompte à envoyer » again over a proof '
        'just sent', () async {
      var reads = 0;
      final late = Completer<ApiResponse<Appointment>>();
      when(() => service.getAppointmentById('a1')).thenAnswer((_) {
        reads++;
        return reads == 1
            ? Future.value(ApiResponse.success(pending()))
            : late.future;
      });
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');

      // The first press is answered by nobody: the booking is read again
      // behind the message, and that read is slow.
      when(
        () => service.submitDeposit(
          appointmentId: any(named: 'appointmentId'),
          screenshotKey: any(named: 'screenshotKey'),
        ),
      ).thenThrow(const SocketException('no network'));
      await send(p);
      expect(reads, 2, reason: 'the scenario: the quiet read is out');

      // The second press works.
      sendingAnswers(() => ApiResponse.success(pending(proof: 'deposit/x')));
      expect((await send(p)).sent, isTrue);
      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');

      // The first press's read comes back at last, with the OLD booking.
      late.complete(ApiResponse.success(pending()));
      await settled();
      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');
    });

    test('a sending of the last account, refused for its time once the next '
        'person is here: that person’s booking of the same id holds no word '
        'on the time', () async {
      when(
        () => service.getAppointmentById(any()),
      ).thenAnswer((_) async => ApiResponse.success(pending()));
      final written = Completer<ApiResponse<Appointment>>();
      when(
        () => service.submitDeposit(
          appointmentId: any(named: 'appointmentId'),
          screenshotKey: any(named: 'screenshotKey'),
        ),
      ).thenAnswer((_) => written.future);
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');

      final sending = send(p);
      p.resetForAccountChange();
      // A notification of the last account, opened under the next one, opens
      // that id (consumer-account-scope.md §9).
      await p.loadAppointmentById('a1');
      written.complete(
        ApiResponse.error('Trop tard.', code: 'appointment_passed'),
      );
      expect((await sending).code, 'appointment_passed');
      await settled();

      expect(p.selectedAppointment, isNotNull, reason: 'the scenario');
      expect(p.timePassedByServer('a1', at), isFalse);
    });

    test(
      'the phone’s clock is not asked before a sending: one that says the '
      'time passed a month ago still sends, and the server decides',
      () async {
        final restore = AppClock.freeze(at.add(const Duration(days: 30)));
        addTearDown(restore);
        when(
          () => service.getAppointmentById('a1'),
        ).thenAnswer((_) async => ApiResponse.success(pending()));
        sendingAnswers(() => ApiResponse.success(pending(proof: 'deposit/x')));

        final p = AppointmentProvider();
        await p.loadAppointmentById('a1');
        expect((await send(p)).sent, isTrue);
        verify(
          () => service.submitDeposit(appointmentId: 'a1', screenshotKey: 'k'),
        ).called(1);
      },
    );

    test('a second read that fails changes nothing and says nothing', () async {
      var reads = 0;
      when(() => service.getAppointmentById('a1')).thenAnswer((_) async {
        reads++;
        if (reads == 1) return ApiResponse.success(pending());
        throw const SocketException('no network');
      });
      sendingAnswers(
        () => ApiResponse.error('Trop tard.', code: 'appointment_passed'),
      );
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      await send(p);
      await settled();
      expect(reads, 2);
      expect(p.selectedAppointment!.status, AppointmentStatus.pending);
      expect(p.error, 'Trop tard.');
    });
  });

  group('the sample service refuses as the server does', () {
    late MockAppointmentService sample;
    final paid = MockData.providers.firstWhere((p) => p.depositRequired);

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      freezeClock(kFixedNow);
      sample = MockAppointmentService();
    });

    Future<Appointment> booked({double deposit = 4500}) async {
      final res = await sample.bookAppointment(
        providerId: paid.id,
        serviceIds: [paid.services.first.id],
        appointmentDateTime: kFixedNow.add(const Duration(days: 2)),
        // Named, so the sample's own artist pick cannot refuse the slot.
        artistId: 'any',
        depositAmount: deposit,
      );
      expect(res.success, isTrue, reason: '${res.error}');
      return res.data!;
    }

    Future<ApiResponse<Appointment>> send(String id, [String key = 'k1']) =>
        sample.submitDeposit(appointmentId: id, screenshotKey: key);

    test('before the time, with a deposit due: taken', () async {
      final a = await booked();
      final res = await send(a.id);
      expect(res.success, isTrue);
      expect(res.data!.depositScreenshotUrl, 'k1');
    });

    test('exactly at the time, and after it: `appointment_passed`, with the '
        'sentence, and nothing recorded', () async {
      final a = await booked();
      for (final late in const [Duration.zero, Duration(minutes: 1)]) {
        final restore = AppClock.freeze(a.appointmentDate.add(late));
        addTearDown(restore);
        final res = await send(a.id);
        expect(res.success, isFalse, reason: '$late');
        expect(res.code, 'appointment_passed');
        expect(res.error, kDepositRefusedForGood['appointment_passed']);
      }
      expect(
        (await sample.getAppointmentById(a.id)).data!.depositScreenshotUrl,
        isNull,
      );
    });

    test('one minute before the time: still taken', () async {
      final a = await booked();
      final restore = AppClock.freeze(
        a.appointmentDate.subtract(const Duration(minutes: 1)),
      );
      addTearDown(restore);
      expect((await send(a.id)).success, isTrue);
    });

    test('a lost answer: the same capture again after the time is answered '
        'as sent; a new one is refused and the first stays', () async {
      final a = await booked();
      expect((await send(a.id)).success, isTrue);
      final restore = AppClock.freeze(
        a.appointmentDate.add(const Duration(hours: 1)),
      );
      addTearDown(restore);

      final again = await send(a.id);
      expect(again.success, isTrue);
      expect(again.data!.depositScreenshotUrl, 'k1');

      final other = await send(a.id, 'k2');
      expect(other.code, 'appointment_passed');
      expect(
        (await sample.getAppointmentById(a.id)).data!.depositScreenshotUrl,
        'k1',
      );
    });

    test('no deposit due: `no_deposit_due`, in the general sentence, late or '
        'not', () async {
      final a = await booked(deposit: 0);
      final res = await send(a.id);
      expect(res.code, 'no_deposit_due');
      expect(res.error, kGenericErrorMessage);

      final restore = AppClock.freeze(
        a.appointmentDate.add(const Duration(hours: 1)),
      );
      addTearDown(restore);
      expect((await send(a.id)).code, 'no_deposit_due');
    });

    test('a booking no longer waiting: `invalid_state`, late or not', () async {
      final a = await booked();
      expect((await sample.cancelAppointment(a.id)).success, isTrue);
      expect((await send(a.id)).code, 'invalid_state');

      final restore = AppClock.freeze(
        a.appointmentDate.add(const Duration(hours: 1)),
      );
      addTearDown(restore);
      expect((await send(a.id)).code, 'invalid_state');
    });

    test('an unknown booking: `not_found`', () async {
      expect((await send('nope')).code, 'not_found');
    });
  });
}
