import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/services/interfaces/appointment_service_interface.dart';

import '../support/write_answer.dart';

class _Service extends Mock implements AppointmentServiceInterface {}

/// A booking moved by its client, as the app's store holds it afterwards
/// (BACKLOG B12.17; docs/design/booking-write-answers.md).
///
/// `POST /appointments/{id}/reschedule` answers the stored row. The salon's
/// facts — its name, address, numbers, status, clock, the deposit's account,
/// the services' names — are added by the two read routes only. The store
/// laid that answer over the booking it held, in the list and under the
/// booking's page, and the page does not read the booking again.
///
/// The doubles answered a whole booking, so no test saw it. This one answers
/// as the server does.
void main() {
  late _Service service;

  setUpAll(() {
    service = _Service();
    serviceLocator.appointmentService = service;
    registerFallbackValue(DateTime.utc(2027));
  });

  setUp(() => reset(service));

  final movedTo = DateTime.utc(2027, 3, 16, 9, 30);

  /// A booking as a READ carries it: every fact of the salon set.
  Appointment whole() => Appointment(
    id: 'a1',
    userId: 'u1',
    providerId: const SalonId('p1'),
    serviceIds: const ['s1', 's2'],
    artistId: 'artist1',
    appointmentDate: DateTime.utc(2027, 3, 14, 15),
    status: AppointmentStatus.pending,
    totalPrice: 20000,
    depositAmount: 6000,
    balanceDue: 14000,
    durationMinutes: 180,
    currency: 'NGN',
    createdAt: DateTime.utc(2027, 3),
    providerName: 'Beauté Divine',
    providerSlug: 'beaute-divine',
    providerStatus: 'active',
    providerPhone: '+2348030000001',
    providerWhatsapp: '+2348030000002',
    providerAddress: '12 Adeola Odeku Street',
    providerLatitude: 6.4281,
    providerLongitude: 3.4219,
    providerCommune: 'Victoria Island',
    providerCity: 'Lagos',
    providerPhotoUrl: 'https://img.example/cover.jpg',
    providerCountryCode: 'NG',
    providerTimezone: 'Africa/Lagos',
    providerCurrency: 'NGN',
    depositMobileMoneyOperator: 'opay',
    depositMobileMoneyNumber: '+2348030000003',
    artistName: 'Awa',
    serviceNames: const ['Tresses', 'Soin'],
    providerBookingHorizonDays: 30,
    providerMinimumNoticeMinutes: 120,
  );

  void theServerHolds(Appointment booking) {
    when(
      () => service.getUserAppointments(status: any(named: 'status')),
    ).thenAnswer((_) async => ApiResponse.success([booking]));
    when(
      () => service.getAppointmentById(any()),
    ).thenAnswer((_) async => ApiResponse.success(booking));
  }

  void aMoveAnswers(Appointment answer) {
    when(
      () => service.rescheduleAppointment(
        id: any(named: 'id'),
        newDateTime: any(named: 'newDateTime'),
      ),
    ).thenAnswer((_) async => ApiResponse.success(answer));
  }

  /// The list read, the booking's page opened, then the move.
  ///
  /// **The read the store makes behind an accepted move reaches nobody**
  /// (docs/design/booking-reads-and-answers.md §3). What these tests hold is
  /// what the ANSWER gives, which the page shows until that read is back and
  /// for good when it fails.
  ///
  /// As these tests run today, they look in the very turn the move returns,
  /// before an answered read could be laid: answered, it did not hide a
  /// broken answer (tried on 2026-12-24). That is an accident of ordering,
  /// which one `await` more would end. Unanswered, nothing depends on it.
  Future<AppointmentProvider> moved() async {
    final store = AppointmentProvider();
    await store.loadAppointments();
    await store.loadAppointmentById('a1');
    when(
      () => service.getAppointmentById(any()),
    ).thenThrow(const SocketException('no network'));
    expect(
      await store.rescheduleAppointment(id: 'a1', newDateTime: movedTo),
      isTrue,
      reason: 'the scenario: the server moved it',
    );
    return store;
  }

  group('the double answers as the server does', () {
    test('the helper leaves out every fact of the list and keeps what the '
        'row stores — and the booking held before carries every one of '
        'them', () {
      // A fact the booking under test left unset could not be seen lost.
      expect(whole().toJson().keys, containsAll(kFactsAReadAdds));

      final answer = asAWriteAnswers(whole(), appointmentDate: movedTo);
      expect(
        answer.toJson().keys.toSet().intersection(kFactsAReadAdds),
        isEmpty,
      );
      expect(answer.appointmentDate, movedTo);
      // What the row stores travels: the move's answer is not an empty shell.
      expect(answer.durationMinutes, 180);
      expect(answer.currency, 'NGN');
      expect(answer.depositAmount, 6000);
    });

    test('the list of facts is the one the server’s own test holds to its '
        'routes', () {
      // `backend/test/appointments/write_answers_test.dart` calls the two
      // read routes and the three writes, and holds this same file to what
      // they answer. A pattern over the server's source stood here before: it
      // saw one way of writing a key, in one file.
      final shared =
          jsonDecode(
                File(
                  '../docs/design/fixtures/appointment-read-facts.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>;
      final facts = (shared['facts'] as List).cast<String>();
      expect(facts.toSet(), kFactsAReadAdds);
      expect(facts, hasLength(kFactsAReadAdds.length), reason: 'each once');
      expect(shared['storedAndBackfilled'], [kStoredAndBackfilled]);
    });
  });

  group('after a move', () {
    test('the booking its page reads takes the new time and keeps its '
        'salon', () async {
      theServerHolds(whole());
      aMoveAnswers(asAWriteAnswers(whole(), appointmentDate: movedTo));

      final shown = (await moved()).selectedAppointment!;

      expect(shown.appointmentDate, movedTo);
      expect(factsLost(whole(), shown), isEmpty);
    });

    test('the booking in the list too', () async {
      theServerHolds(whole());
      aMoveAnswers(asAWriteAnswers(whole(), appointmentDate: movedTo));

      final listed = (await moved()).appointments.single;

      expect(listed.appointmentDate, movedTo);
      expect(factsLost(whole(), listed), isEmpty);
    });

    test(
      'the control: answered with a whole booking, nothing is lost — the '
      'two tests above fail on the answer’s shape and on nothing else',
      () async {
        theServerHolds(whole());
        aMoveAnswers(whole().copyWith(appointmentDate: movedTo));

        final store = await moved();

        expect(factsLost(whole(), store.selectedAppointment!), isEmpty);
        expect(factsLost(whole(), store.appointments.single), isEmpty);
      },
    );
  });
}
