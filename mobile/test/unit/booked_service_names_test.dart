import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/utils/booked_service_names.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/service.dart';

/// Which name a salon reads for each service of a booking
/// (docs/design/pro-booking-names-services.md §3.2) — the SAME table as the
/// website's `pro-booked-services.test.tsx`, through what the server sends:
/// the model used to drop `serviceLines` without a word.
void main() {
  final table =
      jsonDecode(
            File(
              '../docs/design/fixtures/booked-service-names.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final cases = (table['cases'] as List).cast<Map<String, dynamic>>();

  Map<String, dynamic> sent(Object? serviceIds, Object? serviceLines) => {
    'id': 'b1',
    'userId': 'u1',
    'providerId': 'p1',
    'serviceIds': serviceIds,
    'serviceLines': serviceLines,
    'appointmentDate': '2026-12-28T10:00:00.000Z',
    'status': 'pending',
    'totalPrice': 15000,
    'createdAt': '2026-12-27T10:00:00.000Z',
  };

  Service service(Map<String, dynamic> json) => Service.fromJson({
    'description': '',
    'price': 1000,
    'durationMinutes': 30,
    'providerId': 'p1',
    ...json,
  });

  test('the table is whole: an emptied file cannot pass', () {
    expect(cases, hasLength(greaterThanOrEqualTo(12)));
    expect(cases.map((c) => c['salonServices'] == null).toSet(), {
      true,
      false,
    }, reason: 'the salon known, and not known');
  });

  for (final c in cases) {
    test('${c['case']}', () {
      final booking = Appointment.fromJson(
        sent(c['serviceIds'], c['serviceLines']),
      );
      expect(
        bookedServiceNames(
          booking,
          salonServices: (c['salonServices'] as List?)
              ?.map((s) => service(s as Map<String, dynamic>))
              .toList(),
        ),
        (c['names'] as List).map((n) => '$n'.replaceAll('~', '\u00a0')),
      );
    });
  }

  group('`serviceLines` on the model', () {
    test('survives a copy, and what the mock stores', () {
      final booking = Appointment.fromJson(
        sent(
          ['s1'],
          [
            {'serviceId': 's1', 'name': 'Tresses', 'price': 1},
          ],
        ),
      );
      const kept = [BookedService(serviceId: 's1', name: 'Tresses')];
      expect(booking.serviceLines, kept);
      expect(
        booking.copyWith(status: AppointmentStatus.confirmed).serviceLines,
        kept,
      );
      expect(Appointment.fromJson(booking.toJson()).serviceLines, kept);
      expect(booking, isNot(booking.copyWith(serviceLines: const [])));
    });

    test('unreadable lines keep nothing, and the booking still opens', () {
      for (final odd in <Object?>[
        null,
        'Tresses',
        {'serviceId': 's1', 'name': 'Tresses'},
        [
          null,
          'Tresses',
          {'serviceId': 's1'},
          {'name': 'Tresses'},
          {'serviceId': 1, 'name': 'Tresses'},
          {'serviceId': 's1', 'name': null},
        ],
      ]) {
        final booking = Appointment.fromJson(sent(['s1'], odd));
        expect(booking.serviceLines, isEmpty, reason: '$odd');
        expect(booking.serviceIds, ['s1']);
      }
    });
  });
}
