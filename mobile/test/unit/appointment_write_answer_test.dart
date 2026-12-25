import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/appointment.dart';

import '../support/write_answer.dart';

/// `Appointment.completedFrom`: a write's answer, completed from the booking
/// the app held (docs/design/booking-write-answers.md §4.1).
///
/// The list of facts is `kFactsAReadAdds`, which another test holds to the
/// file the server's own test holds to its routes
/// (`reschedule_answer_test.dart`,
/// `docs/design/fixtures/appointment-read-facts.json`). A fact in that list
/// which the function does not keep turns « a bare answer: every fact of the
/// salon is kept » red, and the per-fact tests after it.
void main() {
  final movedTo = DateTime.utc(2027, 3, 16, 9, 30);

  /// The booking held: as a READ carries it, every fact of the salon set.
  Appointment held() => Appointment(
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
    notes: 'Près de la fenêtre',
    depositScreenshotUrl: 'deposit/u1/first.jpg',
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

  /// The same booking read later: every fact of the salon another one.
  Appointment readLater() => held().copyWith(
    providerName: 'Divine Beauty',
    providerSlug: 'divine-beauty',
    providerStatus: 'suspended',
    providerPhone: '+2348039999991',
    providerWhatsapp: '+2348039999992',
    providerAddress: '3 Akin Adesola Street',
    providerLatitude: 6.5,
    providerLongitude: 3.5,
    providerCommune: 'Ikoyi',
    providerCity: 'Abuja',
    providerPhotoUrl: 'https://img.example/other.jpg',
    providerCountryCode: 'CI',
    providerTimezone: 'Africa/Abidjan',
    providerCurrency: 'XOF',
    depositMobileMoneyOperator: 'wave',
    depositMobileMoneyNumber: '+2348039999993',
    artistName: 'Fatou',
    serviceNames: const ['Coupe'],
    providerBookingHorizonDays: 90,
    providerMinimumNoticeMinutes: 30,
  );

  /// [booking] through the JSON the app reads, with [changes] laid over.
  Appointment withJson(Appointment booking, Map<String, Object?> changes) =>
      Appointment.fromJson({...booking.toJson(), ...changes});

  test('the scenario: the booking held carries every fact a read adds, and '
      'the one read later carries each of them changed', () {
    expect(held().toJson().keys, containsAll(kFactsAReadAdds));
    expect(factsLost(held(), readLater()), kFactsAReadAdds.toList()..sort());
  });

  test('a bare answer: every fact of the salon is kept, and what the row '
      'stores is the answer’s', () {
    final answer = withJson(asAWriteAnswers(held(), appointmentDate: movedTo), {
      'status': 'confirmed',
      'totalPrice': 25000,
      'depositScreenshotUrl': 'deposit/u1/second.jpg',
    });
    expect(
      answer.toJson().keys.toSet().intersection(kFactsAReadAdds),
      isEmpty,
      reason: 'the scenario: a bare answer',
    );

    final shown = answer.completedFrom(held());

    expect(factsLost(held(), shown), isEmpty);
    expect(
      shown,
      held().copyWith(
        appointmentDate: movedTo,
        status: AppointmentStatus.confirmed,
        totalPrice: 25000,
        depositScreenshotUrl: 'deposit/u1/second.jpg',
      ),
    );
  });

  test('what the row stores is the answer’s even where the answer has '
      'none: a proof, a note and a specialist are not brought back', () {
    final answer = withJson(asAWriteAnswers(held()), {
      'depositScreenshotUrl': null,
      'notes': null,
      'artistId': null,
    });

    final shown = answer.completedFrom(held());

    expect(shown.depositScreenshotUrl, isNull);
    expect(shown.notes, isNull);
    expect(shown.artistId, isNull);
  });

  group('a fact the answer says wins over the one held', () {
    for (final fact in kFactsAReadAdds.toList()..sort()) {
      test(fact, () {
        final said = readLater().toJson()[fact];
        expect(said, isNotNull, reason: 'the scenario');
        final answer = withJson(asAWriteAnswers(held()), {fact: said});

        final shown = answer.completedFrom(held()).toJson();

        expect('${shown[fact]}', '$said');
        // …and it alone: the nineteen others stay as held.
        expect(factsLost(held(), Appointment.fromJson(shown)), [
          fact,
        ], reason: 'only $fact changed');
      });
    }

    test('an answer that says every fact is shown as it came', () {
      expect(
        readLater().toJson().keys,
        containsAll(kFactsAReadAdds),
        reason: 'the scenario: every fact said',
      );
      expect(readLater().completedFrom(held()), readLater());
    });

    test('an answer that says the salon’s name and nothing else of it keeps '
        'every other fact held: naming the salon takes nothing away', () {
      final answer = withJson(
        asAWriteAnswers(held(), appointmentDate: movedTo),
        {'providerName': 'Beauté Divine (Cocody)'},
      );

      final shown = answer.completedFrom(held());

      expect(shown.providerName, 'Beauté Divine (Cocody)');
      expect(factsLost(held(), shown), ['providerName']);
      expect(shown.appointmentDate, movedTo);
    });
  });

  group('the specialist’s name', () {
    test('stays while the specialist is the same', () {
      expect(asAWriteAnswers(held()).completedFrom(held()).artistName, 'Awa');
    });

    test('goes when the booking was given to someone else: no name is '
        'better than the wrong one — and nothing else goes with it', () {
      final answer = withJson(asAWriteAnswers(held()), {'artistId': 'artist2'});

      final shown = answer.completedFrom(held());

      expect(shown.artistId, 'artist2');
      expect(shown.artistName, isNull);
      expect(factsLost(held(), shown), ['artistName']);
    });

    test('goes when the booking has no specialist any more', () {
      final answer = withJson(asAWriteAnswers(held()), {'artistId': null});
      expect(answer.completedFrom(held()).artistName, isNull);
    });

    test('is the answer’s when the answer says it, whoever it is', () {
      final answer = withJson(asAWriteAnswers(held()), {
        'artistId': 'artist2',
        'artistName': 'Fatou',
      });
      expect(answer.completedFrom(held()).artistName, 'Fatou');
    });

    // The name KEPT with the booking (`artistNameKept`): the stored row
    // carries it, so a write answers it
    // (docs/design/booking-reads-and-answers.md §3, item 4).

    test('given to someone else, and the answer keeps her name with the '
        'booking: that name stands in until a read brings the live one — '
        'and nothing else changes', () {
      final answer = withJson(asAWriteAnswers(held()), {
        'artistId': 'artist2',
        'artistNameKept': 'Fatou',
      });

      final shown = answer.completedFrom(held());

      expect(shown.artistId, 'artist2');
      expect(shown.artistName, 'Fatou');
      expect(shown.artistNameKept, 'Fatou');
      expect(factsLost(held(), shown), ['artistName']);
    });

    test('the SAME specialist: the live name held stays, whatever name the '
        'booking keeps — the one she had when it was made', () {
      final answer = withJson(asAWriteAnswers(held()), {
        'artistNameKept': 'Awa K.',
      });
      expect(answer.completedFrom(held()).artistName, 'Awa');
    });

    test('no specialist any more: no name, even where the row still keeps '
        'one', () {
      final answer = withJson(asAWriteAnswers(held()), {
        'artistId': null,
        'artistNameKept': 'Awa',
      });
      expect(answer.completedFrom(held()).artistName, isNull);
    });

    test('the answer’s own live name wins over the name it keeps', () {
      final answer = withJson(asAWriteAnswers(held()), {
        'artistId': 'artist2',
        'artistName': 'Fatou D.',
        'artistNameKept': 'Fatou',
      });
      expect(answer.completedFrom(held()).artistName, 'Fatou D.');
    });

    test('the kept name is read from the JSON and written back, and it is '
        'not one of the facts a read adds: a write answers it', () {
      final read = withJson(held(), {'artistNameKept': 'Awa'});
      expect(read.artistNameKept, 'Awa');
      expect(read.toJson()['artistNameKept'], 'Awa');
      expect(asAWriteAnswers(read).artistNameKept, 'Awa');
      expect(kFactsAReadAdds, isNot(contains('artistNameKept')));
      expect(held().toJson().containsKey('artistNameKept'), isFalse);
    });

    test('two bookings that keep different names are not the same booking, '
        'and a copy keeps the name', () {
      final awa = withJson(held(), {'artistNameKept': 'Awa'});
      final fatou = withJson(held(), {'artistNameKept': 'Fatou'});
      expect(awa, isNot(fatou));
      expect(awa, withJson(held(), {'artistNameKept': 'Awa'}));
      expect(awa.copyWith(notes: 'x').artistNameKept, 'Awa');
      expect(awa.copyWith(artistNameKept: 'Fatou'), fatou);
    });
  });

  group('the duration', () {
    test('is the answer’s when the row stores one', () {
      final answer = withJson(asAWriteAnswers(held()), {'durationMinutes': 90});
      expect(answer.completedFrom(held()).durationMinutes, 90);
    });

    test('stays as held when the row stores none: a read had filled it in '
        'from the catalogue', () {
      final answer = withJson(asAWriteAnswers(held()), {
        'durationMinutes': null,
      });
      expect(answer.durationMinutes, isNull, reason: 'the scenario');
      expect(answer.completedFrom(held()).durationMinutes, 180);
    });
  });

  test('another booking is not completed from this one', () {
    final other = held().copyWith(id: 'a2');
    expect(
      () => asAWriteAnswers(other).completedFrom(held()),
      throwsAssertionError,
    );
  });
}
